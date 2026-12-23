# Process Resource Watcher (macOS) — Plan

## 1. Goal
A macOS command-line tool that continuously monitors running processes,
flags the ones that look "misbehaving", and prints a report. A SwiftUI GUI
comes later on top of the same core.

## 2. What counts as "misbehaving" (MVP)
Configurable per-metric criteria. A process is misbehaving when, for any
enabled metric, **at least a configurable fraction of the observed time in
the past window exceeded the metric's threshold**.

- **Metrics (MVP):** CPU % and memory (RSS). GPU is deferred (see §8).
- **Rule:** window of `--window` seconds (default **180**) sampled every
  `--interval` seconds (default **1**). A process can only be flagged once it
  has accumulated a full window of real time. It is then misbehaving when at
  least `--fraction` (default **0.9**) of the observed time exceeded the
  threshold for that metric. Each snapshot stands for the real time since the
  previous one (the first for one nominal interval), so slow or skipped scans
  do not stretch the window; a gap at least as long as the window (sleep)
  starts a fresh one.
- **Thresholds (configurable):** `--cpu-threshold` (default **90%**) and
  `--memory-threshold` (absolute RSS, e.g. `2G`; unset = memory disabled).
- **Combination across metrics:** OR — any enabled metric breach counts.
- **No streak continuity rule.** A single sample under threshold no longer
  resets the clock. Example: 179 of the past 180 samples in the red →
  99.4% ≥ 90% → misbehaving, even though one sample broke the streak.

Out of scope for MVP (planned later): GPU tracking, disk I/O, network usage,
per-user filtering, history/trend charts, per-parent rolled-up totals.
Alerting/notifications are not planned: `PRODUCT.md` limits alerts to the
menubar active state.

## 3. Tech choices
- **Language / toolchain:** Swift 5.9+, Swift Package Manager (SPM).
  - Rationale: macOS native; the later GUI will be SwiftUI, so the CLI and
    GUI can share one core library. No Python runtime dependency.
- **CLI framework:** none (hand-rolled argument parsing in `main.swift`).
  The CLI is small; ArgumentParser can be added if the surface grows.
- **Process metrics source:** `ps` snapshots (parsed in Swift) for MVP.
  - Rationale: simple, debuggable, and fast enough at 1s sampling. If overhead
    becomes an issue, the `MetricsCollector` can be swapped (e.g. libproc)
    without touching the tracker/reporter.
- **Tracking state:** in-memory, keyed by (PID, process start time) to avoid
  misattribution after PID reuse. Each tracked process keeps a sliding
  window of timed over/under-threshold observations (per metric) measured
  against a clock (`ProcClock`) that tests can control — not a single
  consecutive counter and not a bare sample count.
- **Output:** ANSI table (stdout) plus an `--json` mode for scripting.
- **Build system:** SPM `Package.swift`
  - `Sources/ProcWatchCore/` — library: models, metrics collector, window
    tracker, reporter (shared with the future GUI, fully testable)
  - `Sources/ProcWatchCLI/` — executable: argument parsing, run loop
  - `Tests/ProcWatchCoreTests/` — unit tests for window/fraction logic and parsing

## 4. Architecture
```text
+------------------+      +------------------+
|   ProcWatchCLI   | ---> |   ProcWatchCore  |
| (args, loop,     |      |  Models          |
|  output)         |      |  MetricsCollector|
+------------------+      |  WindowTracker   |
                          |  Reporter        |
+------------------+      +------------------+
|    (future)      | ---> |       ^          |
|   ProcWatchApp   |      |       |          |
|   (SwiftUI GUI)  | -----+-----+          |
+------------------+
                          (shared core)
```
- **MetricsCollector**: every interval, snapshots the process table (pid,
  ppid, %cpu, rss, command, etime/start time).
- **WindowTracker**: given a snapshot, credits the real elapsed time since
  the previous snapshot to each process's sliding window of over/under-
  threshold observations per metric; reports misbehaving processes once a
  full window of time is observed and the fraction is met; drops records for
  processes that exited; resets to a fresh window on wake from sleep.
- **Reporter**: renders the live CLI table (refreshing screen or periodic
  lines) and `--json` snapshots.
- The future **GUI** imports `ProcWatchCore` and observes the same events —
  no duplicated logic.

## 5. Key decisions and reasoning
1. **In-memory window state, no persistent history** for MVP. Restarting the
   tool resets detection. Acceptable for the first version; a `--state` file
   can be added later if continuity across restarts is needed.
2. **CPU + memory via `ps`, not libproc.** Slower and slightly noisier, but
   far simpler to implement and debug, and fine at 1s granularity. The
   collector interface is deliberately narrow so the source can be swapped
   without touching the rest of the system.
3. **One shared core library.** The CLI is a thin shell over
   `ProcWatchCore`, and the GUI will reuse it. This is the single most
   important architectural decision because the GUI is on the roadmap.
4. **Key processes by (PID, start time), not PID alone.** PIDs get reused
   after processes exit, which would corrupt tracking.
5. **JSON output from day one.** Lets the GUI consume the same data model
   and makes the tool scriptable without parsing ANSI text.
6. **No privileged/root requirement.** Only standard user-space
   introspection (`ps`, process lists). No kexts, no private APIs, no
   root-only tools. This is why GPU is deferred (its only reliable sources
   are privileged or per-process-unavailable — see §8).
7. **Per-process tracking, not per-parent.** Rolling up a runaway build's
   dozens of child workers under its parent is a real but nontrivial
   feature; deferring it keeps the MVP definition of "misbehaving" crisp.
8. **Fraction-of-window rule, not consecutive streaks.** One bad sample out
   of 180 should not erase 179 seconds of genuine over-threshold behavior.
   The trade-off is that a process with a mostly-red window passes even with
   occasional slips; the `--fraction` flag makes the tolerance explicit and
   tunable. Rule: full window observed AND fraction ≥ threshold.
9. **CPU + memory in MVP; GPU later.** Mixing sources and failure modes into
   the first version would dilute the "misbehaving" definition. GPU is the
   hardest metric to source honestly on macOS, so it is its own milestone.

## 6. CLI surface (proposed)
```sh
procwatch run [--cpu-threshold 90] [--memory-threshold 2G]
              [--window 180] [--fraction 0.9] [--interval 1] [--json] [--once]
procwatch --version
```
- `run`: continuous monitoring; prints a table of currently-misbehaving
  processes (and optionally all tracked ones).
- `--once`: one snapshot, then exits (useful for tests and cron).
- CPU is always enabled; memory is enabled only when `--memory-threshold` is
  given. A process is flagged if **any** enabled metric breaches it (OR).
- `--window`: seconds of samples checked per metric (default 180).
- `--fraction`: required over-threshold fraction of the window (default 0.9).
- `--interval`: sampling interval in seconds (default 1).
- Exit codes: 0 = nothing misbehaving, 1 = misbehaving processes found,
  2 = usage/runtime error.

## 7. Milestones
- **M1 (CLI MVP):** metrics collector (CPU + RSS), window tracker
  (fraction-of-window rule), live table output, `--json`, unit tests for
  window accumulation/fraction/exit logic.
- **M2:** tests + docs + polish (colors, verbose/compact mode, `--once`,
  robust `ps` parsing for edge cases).
- **M3 (GUI):** menubar app importing `ProcWatchCore`: live offender list,
  sticky retention, acknowledge/whitelist/kill, event history, process
  details (parent, terminal, tmux pane, cwd, children). **In progress.**
  Per `PRODUCT.md` (source of truth) the only alert is the menubar icon's
  active state: **no** macOS notifications, dock icon/badge or toasts. The
  earlier "alerts (macOS notification + dock icon)" item was removed from M3
  to resolve that conflict.
- **M4 (future):** GPU tracking, once a reliable per-process source is found
  (see §8). Notification alerts, if ever wanted, would require a change to
  `PRODUCT.md` first.

## 8. Open questions / future work
1. **GPU data source.** No `ps`-equivalent exposes per-process GPU utilization
   on macOS. Options: (a) defer (recommended), (b) best-effort `ioreg` /
   IOAccelerator parsing (unreliable per-process), (c) root-only
   `powermetrics` (violates §5.6). **Decision in effect: (a) defer** (M4);
   still open for a future source.
2. **Memory threshold expression.** Absolute RSS (e.g. `2G`) vs percentage of
   system RAM. **Resolved:** absolute RSS, as implemented (`--memory-threshold`);
   revisit only with field data.
3. Should child processes roll up under their parent, or stay per-process?
   **Resolved (for now):** stay per-process; the menubar details view lists a
   process's parent and children for context.
4. When to add disk I/O / network tracking? (Proposed: after M1 ships.)
5. Notifications (macOS notification when a process crosses the fraction
   threshold) — M1 or M3? **Resolved: neither.** `PRODUCT.md` (and
   `DESIGN.md`) specify no alerts beyond the menubar active state; no
   notifications or dock icon (the app is `LSUIElement`/accessory).
6. Do we need continuity of windows across tool restarts (state file)?
   **Resolved (MVP): no.** Window state is in-memory only.
7. Should the GUI be a standalone app target in the same SPM package, or a
   separate Xcode project? **Resolved 2026-12-04:** same SPM package,
   `ProcWatchApp` executable target. `Scripts/package-app.sh` assembles the
   `.app` bundle (LSUIElement + ad-hoc signing) — see
   `docs/superpowers/specs/2026-12-04-menubar-app-design.md`.
