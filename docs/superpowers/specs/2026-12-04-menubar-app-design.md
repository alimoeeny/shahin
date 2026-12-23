# procwatch — macOS menubar app design

**Date:** 2026-12-04 · **Status:** draft for approval · **Scope:** M3

## Intent

Build the final product on top of the working M1 CLI. The CLI stays as-is
(a thin shell for scripts). The new product is a **menubar app** that
monitors processes continuously, makes the presence of a misbehaving process
always visible as an active menubar icon, and gives the user a single window
to inspect, respond to, and control offenders.

**Why:** the CLI was a proving ground. The GUI is where the tool earns its
keep — passive visibility, and fast, explicit control over runaway processes.

## Goals

1. Menubar presence: passive icon by default; active icon the moment any
   process is misbehaving (or, when in a window, the active state stays).
2. Click the icon → window with:
   - the list of current offenders, with kill / limit / whitelist controls,
   - a sticky retention list (optional, toggleable),
   - a history log of events.
3. Whitelisting a process: it stays tracked and shown in the list but never
   raises the active icon or fires alerts.
4. Killing a process: confirmation dialog with PID/command, then SIGTERM,
   a grace period, then SIGKILL.
5. Limit (soft throttling): shipped only if real experiments show it helps.
6. Events logged in memory: flag, unflag, kill, whitelist add/remove,
   acknowledge. Persistence deferred.

## Non-goals / anti-goals

- **No hard CPU cap.** macOS has no per-process cgroups; do not pretend to
  enforce one. `nice`/`renice` is the honest candidate.
- **No notifications beyond the menubar active state** (macOS alerts not
  designed yet — defer to a later milestone).
- **No per-process GPU tracking** (§8.1) — unchanged.
- **No persistence of the event history / sticky list across restarts** —
  in-memory only, deliberately. Revisit later.
- **No CLI changes in this milestone** beyond what's needed to make the CLI
  the thin shell.

## Constraints

- macOS 13+, Swift 5.9+. No root, no private APIs, no privileged helpers.
- `ps`-based collection stays (`MetricsCollector`, unchanged).
- `ProcWatchCore` remains a pure library: models, collector, window tracker,
  reporter. The app is a separate layer.
- Kill/limit operate on the user's own processes only; `kill` of a process
  the current user doesn't own fails and is reported, not fatal.

## Approaches considered

**(A) Menu bar app shells out to the CLI** and parses its output.
Rejected. A long-lived child process adds lifecycle management, stdout
parsing fragility (ANSI table isn't streamable), and — decisive — the app
still couldn't pass kill/whitelist/limit commands INTO the CLI's in-memory
state. Would require a control channel (stdin commands, socket) anyway.

**(B) Menu bar app imports `ProcWatchCore` as a library** (chosen).
Single in-process model; the core already exists and is tested (17 unit
tests); kill/whitelist/limit/ack all operate on the same in-memory state.
Matches plan §5.3 ("the CLI is a thin shell over the shared core; the GUI
will reuse it"). CLI remains a standalone convenience for scripts and is
not de-duplicated into the app.

**(C) Menu bar app packaging.**
SPM alone produces an executable, not a signed `.app` bundle — no
LSUIElement, no Info.plist, no dock-icon suppression. The GUI is an SPM
**executable target** (`ProcWatchApp`) in the same package as the core and
CLI. `Scripts/package-app.sh` assembles the `.app` bundle: copies the
binary into `Contents/MacOS/`, writes an `Info.plist` with `LSUIElement`,
and ad-hoc-signs it. Xcode still opens the SPM package for development;
the bundle is packaging, not development. This route was chosen over a
hand-written `.xcodeproj` because it was verified end-to-end (build →
bundle → launch → clean exit) in the working environment; a hand-written
project plist is fragile and could not be reliably verified there.

## What the user decided (2026-12-04)

- Menubar app, passive → active icon on detection; click opens window.
- Window contains: list of offenders + event history + controls
  (kill / limit / whitelist).
- Kill: confirmation dialog before any signal sent; SIGTERM, then SIGKILL
  after a grace; reasonable default 5s.
- Whitelist = "no alert about this process" — process stays tracked and
  shown in the list; active icon never fires for it.
- Sticky list: optional, toggleable; flagged offender stays on the list
  after dropping below threshold until acknowledged (per-entry dismiss)
  or the list is cleared. Acknowledging a still-misbehaving process hides
  it and keeps it from lighting the icon for as long as that same process
  (pid + start time) stays over the limit; once it recovers or exits the
  acknowledgement is forgotten, so a later re-flag shows it as new. Other
  processes with the same name are unaffected. Acknowledgements are
  in-memory only (not kept across restarts). A completed kill removes the
  row without another click.
- Limit is experiment-driven; first candidate is `nice`/`renice`
  (lower scheduling priority). Ship it only if experiments help.
- History is in-memory for now; persistence later.
- Kill/whitelist/limit run in the app layer. The core stays pure and
  testable.

## The parts (as designed)

### Core (new, pure, testable)

- **Retention list** (`StickyRetention`): pure value type in
  `ProcWatchCore`. Input: the current `WindowTracker.UpdateResult`
  each tick. Output: the offender list the app renders — current offenders
  plus "resolved" entries (flagged once, now below threshold) still within
  retention. Retention is gated by an `isEnabled` flag. Handles:
  - first crossing → entry added (state `active`),
  - drop below threshold → entry stays, state `resolved` (if retained),
  - acknowledge → entry removed; if it was still active, its identity is
    suppressed (hidden, no icon) while it keeps misbehaving, and forgotten
    once it leaves the misbehaving list (recovered or exited),
  - kill completed → entry removed without suppression,
  - clear → all entries removed (suppression survives until recovery/exit),
  - re-flag of a dismissed entry → entry re-added (state `active`); a
    suppressed identity is only re-added after it recovered in between,
  - disabled (toggle off) → behaves as live-only (no retention).
- **Event log** (`EventLog`): in-memory ring buffer (keep last N events,
  N = 200 is fine) of typed events: `.flag`, `.unflag`, `.kill-requested`,
  `.kill-confirmed`, `.kill-done`, `.kill-failed`, `.whitelist-added`,
  `.whitelist-removed`, `.acknowledged`, `.cleared`. All times with
  wall-clock timestamps.
- `WindowTracker` measures real elapsed time from an injectable `ProcClock`
  (tests control it); each snapshot stands for the time since the previous
  one, and a gap at least as long as the window starts a fresh window.
  `ScanScheduler` (actor) runs `ps` off the main actor, one scan at a time;
  overlapping ticks are skipped and `reset()` (wake) discards in-flight
  results. `MetricsCollector`, `Reporter` interfaces unchanged. No streak
  semantics elsewhere.

### App (new, SPM executable target `ProcWatchApp`)

- Menu bar icon (SwiftUI `MenuBarExtra`, preferred on macOS 13+;
  `NSStatusItem` is the imperative fallback): passive glyph → active glyph
  when any tracked process is `isMisbehaving` AND not whitelisted.
  Note the two differ in how the click-to-window flow is wired; the
  builder picks one.
- Clicking the icon opens a window:
  - **List** section: per entry — command, PID, %CPU, RSS, which metric
    tripped, state (active/resolved), and per-entry controls:
    `Kill` (confirms, then signals), `Limit` (experimental, per the
    experiment path), `Whitelist` toggle (icon/state change),
    `Acknowledge` (hides this entry; a still-misbehaving process stays
    hidden until it recovers).
  - **History** section: event log (newest first), with kill/whitelist
    outcomes visible.
  - **Footer/menubar toggle**: "Sticky retention" on/off switch.
- Controls run against in-memory state; **no root** is required. Kill the
  process the current user owns; kill of anything else reports the failure
  in the history log.
- Whitelist matching: **normalized command path/name** (not identity
  pid@startedAt), so respawns of the same binary stay whitelisted. This
  is a builder call; may be made more specific (e.g. allowlist per
  pid) only if we learn from that it is too broad.
- Confirm dialog for kill: shows command + PID, `Kill` / `Cancel`,
  default-focused Cancel. SIGTERM → 5s grace → SIGKILL. Log both
  confirmations and outcomes.

### Event flow (one tick)

```text
timer tick → ScanScheduler (skip if a scan is in flight)
  → collect snapshot off the main actor → tracker.update (real elapsed time)
  → publish on the main actor: retention.apply(result) → render
  → log events (flag / unflag / kill / whitelist / ack) → menubar state
```

Waking from sleep (`NSWorkspace.didWakeNotification`) resets the scheduler:
fresh measuring window, in-flight scan discarded.

### Streaming vs core: unaffected

The app runs the same detection core the CLI runs (`--interval` every N
seconds), which gives it the same per-process picture the CLI showed, with
the retention/log layers being app-side. The app's cadence is driven by a
main-run-loop timer into `ScanScheduler`; the blocking `ps` call itself runs
off the main actor so the UI never stutters on a slow scan.

## What the builder owns

- Exact SwiftUI layout (list section + history section + footer), SF Symbol
  / icon choice for passive vs active icon, window size/responsiveness.
  Also which MenuBar approach: `MenuBarExtra` vs `NSStatusItem`.
- Run loop in the app: a main-run-loop timer drives `ScanScheduler` (match
  the CLI's cadence); scans run off the main actor, overlapping ticks skip,
  and wake from sleep resets the measuring window.
- Kill escalation grace constant (default 5s), the exact event-logging
  contract, and how the kill dialog is laid out.
- Whether the menubar app uses one-process-per-entry or grouped-by-parent
  presentation (default: as-is, per-process).

## Left open (deliberately)

- **Limit/throttle mechanics** — experiments first; design the hook,
  ship the control only if it works. First candidate: `nice`/`renice`
  via app-level ops, soft throttle, reversible.
- **Event history persistence** — later milestone, after persistence of
  the sticky list is decided.
- **Notifications beyond menubar active state** — later.
- **GPU** — §8.1 of plan.md, still unresolved.

## Milestones

- **M2 (CLI polish)** — retained, but not blocking M3.
- **M3 (this design):** menubar app — menubar presence, offender window,
  sticky retention toggle, event log, kill (confirm → SIGTERM → grace →
  SIGKILL), whitelist, history. Limit is best-effort.
- **M4 (future):** GPU, persistence, notification alerts, and any
  throttle mechanics proven by experiments.

## Risks / things to verify

1. MenuBarExtra / NSStatusItem behavior on macOS 14–15 — confirm the active
   → click-to-window flow works as expected before committing to the
   layout. (Builder verifies on first run.)
2. `nice`/`renice` behavior on macOS 13+ for killing/limiting —
   experiments.
3. The core's `WindowTracker` behavior is already tested; the app must
   not duplicate the fraction/window logic. Retention/log are the only new
   state.
4. Whitelist by command name may be too broad (e.g. a browser binary) —
   accepted as the deliberate point; the list still shows the process
   so the user sees what is happening.
