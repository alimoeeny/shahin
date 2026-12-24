import AppKit
import Foundation
import ServiceManagement
import SwiftUI
import ProcWatchCore

/// Single source of truth for the running app: scan loop, sticky retention,
/// event history, menubar icon state and window visibility. UI state is
/// @MainActor-isolated; `ps` runs off the main actor in ScanScheduler and
/// results are published back here. Waking from sleep starts a fresh
/// measuring window.
@MainActor
final class AppModel: ObservableObject {
    let versionLabel: String? = {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !version.isEmpty else { return nil }
        return "Version \(version)"
    }()

    @Published var offenders: [StickyRetention.Entry] = []
    private(set) var terminals: [String: String] = [:]
    @Published var history: [EventLog.Entry] = []
    @Published var isMenubarActive = false
    @Published var stickyEnabled = true
    @Published private(set) var whitelist = WhitelistManager()
    /// The whitelisted keys; derived from the manager so views and the icon
    /// state always read the same source of truth.
    var whitelisted: Set<String> { whitelist.keys }
    @Published var collectionFailed = false
    @Published private(set) var isMeasuring = true
    @Published var lastScanAt: Date? = nil
    @Published var pendingKill: StickyRetention.Entry? = nil
    @Published private(set) var launchAtLogin = LaunchAtLoginState()
    /// Whether the whitelist list popover is shown (footer button or icon menu).
    @Published var isWhitelistPresented = false

    private var menubarIcon: StatusIconController?
    private var window: NSWindow?

    private let collector = MetricsCollector()
    /// Scans run off the main actor, one at a time; overlapping ticks skip.
    private lazy var scheduler: ScanScheduler = {
        let collector = self.collector
        let tracker = WindowTracker(config: AppDetectionSettings.config(defaults: defaults))
        return ScanScheduler(collect: { try collector.collect() }, tracker: tracker)
    }()
    private var scanGeneration = 0
    private var isResettingScan = false
    private var retention = StickyRetention()
    private var eventLog = EventLog()
    private var previousIdentities: Set<String> = []
    /// Last command seen per identity while flagged, so an unflag event can
    /// name the process even after it exits (U17). Pruned to relevant rows.
    private var lastKnownCommands: [String: String] = [:]
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var isRunning = false

    // MARK: - Lifecycle

    private let defaults = UserDefaults.standard

    private func loadSettings() {
        let settings = PersistedSettings.decode(defaults.data(forKey: PersistedSettings.defaultsKey))
        whitelist = WhitelistManager(settings: settings)
        stickyEnabled = settings.stickyEnabled
        retention.setEnabled(settings.stickyEnabled)
    }

    private func saveSettings() {
        let settings = whitelist.settings(stickyEnabled: stickyEnabled)
        defaults.set(settings.encode(), forKey: PersistedSettings.defaultsKey)
    }

    func start() {
        loadSettings()
        attachIcon()
        syncLaunchAtLogin()
        isRunning = true
        observeWake()
        requestScan()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.requestScan() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        menubarIcon?.remove()
        menubarIcon = nil
        window?.orderOut(nil)
        window = nil
    }

    private func attachIcon() {
        guard menubarIcon == nil else { return }
        let controller = StatusIconController(
            passiveSymbol: "waveform",
            activeSymbol: "waveform.circle.fill",
            action: #selector(menubarClicked)
        )
        controller.buttonTarget(target: self)
        controller.isActive = isMenubarActive
        controller.isFailure = collectionFailed
        menubarIcon = controller
    }

    @objc private func menubarClicked() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
        } else {
            toggleWindow()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        if let versionLabel {
            let versionItem = menu.addItem(withTitle: versionLabel, action: nil, keyEquivalent: "")
            versionItem.isEnabled = false
            menu.addItem(.separator())
        }
        let openItem = menu.addItem(withTitle: "Open", action: #selector(showWindow), keyEquivalent: "")
        openItem.target = self
        let whitelistItem = menu.addItem(withTitle: "Manage Whitelist…", action: #selector(showWhitelistFromMenu), keyEquivalent: "")
        whitelistItem.target = self
        menu.addItem(.separator())
        let quitItem = menu.addItem(withTitle: "Quit procwatch", action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = self
        menubarIcon?.showMenu(menu)
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }

    func toggleWindow() {
        if let window, window.isVisible, window.isKeyWindow, NSApp.isActive {
            window.orderOut(nil)
        } else {
            showWindow()
        }
    }

    @objc private func showWindow() {
        syncLaunchAtLogin()
        let window = self.window ?? makeWindow()
        self.window = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Icon right-click → open the window with the whitelist list presented.
    @objc private func showWhitelistFromMenu() {
        showWindow()
        isWhitelistPresented = true
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "procwatch"
        // Standard Close works without destroying the SwiftUI hierarchy.
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: OffenderListView(model: self))
        hosting.frame = window.contentView?.bounds ?? hosting.frame
        window.contentView = hosting
        window.contentMinSize = OffenderListView.minimumSize
        if !window.setFrameUsingName("procwatch-main") {
            window.center()
        }
        window.setFrameAutosaveName("procwatch-main")
        return window
    }

    // MARK: - Scan loop

    /// One timer tick: ask the scheduler for a scan. If a scan is still
    /// running the scheduler skips this tick; `ps` never runs on the main
    /// actor and results come back via `apply`.
    private func requestScan() {
        guard isRunning, !isResettingScan else { return }
        let scheduler = self.scheduler
        let generation = scanGeneration
        Task {
            guard scanGeneration == generation else { return }
            await scheduler.tick(
                onResult: { outcome in
                    Task { @MainActor [weak self] in
                        guard let self, self.scanGeneration == generation else { return }
                        self.apply(outcome)
                    }
                },
                onFailure: { _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.scanGeneration == generation else { return }
                        self.scanFailed()
                    }
                }
            )
        }
    }

    /// Publish one completed background scan on the main actor.
    private func apply(_ outcome: ScanOutcome) {
        guard isRunning else { return }
        let now = outcome.scannedAt
        let result = outcome.result
        let snapshots = outcome.snapshot

        // Only non-whitelisted identities participate in the flag/unflag diff.
        let nonWhitelisted = result.misbehaving
            .filter { !whitelisted.contains(Whitelist.key(for: $0.command)) }
            .map { $0.identity }
        let currentKeys = Set(nonWhitelisted)

        let (flagged, unflagged) = Transitions.diff(previous: previousIdentities, current: currentKeys)
        for identity in flagged.sorted() {
            if let proc = result.misbehaving.first(where: { $0.identity == identity }) {
                eventLog.record(.flag, identity: identity, detail: proc.command, at: now)
            }
        }
        for identity in unflagged.sorted() {
            let command = Transitions.unflagCommand(for: identity,
                                                    snapshot: snapshots,
                                                    retained: retention.entries,
                                                    lastKnown: lastKnownCommands)
            eventLog.record(.unflag, identity: identity, detail: command, at: now)
        }

        // Remember what each flagged process was called, for a later unflag.
        for process in result.misbehaving {
            lastKnownCommands[process.identity] = process.command
        }

        previousIdentities = currentKeys
        retention.apply(result, now: now)
        // Bound the cache to rows that can still unflag or are retained.
        let relevant = Set(retention.entries.map(\.identity))
            .union(result.misbehaving.map(\.identity))
        lastKnownCommands = lastKnownCommands.filter { relevant.contains($0.key) }
        isMeasuring = result.isMeasuring
        isMenubarActive = MenubarState.isActive(misbehaving: result.misbehaving,
                                                whitelisted: whitelisted,
                                                acknowledged: retention.acknowledged)
        collectionFailed = false
        lastScanAt = now
        menubarIcon?.isActive = isMenubarActive
        menubarIcon?.isFailure = false

        let retained = Set(retention.entries.map(\.identity))
        terminals = terminals.filter { retained.contains($0.key) }
        for process in snapshots where retained.contains(process.identityKey) {
            terminals[process.identityKey] = process.terminal
        }
        offenders = retention.entries
        history = eventLog.entries
    }

    private func scanFailed() {
        guard isRunning else { return }
        // Keep the last published state; icon shows a distinct failure state
        // instead of looking healthy and instead of silently going quiet.
        collectionFailed = true
        isMenubarActive = false
        menubarIcon?.isActive = false
        menubarIcon?.isFailure = true
    }

    /// Waking from sleep starts a fresh measuring window: pre-sleep samples
    /// must never flag anything (U3). The scheduler also discards any scan
    /// that was in flight across the wake.
    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.resetAfterWake()
            }
        }
    }

    private func resetAfterWake() async {
        guard isRunning else { return }
        // Also ignore callbacks already handed off to the main actor at wake.
        scanGeneration += 1
        let generation = scanGeneration
        isResettingScan = true
        isMeasuring = true
        lastScanAt = nil
        retention.apply([])
        offenders = retention.entries
        refreshIconFromEntries()
        await scheduler.reset()
        guard scanGeneration == generation else { return }
        isResettingScan = false
        requestScan()
    }

    // MARK: - User actions

    func acknowledge(_ identity: String) {
        retention.acknowledge(identity)
        eventLog.record(.acknowledged, identity: identity)
        refreshIconFromEntries()
        offenders = retention.entries
        history = eventLog.entries
    }

    func clearAll() {
        retention.clear()
        eventLog.record(.cleared)
        offenders = retention.entries
        history = eventLog.entries
    }

    // MARK: - Launch at login

    private func syncLaunchAtLogin() {
        launchAtLogin.refresh(loginStatus(SMAppService.mainApp))
    }

    func refreshVisibleWindow() {
        // Also pick up changes when coming back from System Settings.
        if window?.isVisible == true { syncLaunchAtLogin() }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        // Read back even if the operation throws: approval or another OS
        // state can be more informative than a generic failure.
        if enabled {
            _ = try? service.register()
        } else {
            _ = try? service.unregister()
        }
        launchAtLogin.finishRequest(enabling: enabled, actualStatus: loginStatus(service))
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func loginStatus(_ service: SMAppService) -> LaunchAtLoginState.Status {
        switch service.status {
        case .notRegistered: return .notRegistered
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .unknown
        }
    }

    // MARK: - Kill flow

    func requestKill(_ entry: StickyRetention.Entry) {
        pendingKill = entry
    }

    func cancelKill() {
        pendingKill = nil
    }

    func confirmKill() {
        guard let entry = pendingKill else { return }
        pendingKill = nil
        eventLog.record(.killRequested, identity: entry.identity, detail: entry.command)
        history = eventLog.entries
        let collector = self.collector
        Task.detached { [weak self] in
            // Identity check runs right before SIGTERM, off the main actor.
            guard ProcessIdentity.verify(pid: entry.pid, startedAt: entry.startedAt,
                                         collect: { try collector.collect() }) else {
                await self?.recordKillFailure(identity: entry.identity, detail: ProcessIdentity.changedMessage)
                return
            }
            guard ProcessKiller.terminate(pid: entry.pid) else {
                await self?.recordKillFailure(identity: entry.identity,
                                              detail: "SIGTERM not delivered (process gone or not permitted)")
                return
            }
            await self?.killTerminated(entry)
        }
    }

    @MainActor private func recordKillFailure(identity: String, detail: String) {
        eventLog.record(.killFailed, identity: identity, detail: detail)
        history = eventLog.entries
    }

    @MainActor private func killTerminated(_ entry: StickyRetention.Entry) {
        eventLog.record(.killConfirmed, identity: entry.identity, detail: "SIGTERM delivered")
        history = eventLog.entries
        scheduleKillGrace(pid: entry.pid, startedAt: entry.startedAt, identity: entry.identity)
    }

    @MainActor private func killCompleted(identity: String, detail: String) {
        eventLog.record(.killDone, identity: identity, detail: detail)
        completeKill(identity: identity)
        history = eventLog.entries
    }

    /// 5s grace: SIGKILL only while the process is still alive. One-shot timer;
    /// it dies with the app if the app terminates first, so it needs no tracking.
    /// The probe, the identity re-check and the signal run off the main actor;
    /// the re-check still runs right before SIGKILL.
    private func scheduleKillGrace(pid: Int, startedAt: String, identity: String) {
        let graceTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let collector = self.collector
                Task.detached { [weak self] in
                    guard ProcessKiller.isAlive(pid: pid) else {
                        await self?.killCompleted(identity: identity, detail: "SIGTERM")
                        return
                    }
                    // PID may have been reused during the grace period: re-verify
                    // right before SIGKILL.
                    guard ProcessIdentity.verify(pid: pid, startedAt: startedAt,
                                                 collect: { try collector.collect() }) else {
                        await self?.recordKillFailure(identity: identity, detail: ProcessIdentity.changedMessage)
                        return
                    }
                    let forced = ProcessKiller.forceKill(pid: pid)
                    if forced {
                        await self?.killCompleted(identity: identity, detail: "SIGKILL after grace")
                    } else {
                        await self?.recordKillFailure(identity: identity, detail: "SIGKILL not delivered")
                    }
                }
            }
        }
        RunLoop.main.add(graceTimer, forMode: .common)
    }

    /// A completed kill removes the row without another click (U6).
    private func completeKill(identity: String) {
        retention.remove(identity)
        terminals.removeValue(forKey: identity)
        refreshIconFromEntries()
        offenders = retention.entries
    }

    /// Icon state derived from the retained list: any active, non-whitelisted
    /// entry lights the icon. Acknowledged identities are already absent from
    /// the list, so they never light it.
    private func refreshIconFromEntries() {
        isMenubarActive = retention.entries.contains {
            $0.isActive && !whitelisted.contains(Whitelist.key(for: $0.command))
        }
        menubarIcon?.isActive = isMenubarActive
    }

    func setStickyEnabled(_ enabled: Bool) {
        stickyEnabled = enabled
        retention.setEnabled(enabled)
        offenders = retention.entries
        saveSettings()
    }

    func toggleWhitelist(_ key: String) {
        if whitelist.contains(key) {
            removeWhitelistEntry(key)
        } else {
            addWhitelistEntry(key)
        }
    }

    func addWhitelistEntry(_ key: String) {
        whitelist.add(key)
        // Evict whitelisted identities from the diff baseline so a flag from
        // before the whitelist doesn't trigger a spurious unflag later.
        let whitelistedActive = Set(retention.entries
            .filter { $0.isActive && whitelist.contains(Whitelist.key(for: $0.command)) }
            .map { $0.identity })
        previousIdentities.subtract(whitelistedActive)
        eventLog.record(.whitelistAdded, detail: key)
        afterWhitelistChange()
    }

    /// Remove one entry from the whitelist list. The process is re-evaluated
    /// on the next scan; nothing is muted for it anymore.
    func removeWhitelistEntry(_ key: String) {
        whitelist.remove(key)
        eventLog.record(.whitelistRemoved, detail: key)
        afterWhitelistChange()
    }

    private func afterWhitelistChange() {
        refreshIconFromEntries()
        saveSettings()
        offenders = retention.entries
        history = eventLog.entries
    }
}
