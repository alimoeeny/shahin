import AppKit
import ProcWatchCore

/// Passive menubar app: on detection, the menubar icon activates. Clicking the
/// icon opens the single window (offenders list).

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let model = AppModel()
            self.model = model
            model.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { @MainActor in self.model?.stop() }
    }
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)   // no dock icon — menubar app
NSApp.run()
