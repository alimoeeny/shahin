# Menubar App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (native) or superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the final `procwatch` menu bar app — passive menubar icon that becomes active on detection — with a window listing offenders (kill / whitelist / acknowledge / clear controls, retention toggle), an in-memory event history, and kill via SIGTERM→grace→SIGKILL. (Not shipped in this milestone: the limit/throttle control — experiment-driven, per the spec.)

**Architecture:** The app is an SPM executable target (`ProcWatchApp`) in the same package as `ProcWatchCore` (library) and `ProcWatchCLI` (thin shell). The app imports the core in-process; a new pure, testable layer (`StickyRetention`, `EventLog`, `Whitelist`, `MenubarState`, `ProcessKiller`) lives in the core. `Scripts/package-app.sh` assembles the `.app` bundle (LSUIElement + ad-hoc signing). See `docs/superpowers/specs/2026-12-04-menubar-app-design.md`.

**Tech Stack:** Swift 5.9+, macOS 13+, SwiftUI (app layer), SPM (package), XCTest (core tests). No external dependencies.

**Spec:** [docs/superpowers/specs/2026-12-04-menubar-app-design.md](../specs/2026-12-04-menubar-app-design.md)

## Global Constraints

- macOS 13+, Swift 5.9+; no root, no private APIs, no privileged helpers.
- App imports `ProcWatchCore` as a library (not a subprocess calling the CLI). CLI stays as-is.
- Core stays pure and testable: models, tracker, collector, reporter, plus the new retention/log/display/kill helpers.
- Sticky retention: optional, toggleable; resolved entries stay until acknowledged or the list is cleared; re-flag of a dismissed entry re-adds it; when disabled the list shows live offenders only.
- Whitelist: by normalized command key (lowercased basename, trimmed, collapsed whitespace); process stays tracked and shown; no icon activation, no events.
- Kill: confirmation dialog (Cancel focused, shows command + PID) → SIGTERM → 5s grace (probe alive) → SIGKILL. Failure is logged, never fatal.
- History: in-memory, newest first, 200-entry cap, dropped FIFO.
- Event kinds: flag, unflag, killRequested, killConfirmed, killDone, killFailed, whitelistAdded, whitelistRemoved, acknowledged, cleared.
- ProcessKiller: `kill(pid,0)` liveness probe; kill by raw PID via Darwin, never by spawned-process ownership.

## Review Focus

- **Kill escalation / process death races:** grace expires → SIGKILL only while alive (probe via `kill(pid, 0)`); a process that's already exited (ESRCH) or can't be signaled (EPERM/ownership) must record `killFailed`, never crash or loop — pinned in Task 8.
- **Whitelisted offenders:** listed but no icon activation, no events recorded — pinned in Task 7 (wiring) and Task 3 (matching logic).
- **Retention toggles:** resolved entries disappear when retention is disabled; active entries remain; toggling back on rebuilds from live offenders only — pinned in Task 1 and Task 6 (wiring).
- **Event-log cap:** 200 entries; oldest drop silently, newest kept — pinned in Task 2.
- **flag/unflag dedupe:** one flag event per identity-flag transition per tick, never per tick — pinned by the pure `Transitions.diff` helper with tests in Task 5 step 1.

---

### Task 1: StickyRetention (core)

**Files:**
- Create: `Sources/ProcWatchCore/StickyRetention.swift`
- Test: `Tests/ProcWatchCoreTests/StickyRetentionTests.swift`

**Interfaces:**
- Consumes: `TrackedProcess` (from `Models.swift`)
- Produces: `StickyRetention` type (used by the app in Task 5)

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import ProcWatchCore

final class StickyRetentionTests: XCTestCase {
    private func makeTracked(identity: String, pid: Int, rssKB: Int = 1000, cpu: Double = 95.0, isMisbehaving: Bool = true) -> TrackedProcess {
        TrackedProcess(
            identity: identity, pid: pid, command: "llama.cpp-server",
            startedAt: "2026-12-04 09:00:00", rssKB: rssKB, cpuPercent: cpu,
            cpuSamples: 180, cpuOver: 180, memorySamples: 180, memoryOver: 0,
            isMisbehaving: isMisbehaving
        )
    }

    func testFirstCrossingAddsEntry() { ... }
    func testDropBelowThresholdStaysResolved() { ... }
    func testFieldsUpdateOnReapply() { ... }
    func testAcknowledgeRemovesEntry() { ... }
    func testClearRemovesAll() { ... }
    func testReFlagAfterAcknowledgeReaddsWithFreshTimestamp() { ... }
    func testDisableRetentionDropsResolvedKeepsActive() { ... }
    func testReenableRebuildsFromLiveOnly() { ... }
    func testActiveEntriesSortFirstThenResolved() { ... }
}
```

Write each test as a `func testX()` with concrete assertions using the `now: Date` parameter (`Date(timeIntervalSince1970: 1_783_000_000)` etc.).

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter StickyRetentionTests`
Expected: FAIL — `StickyRetention` not defined.

- [ ] **Step 3: Implement `Sources/ProcWatchCore/StickyRetention.swift`**

```swift
import Foundation

public struct StickyRetention {
    public struct Entry: Equatable, Identifiable {
        public let identity: String
        public let pid: Int
        public let command: String
        public let startedAt: String
        public var firstSeenAt: Date
        public var lastActiveAt: Date
        public var isActive: Bool
        public var rssKB: Int
        public var cpuPercent: Double
        public var id: String { identity }
    }

    public private(set) var entries: [Entry] = []
    public private(set) var isEnabled: Bool

    public init(isEnabled: Bool = true) { self.isEnabled = isEnabled }

    public mutating func setEnabled(_ enabled: Bool)
    public mutating func apply(_ misbehaving: [TrackedProcess], now: Date = Date())
    public mutating func acknowledge(_ identity: String)
    public mutating func clear()
}
```

Behavior:
- `apply`: for each process in `misbehaving`, upsert an entry (update `pid/command/startedAt/rssKB/cpuPercent/lastActiveAt`, `isActive = true`); if no entry exists, insert with `firstSeenAt = lastActiveAt = now`. For entries not in `misbehaving`: if `isEnabled` → `isActive = false` (leave `lastActiveAt` as the last activation time); if `!isEnabled` → drop the entry. Sort: active first, then resolved, each sorted by `lastActiveAt` desc.
- `setEnabled(true)`: no-op beyond flipping the flag. `setEnabled(false)`: drop resolved entries (active entries remain).
- `acknowledge(_ identity:)`: remove the entry.
- `clear()`: empty everything.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter StickyRetentionTests`
Expected: PASS (all 9)

- [ ] **Step 5: Commit**

```bash
git add Sources/ProcWatchCore/StickyRetention.swift Tests/ProcWatchCoreTests/StickyRetentionTests.swift
git commit -m "feat: add StickyRetention for offender list retention"
```

### Task 2: EventLog (core)

**Files:**
- Create: `Sources/ProcWatchCore/EventLog.swift`
- Test: `Tests/ProcWatchCoreTests/EventLogTests.swift`

**Interfaces:**
- Consumes: `Foundation.Date`
- Produces: `EventLog` (used by the app in Task 6)

- [ ] **Step 1: Write the failing test**

```swift
final class EventLogTests: XCTestCase {
    func testRecordPrependsNewestFirst() { ... }
    func testCapIs200DropsOldest() { ... }
    func testRecordWithExplicitTimestampIsStoredAsIs() { ... }
    func testIdentityAndDetailAreOptional() { ... }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter EventLogTests`
Expected: FAIL — `EventLog` not defined.

- [ ] **Step 3: Implement `Sources/ProcWatchCore/EventLog.swift`**

```swift
import Foundation

public struct EventLog {
    public enum Kind: String, Equatable, Hashable {
        case flag, unflag, killRequested, killConfirmed, killDone, killFailed
        case whitelistAdded, whitelistRemoved, acknowledged, cleared
    }

    public struct Entry: Equatable {
        public let kind: Kind
        public let identity: String?   // nil for list-wide events (cleared)
        public let detail: String?     // e.g. command name, "SIGTERM sent", failure reason
        public let at: Date
    }

    public private(set) var entries: [Entry] = []

    public init(maxEntries: Int = 200)
    public mutating func record(_ kind: Kind, identity: String? = nil, detail: String? = nil, at: Date = Date())
}
```

Behavior: `record` prepends a new entry; once the log exceeds the cap, drops the oldest entries (from the tail). `entries` returns newest-first.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter EventLogTests`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/ProcWatchCore/EventLog.swift Tests/ProcWatchCoreTests/EventLogTests.swift
git commit -m "feat: add in-memory EventLog"
```

### Task 3: Whitelist + MenubarState helpers (core)

**Files:**
- Create: `Sources/ProcWatchCore/Whitelist.swift`
- Create: `Sources/ProcWatchCore/MenubarState.swift`
- Test: `Tests/ProcWatchCoreTests/WhitelistTests.swift`
- Test: `Tests/ProcWatchCoreTests/MenubarStateTests.swift`

**Interfaces:**
- Consumes: `TrackedProcess` (from `Models.swift`)
- Produces: `Whitelist.key(for:)` and `MenubarState.isActive(misbehaving:whitelisted:)` (used by the app in Task 5)

- [ ] **Step 1: Write the failing test**

```swift
final class WhitelistTests: XCTestCase {
    func testKeyFromFullPathBasename() {
        XCTAssertEqual(Whitelist.key(for: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"), "google chrome")
    }
    func testKeyFromShortName() {
        XCTAssertEqual(Whitelist.key(for: "llama.cpp-server"), "llama.cpp-server")
    }
    func testKeyCollapsesWhitespaceAndLowercases() {
        XCTAssertEqual(Whitelist.key(for: "  Some  Process  Name  "), "some process name")
    }
}

final class MenubarStateTests: XCTestCase {
    func testNoMisbehavingMeansInactive() { ... }
    func testOneNonWhitelistedMeansActive() { ... }
    func testAllWhitelistedMeansInactive() { ... }
    func testOneWhitelistedOneNotMeansActive() { ... }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter "WhitelistTests|MenubarStateTests"`
Expected: FAIL — types not defined.

- [ ] **Step 3: Implement**

`Whitelist.swift`:
```swift
public enum Whitelist {
    /// Normalized key used for whitelist matching: lowercased basename, trimmed,
    /// whitespace collapsed.
    public static func key(for command: String) -> String
}
```
`MenubarState.swift`:
```swift
public enum MenubarState {
    public static func isActive(misbehaving: [TrackedProcess], whitelisted: Set<String>) -> Bool
}
```
`isActive`: returns true iff any entry in `misbehaving` has `Whitelist.key(for: $0.command)` not in `whitelisted`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter "WhitelistTests|MenubarStateTests"`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/ProcWatchCore/Whitelist.swift Sources/ProcWatchCore/MenubarState.swift Tests/ProcWatchCoreTests/WhitelistTests.swift Tests/ProcWatchCoreTests/MenubarStateTests.swift
git commit -m "feat: add Whitelist and MenubarState helpers"
```

### Task 4: App target + bundle packaging

**Files:**
- Modify: `Package.swift` (add executable target + executable product)
- Create: `App/ProcWatchApp.swift`
- Create: `Resources/Info.plist`
- Create: `Scripts/package-app.sh`
- (Append `Append the build bundle name` to `.gitignore` — verify it's already covered by the existing `.build/` rule)

**Interfaces:**
- Consumes: `ProcWatchCore` (library target)
- Produces: `ProcWatchApp` executable target + `.app` bundle produced by `Scripts/package-app.sh`

- [ ] **Step 1: Write the failing test**

No dedicated unit test — this task proves a launchable skeleton builds. Verification command in Step 4 is the test.

- [ ] **Step 2: Add the target**

`Package.swift` — after the `ProcWatchCLI` target/product blocks, add:
```swift
.executableTarget(name: "ProcWatchApp", dependencies: ["ProcWatchCore"], path: "App")
```
and `.executable(name: "ProcWatchApp", targets: ["ProcWatchApp"])` to products. Keep all existing targets/products unchanged.

- [ ] **Step 3: Implement `App/ProcWatchApp.swift`** — minimal SwiftUI app:

```swift
import SwiftUI

@main
struct ProcWatchApp: App {
    var body: some Scene {
        WindowGroup {
            Text("procwatch")
        }
        .windowStyle(.titleBar)
    }
}
```

(The menubar icon and window content land in Task 5; the target must build and launch first.)

- [ ] **Step 4: Add `Resources/Info.plist` + `Scripts/package-app.sh`**

`Resources/Info.plist` (ad-hoc signed, agent-mode):
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ProcWatchApp</string>
    <key>CFBundleIdentifier</key><string>com.procwatch.app</string>
    <key>CFBundleName</key><string>procwatch</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSUIElement</key><true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict>
</plist>
```
`Scripts/package-app.sh` (chmod +x):
```sh
#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
swift build -c release
APP="$ROOT/.build/procwatch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/.build/release/ProcWatchApp" "$APP/Contents/MacOS/ProcWatchApp"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
echo "Built $APP"
```

- [ ] **Step 5: Verify build + launch**

Run: `swift build 2>&1 | tail -5` — Expected: builds all targets cleanly.
Run: `./Scripts/package-app.sh && open .build/procwatch.app && sleep 3 && pgrep -fl "procwatch" && kill $(pgrep -f "procwatch" | head -1)` — Expected: `pgrep` reports the app process; no errors.

- [ ] **Step 7: Commit**

```bash
git add Package.swift App/ProcWatchApp.swift Resources/Info.plist Scripts/package-app.sh
git commit -m "feat: add ProcWatchApp target and .app bundle packaging"
```

### Task 5: App loop + live menubar icon + live offender list

**Files:**
- Create: `App/AppModel.swift`
- Create: `App/OffenderListView.swift`
- Create: `App/MenubarIconController.swift` (NSStatusItem, passive → active glyph)
- Modify: `App/ProcWatchApp.swift` (wire up AppModel + WindowGroup content)

**Interfaces:**
- Consumes: `ProcWatchCore` — `MetricsCollector`, `WindowTracker`, `StickyRetention`, `EventLog`, `Whitelist`, `MenubarState` (from Tasks 1–3).
- Produces: a running app that collects every 1s, shows the live offender list in the window, and flips the menubar icon passive → active when any non-whitelisted process is misbehaving.

- [ ] **Step 1: Add the pure flag/unflag transition helper**

Create `Sources/ProcWatchCore/Transitions.swift`:
```swift
public enum Transitions {
    /// Identities flagged since the previous tick (current - previous) and
    /// identities unflagged since then (previous - current).
    public static func diff(previous: Set<String>, current: Set<String>) -> (flagged: Set<String>, unflagged: Set<String>)
}
```
Test: `Tests/ProcWatchCoreTests/TransitionsTests.swift` — `testDiffBaseline` (both sets empty → empty), `testDiffNewFlags` (current = ["a","b"], previous = ["a"] → flagged = {"b"}, unflagged = {}), `testDiffUnflag` (current = ["a"], previous = ["a","b"] → unflagged = {"b"}). Verify fails (`swift test --filter TransitionsTests`), then passes.

- [ ] **Step 2: Implement the loop skeleton**

`AppModel.swift`:
```swift
@MainActor
final class AppModel: ObservableObject {
    @Published var offenders: [StickyRetention.Entry] = []
    @Published var history: [EventLog.Entry] = []
    @Published var isMenubarActive = false
    @Published var stickyEnabled = true
    @Published var whitelisted: Set<String> = []

    // Internal state (private): tracker: WindowTracker = WindowTracker(),
    // retention: StickyRetention = StickyRetention(),
    // eventLog: EventLog = EventLog(),
    // previousIdentities: Set<String> = []

    func tick(now: Date = Date())
}
```
`tick()`: collect → `tracker.update(snapshot: snapshots)` → via `Transitions.diff(previous: current:)`, record `.flag`/`.unflag` events (via `EventLog.record`, one per identity per tick) → `retention.apply(misbehaving, now:)` → publish offenders/history → set icon state via `MenubarState.isActive(misbehaving: whitelisted:)`. Only non-whitelisted misbehaving identities participate in the diff.

Loop: `Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true)` (scheduled on the main run loop) from Task 4's `App` body.

- [ ] **Step 3: Implement `MenubarIconController`**

Plain `NSStatusItem` (not SwiftUI `MenuBarExtra`): a `NSStatusItem` assigned in an `App` delegate/`applicationDidFinishLaunching` path. Two images: passive SF Symbol, active SF Symbol — builder's pick (e.g. `waveform` → `exclamationmark.waveform`).

- [ ] **Step 4: Implement `OffenderListView`** — window content: title + empty-state, else a list of offenders rendering per row: `command (pid)  cpu: %  RSS: MB  state` — active rows fully shown; resolved rows show a "resolved" tag. Whitelisted rows show a "whitelisted" tag.

- [ ] **Step 5: Wire `App/ProcWatchApp.swift`**

`.windowStyle(.titleBar)` + `Window { OffenderListView() }` + `AppDelegate`-ish wiring (or `@StateObject` in the scene). Keep a single window; menubar icon reflects tracker state independent of window visibility.

- [ ] **Step 6: Verify**

Run: `swift build && ./Scripts/package-app.sh && open .build/procwatch.app && sleep 5 && pgrep -f "procwatch"` — Expected: process runs; no crash. (Visual check of list view requires an interactive window; verify compile + process alive.)

- [ ] **Step 7: Commit**

```bash
git add App/
git commit -m "feat: add live offender list, menubar icon, and tracker loop"
```

### Task 6: Retention toggle + acknowledge + clear + history display

**Files:**
- Modify: `App/AppModel.swift`
- Modify: `App/OffenderListView.swift` (+ new section for history)

**Interfaces:**
- Consumes: `StickyRetention` (`setEnabled`, `acknowledge`, `clear`) and `EventLog` (`record`)
- Produces: footer retention toggle + per-entry acknowledge button + clear-all + event-history section in the window

- [ ] **Step 1: Implement retention + ack/clear actions in `AppModel`**

```swift
func toggleRetention(_ enabled: Bool)
func acknowledge(_ entry: StickyRetention.Entry)
func clearList()
```
`toggleRetention`: `retention.setEnabled(enabled)`, publish. `acknowledge(entry)`: `retention.acknowledge(identity)`, record `.acknowledged`. `clearList()`: `retention.clear()`, record `.cleared`.

- [ ] **Step 2: Implement the window UI**

Footer toggle (`switch`): "Sticky retention". Per-entry: `Acknowledge` button (resolved entries) or `Acknowledge` + button on active entries (both remove the entry; it may re-appear on the next tick if still flagged). Clear button: trash icon → confirm-less; clears entries + logs `.cleared`. History section below the list: `history
// newest first` rows (`kind` + `detail` + `at` as HH:MM:SS).

- [ ] **Step 3: Verify**

Run: `swift build && ./Scripts/package-app.sh && open .build/procwatch.app` — Expected: app runs; toggle off drops resolved entries; ack/clear work.

- [ ] **Step 4: Commit**

```bash
git add App/
git commit -m "feat: add retention toggle, acknowledge/clear, history section"
```

### Task 7: Whitelist toggle (per-offender)

**Files:**
- Modify: `App/AppModel.swift`
- Modify: `App/OffenderListView.swift`

**Interfaces:**
- Consumes: `Whitelist.key(for:)`
- Produces: per-entry whitelist toggle; whitelisted rows show a "whitelisted" tag; icon never activates; no flag/unflag events for whitelisted processes

- [ ] **Step 1: Implement toggle action**

```swift
func toggleWhitelist(_ entry: StickyRetention.Entry)
```
`toggleWhitelist`: compute `Whitelist.key(for: entry.command)`; if in `whitelisted` → remove + `.whitelistRemoved` event; else add + `.whitelistAdded` event. Publish offenders, whitelisted set, and icon state (recompute `MenubarState.isActive` with current whitelist).

Also: in `tick()`, flag/unflag transitions must be computed over **non-whitelisted** misbehaving processes only — a whitelisted process never produces `.flag`/`.unflag` events.

- [ ] **Step 2: Implement UI**

Per-entry `Whitelist` button (shield icon) + "whitelisted" tag row on whitelisted entries. Toggle reflects state.

- [ ] **Step 3: Verify**

Run: `swift build && ./Scripts/package-app.sh && open .build/procwatch.app` — Expected: app runs; toggling a whitelisted offender hides the active icon and stops event recording for it.

- [ ] **Step 4: Commit**

```bash
git add App/
git commit -m "feat: add per-offender whitelist toggle"
```

### Task 8: Kill flow (core + app)

**Files:**
- Create: `Sources/ProcWatchCore/ProcessKiller.swift`
- Test: `Tests/ProcWatchCoreTests/ProcessKillerTests.swift`
- Create: `App/KillDialog.swift`
- Modify: `App/AppModel.swift`
- Modify: `App/OffenderListView.swift`

**Interfaces:**
- Consumes: `ProcessSnapshot`/`TrackedProcess` (entries in the kill flow)
- Produces: `ProcessKiller` (core) + kill dialog in the window

- [ ] **Step 1: Write the failing test**

```swift
final class ProcessKillerTests: XCTestCase {
    func testSIGTERMKillsSpawnedProcess() { ... }   // spawns /bin/sleep 30, term, assert exited within 5s
    func testForceKillKillsStubbornProcess() { ... } // spawns /bin/sleep 30, TERM, then force kills if still alive
    func testIsAliveProbe() { ... }                  // spawn sleep, probe -> true, terminate, probe -> false
    func testKillFailedReturnsFalseForDeadPid() { ...} // kill on nonexistent PID returns false
}
```
In tests, spawn via `Foundation.Process()` (`/bin/sleep 30`, `waitUntilExit` with timeout).

- [ ] **Step 2: Verify it fails**

Run: `swift test --filter ProcessKillerTests` — Expected: FAIL.

- [ ] **Step 3: Implement `ProcessKiller`**

```swift
import Foundation
import Darwin

public enum ProcessKiller {
    /// SIGTERM. Returns true when the signal was delivered (0/already-exited is not an error).
    public static func terminate(pid: Int) -> Bool
    /// SIGKILL. Returns true when the signal was delivered.
    public static func forceKill(pid: Int) -> Bool
    /// Probe: true iff the process can still be signaled (kill(pid, 0) — true even for EPERM,
    /// false only on ESRCH).
    public static func isAlive(pid: Int) -> Bool
}
```
Use `kill(pid_t, sig)` from `Darwin`. `terminate`/`forceKill` return `result == 0`; `isAlive` returns `result == 0 || errno == EPERM`.

- [ ] **Step 4: Verify it passes**

Run: `swift test --filter ProcessKillerTests` — Expected: PASS

- [ ] **Step 5: Implement the app kill flow**

`AppModel`:
```swift
func requestKill(_ entry: StickyRetention.Entry)   // opens dialog; on confirm → killSequence
func cancelKill()
```
Dialog (`KillDialog.swift`): SwiftUI `.sheet` presenting `KillConfirmationView` (command + pid shown; Cancel focused; `Kill` button destructive). On confirm: record `.killRequested`, `ProcessKiller.terminate(pid)`, record `.killConfirmed`; schedule 5s grace Timer; on grace expiry, if `ProcessKiller.isAlive(pid)`, `ProcessKiller.forceKill(pid)`; record `.killDone` (detail: "SIGTERM" or "SIGKILL after grace") or `.killFailed` (detail: reason).

- [ ] **Step 6: Verify**

Run: `swift build && ./Scripts/package-app.sh && open .build/procwatch.app` — Expected: app runs; kill dialog appears; SIGTERM → grace → SIGKILL flow works; events appear.

- [ ] **Step 7: Commit**

```bash
git add Sources/ProcWatchCore/ProcessKiller.swift Tests/ProcWatchCoreTests/ProcessKillerTests.swift App/
git commit -m "feat: add kill flow — confirm dialog, SIGTERM, grace, SIGKILL"
```

### Task 9: Final verification + docs

**Files:**
- Modify: `README.md` (menu bar app usage + packaging steps)
- Modify: `plan.md` §8 (GPU decision still open)

- [ ] **Step 1: Verify full test suite + CLI unchanged**

Run: `swift test` — Expected: all tests pass (existing 17 + new).
Run: `./.build/debug/procwatch --once --json` — Expected: exit 0 or 1, JSON output parseable.

- [ ] **Step 2: Update README**

Add a "Menu bar app" section: `./Scripts/package-app.sh` produces `.build/procwatch.app`; quit it from the menubar menu (or `Cmd-Q`).

- [ ] **Step 3: Commit**

```bash
git add README.md plan.md
git commit -m "docs: document menubar app in README"
```

---

## Self-Review Checklist

- **Spec coverage:** menubar presence → Task 5; offender list window → Task 5; sticky retention with toggle → Task 1 + Task 6; history log → Task 2 + Task 6; whitelist with no-alerts semantics → Task 3 + Task 7; kill (confirm → SIGTERM → grace → SIGKILL) → Task 8; event kinds → Task 2 + app wiring; CLI unchanged → Task 9; dselected packaging (SPM + bundle script) → Task 4.
- **Type consistency:** `TrackedProcess.identity` is the key for retention/whitelist/icons; `StickyRetention.Entry.id == identity`; `EventLog.Entry.kind` matches the spec event list.
- **Review Focus:** each pinned failure mode has a test in an owning task (Task 2: log cap; Task 1: retention toggles; Task 8: kill races; Task 3+7: whitelisted silence).
