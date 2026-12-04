# Process Resource Watcher (macOS) — Plan

## 1. Goal
A macOS command-line tool that continuously monitors running processes,
flags the ones that look "misbehaving", and prints a report. A SwiftUI GUI
comes later on top of the same core.

## 2. What counts as "misbehaving" (MVP)
- Threshold: process using **> 90% CPU**
- Sustained: **more than 3 consecutive minutes (180 seconds)**
- Detection granularity: sample every **1 second**
- "Consecutive" means uninterrupted time; a single sample at or below
  threshold resets the streak.

Out of scope for MVP (planned later): memory, disk I/O, network usage,
per-user filtering, history/trend charts, alerting/notifications, per-parent
rolled-up totals.

## 3. Tech choices
- **Language / toolchain:** Swift 5.9+, Swift Package Manager (SPM).
  - Rationale: macOS native; the later GUI will be SwiftUI, so the CLI and
    GUI can share one core library. No Python runtime dependency.
- **CLI framework:** ArgumentParser (via SPM) for flags and subcommands.
- **Process metrics source:** `ps` snapshots (parsed in Swift) for MVP.
  - Rationale: simple, debuggable, and fast enough at 1s sampling. If overhead
    becomes an issue, we can swap the `MetricsCollector` to libproc without
    touching the tracker/reporter.
- **Tracking state:** in-memory tracker keyed by (PID, process start time)
  to avoid misattribution after PID reuse.
- **Output:** ANSI table (stdout) plus an `--json` mode for scripting.
- **Build system:** SPM `Package.swift`
  - `Sources/ProcWatchCore/` — library: models, metrics collector, streak
    tracker, reporter (shared with the future GUI, fully testable)
  - `Sources/ProcWatchCLI/` — executable: argument parsing, run loop
  - `Tests/ProcWatchCoreTests/` — unit tests for streak logic and parsing

## 4. Architecture
```
+------------------+      +------------------+
|   ProcWatchCLI   | ---> |   ProcWatchCore  |
| (args, loop,     |      |  Models          |
|  output)         |      |  MetricsCollector|
+------------------+      |  StreakTracker   |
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
- **StreakTracker**: given a snapshot, updates per-process continuous
  over-threshold time; emits "misbehaving" events when a streak crosses the
  threshold; resets when the process drops below it or exits.
- **Reporter**: renders the live CLI table (refreshing screen or periodic
  lines) and `--json` snapshots.
- The future **GUI** imports `ProcWatchCore` and observes the same events —
  no duplicated logic.

## 5. Key decisions and reasoning
1. **In-memory streaks, no persistent history** for MVP. Restarting the tool
   resets detection. Acceptable for the first version; a `--state` file can
   be added later if continuity across restarts is needed.
2. **CPU sampling via `ps` parsing** instead of libproc. Slower and
   slightly noisier, but far simpler to implement and debug, and fine at
   1s granularity. The collector interface is deliberately narrow so the
   source can be swapped without touching the rest of the system.
3. **One shared core library.** The CLI is a thin shell over
   `ProcWatchCore`, and the GUI will reuse it. This is the single most
   important architectural decision because the GUI is on the roadmap.
4. **Key processes by (PID, start time), not PID alone.** PIDs get reused
   after processes exit, which would corrupt streak bookkeeping.
5. **JSON output from day one.** Lets the GUI consume the same data model
   and makes the tool scriptable without parsing ANSI text.
6. **No privileged/root requirement.** Only standard user-space
   introspection (`ps`, process lists). No kexts, no private APIs.
7. **Per-process tracking, not per-parent.** Rolling up a runaway build's
   dozens of child workers under its parent is a real but nontrivial
   feature; deferring it keeps the MVP definition of "misbehaving" crisp.
8. **CPU-only in MVP.** Memory/disk tracking is a later milestone; mixing
   sources and failure modes into the first version would dilute the
   "misbehaving" definition.

## 6. CLI surface (proposed)
```
procwatch run [--threshold 90] [--duration 180] [--interval 1]
              [--json] [--once]
procwatch --version
```
- `run`: continuous monitoring; prints a table of currently-misbehaving
  processes.
- `--once`: one snapshot, then exits (useful for tests and cron).
- Exit codes: 0 = nothing misbehaving, 1 = misbehaving processes found,
  2 = usage/runtime error.

## 7. Milestones
- **M1 (CLI MVP):** metrics collector, streak tracker, live table output,
  `--json`, unit tests for streak accumulation/reset/exit logic.
- **M2:** tests + docs + polish (colors, verbose/compact mode, `--once`,
  robust `ps` parsing for edge cases).
- **M3 (GUI):** SwiftUI app importing `ProcWatchCore`, live list,
  streak-duration aging display, alerts (macOS notification + dock icon).

## 8. Open questions / future work
1. Should child processes roll up under their parent, or stay per-process?
   (MVP: per-process.)
2. When to add memory/disk I/O tracking? (Proposed: after M1 ships.)
3. Notifications (macOS notification when a streak crosses 3 minutes) —
   M1 or M3? (Proposed: M3.)
4. Do we need continuity of streaks across tool restarts (state file)?
   (MVP: no.)
5. Should the GUI be a standalone app target in the same SPM package, or a
   separate Xcode project? (Proposed: same SPM package, `ProcWatchApp`
   target.)
