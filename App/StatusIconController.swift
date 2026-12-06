import AppKit

/// NSStatusItem-based menubar icon. Passive (idle) → Active (any non-whitelisted
/// process misbehaving). Clicking the icon toggles the window — the AppModel wires
/// the click via `buttonTarget`/`#selector`.
final class StatusIconController {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let button: NSStatusBarButton
    private let passiveSymbol: String
    private let activeSymbol: String
    private let action: Selector

    var isActive = false {
        didSet { update() }
    }

    init(passiveSymbol: String, activeSymbol: String, action: Selector) {
        self.passiveSymbol = passiveSymbol
        self.activeSymbol = activeSymbol
        self.action = action
        button = statusItem.button!
        button.target = nil
        button.action = action
        update()
    }

    /// Wire the button's target. Called by AppModel once the model is ready.
    func buttonTarget(_ target: AnyObject) {
        button.target = target
    }

    private func update() {
        let symbol = isActive ? activeSymbol : passiveSymbol
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "procwatch")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = isActive ? .systemOrange : .labelColor
        button.appearsDisabled = false
        button.toolTip = isActive ? "procwatch — offender(s) detected" : "procwatch — idle"
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
