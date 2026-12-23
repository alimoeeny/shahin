import AppKit

/// Passive menubar app: on detection, the menubar icon activates. Clicking the
/// icon opens the single window (offenders list).

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        let model = AppModel()
        self.model = model
        model.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.refreshVisibleWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stop()
    }

    private func installMainMenu() {
        let menu = NSMenu()

        let appMenu = NSMenu(title: "procwatch")
        appMenu.addItem(withTitle: "Quit procwatch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "procwatch", action: nil, keyEquivalent: "").submenu = appMenu

        // No explicit targets: let AppKit route Copy to the selected text
        // and Close to the appropriate window, including when focus changes.
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = editMenu

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = windowMenu

        NSApp.mainMenu = menu
    }
}

// The executable starts on the main thread. Keep AppKit setup and the
// synchronous event loop on that thread.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let appDelegate = AppDelegate()
    app.delegate = appDelegate
    app.setActivationPolicy(.accessory)   // no dock icon — menubar app
    // NSApplication does not retain its delegate.
    withExtendedLifetime(appDelegate) {
        app.run()
    }
}
