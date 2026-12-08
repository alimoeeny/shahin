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
            tint = NSColor(srgbRed: 1.0, green: 0.8, blue: 0.0, alpha: 1)
            tooltip = "procwatch — collection failing · click to view"
        } else if isActive {
            symbol = activeSymbol
            tint = NSColor(srgbRed: 1.0, green: 0.584, blue: 0.0, alpha: 1) // #ff9500
            tooltip = "procwatch — offenders detected · click to view"
        } else {
            symbol = passiveSymbol
            // Baked tints can't adapt on their own; re-check the appearance
            // each tick (AppModel assigns isActive/isFailure every second,
            // which re-runs update), so a light/dark switch lands within 1s.
            let appearance = button.effectiveAppearance.name
            let isDark = appearance == .darkAqua || appearance == .vibrantDark
            tint = isDark ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.45, alpha: 1)
            tooltip = "procwatch — click to view"
        }
        applyIcon(symbol: symbol, tint: tint)
        button.appearsDisabled = false
        button.toolTip = tooltip
    }

    /// Bake the tint into the pixels: NSStatusBarButton ignores
    /// `contentTintColor` for template images and renders them system-black,
    /// so the color has to live in the image itself (isTemplate = false).
    private func applyIcon(symbol: String, tint: NSColor) {
        guard let base = NSImage(systemSymbolName: symbol,
                                 accessibilityDescription: "procwatch") else { return }
        let size = base.size
        let image = NSImage(size: size)
        image.lockFocus()
        base.draw(at: .zero, from: NSRect(origin: .zero, size: size),
                  operation: .sourceOver, fraction: 1)
        tint.set()
        NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
        image.unlockFocus()
        image.isTemplate = false
        button.image = image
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
