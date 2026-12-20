# Review: menubar app vs PRODUCT.md and DESIGN.md

Method: code reading of `origin/develop` only. Nothing was built or run. Anything that needs the running app is marked **unverified**.
Paths are relative to the repo root. `AM` = `App/AppModel.swift`, `OLV` = `App/OffenderListView.swift`, `SIC` = `App/StatusIconController.swift`, `WT` = `Sources/ProcWatchCore/WindowTracker.swift`.
Work covered by shahin#1 to #4 (Linux core, whitelist key, persistence and kill identity, docs) is noted as "covered" and left out of the task list.

## 1. Requirement matrix

### PRODUCT.md

| # | Requirement | Status | Evidence |
|---|---|---|---|
| P1 | Watches processes continuously | Met | 1 s repeating timer, AM:50-53. Collection runs on the main thread (see U2). |
| P2 | Misbehaving process always visible as an active menubar icon | Met | `isMenubarActive` set from `MenubarState.isActive`, AM:165. Icon swaps symbol and tint, SIC:51-54. Stays lit until the process settles. Acknowledge does not clear it. |
| P3 | Single window to inspect, whitelist, acknowledge, kill | Met | Kill and whitelist buttons at OLV:147-158, Acknowledge at OLV:159, details at `App/ProcessDetailsView.swift:7-33`. |
| P4 | Acknowledge | Partly met | `AM.acknowledge` (AM:190) only deletes the entry. A still-misbehaving process comes back on the next tick (U1). |
| P5 | Whitelist | Partly met | Toggle at AM:275. Memory only (covered by #3). Reachable only while a row exists (U4). Key quality is covered by #2. |
| P6 | Kill | Partly met | SIGTERM, then SIGKILL after 5 s, AM:235-267. Targets a bare pid (covered by #3). The row stays as "resolved" afterwards (U6). |
| P7 | Calm by default, one orange accent when it misbehaves | Partly met | Orange `#ff9500` at SIC:53. A second accent, yellow, is used for the failure state at SIC:49 and OLV:68. |
| P8 | Not a dashboard; controls where the user already is | Partly met | Each row carries 3 controls plus a details disclosure (OLV:147-159, `ProcessDetailsView.swift:20-27`). The window also has a History pane and a footer (OLV:48-53, 195-250, 266-281). Neither is in DESIGN.md. |
| P9 | No modal-first flows | Partly met | Kill confirmation is a modal sheet, OLV:56-60 and `App/KillDialog.swift`. Acceptable for a destructive action, but it is modal. |
| P10 | Empty state: one calm line and one green check | Partly met | Green 40 pt check at OLV:95-97. It has a title plus a caption, as DESIGN.md says. The copy differs from DESIGN.md (D12). |
| P11 | No alerts beyond the menubar state | Met | No `NSAlert`, notification or badge found in `App/`. |
| P12 | Honest data, no invented precision | Unverified | The CPU figure is `ps pcpu` (`MetricsCollector.swift:28`). On macOS this is not an instantaneous value. Compare against Activity Monitor on a running app. |
| P13 | Respect reduced motion | Met | No animation in `App/` (grep for `animation`, `withAnimation` and `transition` finds nothing). |
| P14 | Idle icon dim, whitish, not loud black | Partly met | Fixed grey 0.85 in dark mode and 0.45 in light mode, SIC:60-62. It is not a template image (SIC:84). DESIGN.md says "never force white" and asks for isTemplate (D1). |
| P15 | System controls, SF Symbols, system fonts | Met | Only SwiftUI system styles are used. 40 pt at OLV:96 is specified in DESIGN.md. |
| P16 | CLI stays a thin shell | Met (out of scope) | `Sources/ProcWatchCLI/main.swift`. |

### DESIGN.md

| # | Requirement | Status | Evidence |
|---|---|---|---|
| D1 | Menubar icon: 19 pt SF Symbol, isTemplate, label colour idle and orange active | Partly met | The symbol is not set to 19 pt (SIC:73-85, size from `base.size`, **unverified**). `isTemplate = false` at SIC:84. The tint is baked in because template tint was ignored (SIC:70-72). That is a reasonable workaround, but it departs from "system-adaptive". |
| D2 | Click toggles the window; no badge count | Met | AM:76-81, 101-107. A right-click menu (Open, Quit) is an extra, AM:87-95. |
| D3 | Orange on at most 10% of a surface; none when healthy | Met | The only orange is the icon (SIC:53). Rows show no orange, so the "active-row emphasis" in DESIGN.md is not implemented, which is safe. |
| D4 | Green only for the empty-state check | Met | OLV:97. |
| D5 | Blue "resolved" tag; grey "whitelisted" tag | Met | OLV:170-173. |
| D6 | Capsule tag: colour at 15%, same-colour text, weight 500, padding 6 by 2 | Met | OLV:178-186. |
| D7 | Row: command (body) plus "pid N" (caption, secondary), metadata line, vertical padding 4 | Partly met | Padding 4 at OLV:163. The label reads "PID N" (OLV:133) rather than "pid N". It also adds the terminal, a details button and a tmux line. |
| D8 | Resolved row at 0.65 opacity | Met | OLV:164. It also adds a grey row background (OLV:117), which is an extra. |
| D9 | Title: title2 or title3, weight 600 | Met | OLV:24-26, 99-100. |
| D10 | Flat: no shadow, gradient or glass | Met | None in `App/` (**unverified** for system `List` and sheet chrome). |
| D11 | Hairline divider and inset list | Met | `Divider()` at OLV:39, 47, 51. `.listStyle(.inset)` at OLV:120. |
| D12 | Empty state: min 480x300, "No resource hogs detected", one caption, no buttons | Partly met | The title is "Nothing exceeding thresholds" (OLV:98). The caption is longer than one line of explanation (OLV:101). The min frame is on the whole view, not the empty state (OLV:55). A disabled trash button is shown in the header (OLV:28-33). |
| D13 | Window: titled, closable, miniaturizable; frame autosave; NSHostingView | Met | AM:119-131. |
| D14 | Close hides, never destroys | Met | `windowShouldClose` calls `orderOut` and returns false, AM:11-14. |
| D15 | No custom fonts | Met | |
| D16 | Copy: command + pid, never "process 1234" | Met | OLV:131-134. The kill sheet says "pid N" under the command, `KillDialog.swift:25`. |
| D17 | Reduced motion and no hover animations | Met | |
| D18 | Caption weight 400 grey for metadata | Met | OLV:142-143. |

## 2. UX and correctness issues

Severity: **High** means it breaks a core flow or misleads the user. **Med** means regular annoyance. **Low** means polish.

| ID | Sev | Area | Issue (evidence) | Fix idea |
|---|---|---|---|---|
| U1 | High | Acknowledge | Acknowledge deletes the entry (AM:190, `StickyRetention.swift` `acknowledge`). A live offender is re-added as a new active entry on the next `apply` (1 s later). The button does nothing visible for a process that is still bad. | Keep an acknowledged-identity set in the model. Hide the entry and the icon trigger until that identity unflags. |
| U2 | High | Timer | `collector.collect()` runs `ps -Aww` synchronously and blocks on `readDataToEndOfFile` on the main actor every second (AM:144, `MetricsCollector.swift:32-45`). The UI and menubar click will stutter. Tick timing is also uneven. **Unverified** how long it takes on a large process table. | Run collection in a detached task or actor. Publish results on the main actor. Skip a tick if one is still in flight. |
| U3 | Med | Timers, sleep and wake | `WT.update` counts one sample per call (WT:78-100), and the `interval` parameter is never passed (AM:145). After sleep, or a slow tick, 180 samples span more than 180 s, and pre-sleep samples can combine with post-wake ones. | Pass real elapsed time. Reset the tracker on `NSWorkspace.didWakeNotification`. |
| U4 | Med | Whitelist | Whitelist can be removed only from a visible row (OLV:155-158). After Acknowledge, Clear or resolve with sticky off, the row is gone and the whitelist entry cannot be undone. No place lists the whitelist. This gets worse once #3 persists it. | Add a "Whitelist (N)" list to the footer or the right-click menu, with a remove button for each entry. |
| U5 | Med | Whitelist | Whitelisting acts on the command key, so every process with that name is muted, with no warning (AM:275-298). Key correctness is covered by #2. | Say so in the tooltip: "Whitelist all 'node'". |
| U6 | Med | Kill flow | A successful kill leaves the row as "resolved" (it only changes when the next tick sees the pid gone). The user must also press Acknowledge. The History row says "killed" (OLV:236). | When `killDone` is recorded, remove the entry directly, or tag it "killed". |
| U7 | Med | Kill flow | Kill failure is visible only in the History pane, which needs scrolling (AM:239-243). There is no hint in the row or the sheet. SIGKILL needing elevated rights is not explained. | Show an inline caption on the row with the failure ("not permitted") for a few seconds. |
| U8 | Med | Kill flow | The 5 s grace timer is not tied to the entry (AM:252-266). If the pid is reused within 5 s, `isAlive` can SIGKILL an unrelated process. Covered by #3 (kill identity). | None here, covered by #3. |
| U9 | Med | Detection | The app uses `WindowTracker()` defaults (AM:38): CPU above 90% for 90% of 180 s. Memory is nil, so it is never checked (WT:16, 24). The UI says "resource hogs" and shows RSS, but a memory leak never lights the icon. A row does not say why it was flagged. Nothing on screen shows that the first 3 minutes after launch are a blind period. | Provide a default memory threshold and a "why flagged" caption (cpu and/or memory). Show a "warming up" hint. |
| U10 | Med | Sticky retention | Resolved entries are kept forever, with no age or count cap, and are cleared only by Acknowledge or Clear (`StickyRetention.swift` `apply`). After days the list fills with dead rows. Resolved rows also keep working Acknowledge and Whitelist buttons. Persistence is covered by #3. | Add an expiry (for example 1 h) or a cap of 20 rows, and show "resolved Xm ago". |
| U11 | Med | Window | `styleMask` has no `.resizable` (AM:120). The window is fixed at 620x420, shared between the list, a 110 pt history pane and the footer (OLV:233-250, 280). With 3 or more rows the list is cramped (**unverified**). | Add `.resizable`. |
| U12 | Med | Window and app shell | The app is `.accessory` (`App/main.swift`) and has no main menu. Cmd-W, Cmd-Q, Cmd-C (selectable text in details) are probably not wired (**unverified**). Quit is in the right-click menu only (AM:87-95). | Install a minimal main menu (App, Edit, Window). |
| U13 | Med | Login item | `setLaunchAtLogin` swallows the error and flips the toggle back with no explanation (AM:211-222). `SMAppService.mainApp` needs a stable, correctly signed bundle location, and `Scripts/package-app.sh:13` signs ad-hoc (**unverified** whether it registers from there). `.requiresApproval` shows as off. The state is synced only at launch (AM:48, 207), so a change in System Settings is not seen. | Show an inline message on failure. Re-sync when the window opens. Deep-link to Login Items for `.requiresApproval`. |
| U14 | Low | Stale state | `ageString` shows "just now" for under 5 s (OLV:85-92). With a 1 s tick it is always "just now" and carries no information. It only matters when collection fails (OLV:66-71). | Drop it when healthy. Show "last good scan Xs ago" in failure only. |
| U15 | Low | Stale state | When collection fails, the last rows stay in the list but are not marked stale (AM:178-185). The icon is yellow, not orange, so a real offender is hidden during an outage. | Dim the rows and add a "stale" tag. Keep the orange icon with a warning overlay. |
| U16 | Low | Stale state | Each tick republishes `offenders` and `history` (AM:176-177) even when nothing changed, which re-renders the SwiftUI tree every second even with the window hidden (**unverified**). | Compare before assigning, and skip publishing when the window is hidden. |
| U17 | Low | History | The unflag event has no command name (AM:160). "cleared below threshold" cannot be traced to a process. The whitelist events show the normalised key. | Pass the command through as `detail`. |
| U18 | Low | Window | No `collectionBehavior`. The window opens on its own Space, so clicking the icon can switch Spaces (**unverified**). `miniaturizable` in an accessory app can strand a window in the Dock (**unverified**). | Set `.moveToActiveSpace`. Consider removing `.miniaturizable`. |
| U19 | Low | Accessibility | The plain icon buttons (kill, whitelist, trash) have only `.help` text and no `accessibilityLabel` (OLV:28-33, 147-158). | Add labels. |
| U20 | Low | Layout | Rows reorder when a row resolves (`apply` sort). The kill button can move under the pointer mid-click. The kill sheet mitigates this. | Sort resolved below active only, and keep the order otherwise. |
| U21 | Low | Icon | `lockFocus` drawing (SIC:76-85) is deprecated and is not verified on a Retina display. The icon shape changes between active and idle (`waveform.circle.fill`), which is more than "lights up in one warm signal". | Use `NSImage.SymbolConfiguration(paletteColors:)`. |

## 3. Top 5 next tasks (each under 2 h, ordered by value)

Excluded: shahin#1 (Linux core), #2 (whitelist key), #3 (persistence and kill identity), #4 (docs).

1. **Make Acknowledge work for live offenders (U1, U6).** Size: 1.5 h.
   - Acknowledging a process that is still misbehaving hides the row and stops it lighting the icon, and it does not come back on the next tick.
   - If the process drops below threshold and re-flags later, it shows again as active.
   - After a confirmed kill the row disappears (or is tagged "killed") without a manual Acknowledge.
   - Add `StickyRetention` or model tests for both cases. Existing tests stay green.

2. **Take collection off the main thread and make timing honest (U2, U3).** Size: 2 h.
   - `ps` runs off the main actor. UI updates are published on the main actor. An overlapping tick is skipped.
   - `WindowTracker.update` receives the real elapsed interval.
   - The tracker is reset on wake from sleep.
   - Manual check: the menubar click stays responsive during a tick, and a process that was over threshold before sleep does not flag right after wake.

3. **Flag memory hogs and say why a row was flagged (U9).** Size: 1.5 h.
   - The app passes a default `memoryThresholdKB` (for example 4 GB, overridable via `UserDefaults`) to `WindowTracker`.
   - Each row shows a caption "high cpu" or "high memory", or both.
   - The window shows a "warming up" line for the first window length.
   - Tests cover the memory case, the caption selection and the warm-up state. The empty-state copy is changed to DESIGN.md's "No resource hogs detected" (D12).

4. **Whitelist management (U4, U5, U17).** Size: 1.5 h.
   - The footer or right-click menu lists the whitelisted names, each with a remove button.
   - A removed entry stops muting the process on the next tick.
   - The whitelist tooltip names the key it affects.
   - The unflag event carries the command name.
   - Persistence is not included (#3).

5. **App-shell and login-item hardening (U11, U12, U13).** Size: 2 h.
   - The window is resizable with a persisted frame.
   - A minimal main menu gives Cmd-W (close), Cmd-Q (quit) and Cmd-C (copy).
   - A failure to register the login item shows an inline message. The toggle re-syncs when the window opens, and `.requiresApproval` offers a way into System Settings.
   - Manual check from a packaged `.app` in `/Applications`.

## 4. Not verified

Not run or built, per the brief. The following need the running app: U2 timing cost, U11 and U18 window sizes and Spaces behaviour, U12 key equivalents, U13 login-item registration with the ad-hoc signature, U16 re-render cost, U21 icon rendering at 19 pt, P12 CPU figure accuracy, D1 icon size. Whether the code compiles was not checked. The `Task` closure at AM:253-264 uses `eventLog` and `history` without `self.` in one line, and this was not checked either.
