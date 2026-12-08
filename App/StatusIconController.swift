import AppKit

/// NSStatusItem-based menubar icon. Passive (idle) → Active (any non-whitelisted
/// process misbehaving) → Failed (collection erroring). Precedence: failure >
/// active > passive. Clicking the icon toggles the window — the AppModel wires
/// the click via `buttonTarget`/`#selector`.
final class StatusIconController {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let button: NSStatusBarButton
    private let passiveSymbol: String
    private let activeSymbol: String
    private let failureSymbol = "exclamationmark.triangle.fill"
    private let action: Selector

    var isActive = false {
        didSet { update() }
    }

    /// True when the collector is erroring. Overrides isActive and isDimmed in
    /// the tint/symbol. Set by AppModel on each tick.
    var isFailure = false {
        didSet { update() }
    }

    init(passiveSymbol: String, activeSymbol: String, action: Selector) {
        self.passiveSymbol = passiveSymbol
        self.activeSymbol = activeSymbol
        self.action = action
        button = statusItem.button!
        button.target = nil
        button.action = action
        // Right-click must reach the action too; the click handler dispatches
        // left vs right (window toggle vs quit menu).
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        update()
    }

    /// Wire the button's target. Called by AppModel once the model is ready.
    func buttonTarget(target: AnyObject) {
        button.target = target
    }

    private func update() {
        let symbol: String
        let tint: NSColor
        let tooltip: String
        if isFailure {
            symbol = failureSymbol
            tint = NSColor.systemYellow
            tooltip = "procwatch — collection failing · click to view"
        } else if isActive {
            symbol = activeSymbol
            tint = NSColor.systemOrange
            tooltip = "procwatch — offenders detected · click to view"
        } else {
            symbol = passiveSymbol
            tint = NSColor.tertiaryLabelColor
            tooltip = "procwatch — click to view"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "procwatch")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = tint
        button.appearsDisabled = false
        button.toolTip = tooltip
    }

    /// Pop up a context menu below the status button (right-click path).
    func showMenu(_ menu: NSMenu) {
        guard let button = statusItem.button else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 0, y: button.bounds.height + 4),
                   in: button)
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
