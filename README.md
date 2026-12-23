# procwatch

A macOS CLI that monitors running processes and flags the ones that look
**misbehaving**: a process is flagged when it breaches a metric threshold
for at least `--fraction` of the past `--window` seconds.

CPU and memory (RSS) are tracked via `ps`. GPU is deferred (see
`plan.md` §8) — there is no reliable per-process GPU source on macOS.

## Requirements

- macOS 13+
- Swift 5.9+ toolchain (from Xcode or a toolchain distribution) — for building

## Run

```bash
swift build

# Continuous monitoring (default) — prints a live ANSI table, Ctrl-C to quit
./.build/debug/procwatch run

# Single snapshot, then exit (useful for tests/cron)
./.build/debug/procwatch run --once

# Machine-readable output
./.build/debug/procwatch run --once --json
```

Equivalent to `swift run procwatch run [--once]`.

## Options

| Flag                 | Default | Meaning                                                        |
|----------------------|---------|----------------------------------------------------------------|
| `--cpu-threshold`    | `90`    | CPU % threshold per sample                                     |
| `--memory-threshold` | off     | Absolute RSS, e.g. `512MB`, `2G` (unset = memory disabled)     |
| `--window`           | `180`   | Seconds of real time kept per metric                           |
| `--fraction`         | `0.9`   | Required over-threshold fraction of the window                 |
| `--interval`         | `1`     | Sampling interval, seconds                                     |
| `--json`             | off     | Machine-readable output instead of the ANSI table             |
| `--once`             | off     | One snapshot, then exit                                        |

Memory is enabled only when `--memory-threshold` is given; CPU is always
enabled. A process is flagged if **any** enabled metric breaches
(OR semantics).

## Exit codes

| Code | Meaning                        |
|------|--------------------------------|
| 0    | Nothing misbehaving            |
| 1    | At least one misbehaving process |
| 2    | Usage or runtime error          |

A full window must be observed before a process can be flagged (a freshly
started process cannot be declared misbehaving on its first sample).
Windows are measured in real elapsed time, not sample counts: each snapshot
stands for the time since the previous one, so slow or skipped scans do not
stretch the window. A gap at least as long as the whole window (e.g. system
sleep) starts a fresh measuring window.

## Test

```bash
swift test
```

## Menu bar app

A passive macOS menubar app built from the same `ProcWatchCore` library.
Click the menubar icon to open the offender window: the live (and sticky-
retained) offender list with scan status, per-offender controls, and an
event history. Scans run in the background (`ps` off the main actor, one at
a time; a tick that arrives while a scan is running is skipped), and waking
from sleep starts a fresh measuring window so pre-sleep samples never flag.
The app shows “Still measuring resource use…” during the first window after
launch or wake, and “No resource hogs detected” when that window is complete
and there are no rows to display.

The app flags a process if it spends at least 90% of a full 180-second window
above 90% CPU or at or above 4 GB of resident memory (RSS; 4,194,304 KiB).
To change the app's memory limit, quit procwatch, set a positive integer in
KiB with `defaults`, then relaunch. Missing or invalid values use 4 GB.

```bash
# Set the app limit to 2 GB (2,097,152 KiB).
defaults write com.procwatch.app procwatch.memoryLimitKB -int 2097152
# Restore the app default.
defaults delete com.procwatch.app procwatch.memoryLimitKB
```

This setting does not affect the CLI: CLI memory monitoring remains off
unless `--memory-threshold` is supplied.

```bash
./Scripts/package-app.sh   # swift build (release) + .build/procwatch.app
open .build/procwatch.app

# Install to /Applications, or update the installed copy. Builds whatever is
# checked out, so it also works for trying a pull request.
./Scripts/install.sh
```

Window controls:

- **Offender rows** — command, pid, CPU/RSS, and a reason caption: `high CPU`,
  `high memory`, or `high CPU and high memory`. Resolved rows keep the last
  flag reason. Rows also show `resolved`/`whitelisted` tags as applicable and
  offer **Whitelist** and **Acknowledge**, plus **Kill** while active.
- **Kill** — confirmation sheet, then SIGTERM → 5s grace → SIGKILL only if
  the process is still alive. Outcomes are recorded in the history. Once the
  kill completes, the row disappears on its own — no extra Acknowledge click.
- **Whitelist** — whitelisted processes stay visible but never activate the
  icon and produce no flag events.
- **Acknowledge** — hides the entry and stops it lighting the icon for as
  long as that same process (pid + start time) stays misbehaving. If it
  recovers and later misbehaves again, it shows up as new. Other processes
  with the same name are unaffected. Acknowledgements are forgotten when the
  process exits and are not kept across restarts.
- **Trash (header)** — clears all retained entries (no confirmation).
- **Sticky retention (footer switch)** — when off, resolved entries disappear
  immediately and the list shows live offenders only.
- **Open at login (footer switch)** — registers/unregisters the app as a login
  item (macOS `SMAppService`; appears in System Settings → General → Login
  Items). The toggle mirrors the real registration state.
- **Show process details (per-row disclosure)** — expands parent, terminal,
  working directory and child processes for the offender. For active
  offenders on a tty, the row also shows the **tmux pane** (`session:window.pane`)
  when found. The tmux lookup only checks the default tmux socket and tmux
  in `/opt/homebrew/bin`, `/usr/local/bin` or `/opt/local/bin`; otherwise
  nothing is shown.
- **History** — newest-first event log (flag/unflag, kill, whitelist,
  acknowledge/cleared), capped at 200 entries; the window previews the 15
  most recent.

The app is menu-bar-only (`LSUIElement`, no Dock icon). Icon states:

| State                      | Symbol                          | Tint   |
|------------------------------|-----------------------------------|---------|
| Idle (nothing misbehaving) | `waveform`                      | quiet  |
| Offenders flagged          | `waveform.circle.fill`          | orange |
| Collection failing         | `exclamationmark.triangle.fill` | yellow |

The app version appears beside the procwatch heading in the main window and
in the menubar icon’s context menu. Right-click (or control-click) the icon to
see the version, **Open**, and **Quit procwatch**. Left-click keeps toggling
the window; the window hides when closed.

The Finder/bundle icon is generated, not hand-drawn: `swift
Scripts/make-app-icon.swift` renders a charcoal rounded square with the
orange waveform glyph into `Resources/AppIcon.icns` (committed; re-run only
to change the design).

## Project layout

- `Sources/ProcWatchCore/` — shared library (CLI + menubar app): `Models`,
  `MetricsCollector` (ps), `WindowTracker`, `ProcClock`, `ScanScheduler`,
  `MemoryParser`, `Reporter`, `StickyRetention`, `EventLog`, `Whitelist`,
  `MenubarState`, `Transitions`, `ProcessKiller`, `ProcessContext`, `TmuxPane`
- `App/` — menubar app: `main.swift` (NSApplication), `AppModel`,
  `StatusIconController` (NSStatusItem), `OffenderListView`, `KillDialog`,
  `ProcessDetailsView`
- `Sources/ProcWatchCLI/` — entry point (argument parsing, run loop)
- `Tests/ProcWatchCoreTests/` — unit tests for window/fraction logic, parsing
- `PRODUCT.md`, `DESIGN.md` — product spec (source of truth) and visual design
- `plan.md` — design, decisions, milestones

## Roadmap

See `plan.md` §7: M1 CLI MVP (done), M2 tests/polish (in progress), M3 menubar
app (in progress: offender window, kill/whitelist/acknowledge, history, process
details are in; no notifications or dock icon by design, per `PRODUCT.md`),
M4 GPU tracking (future).
