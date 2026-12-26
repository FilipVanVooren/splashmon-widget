import AppKit
import SplashMonCore

/// macOS application delegate: fixes up the auto-generated Help menu.
///
/// AppKit gives every app a “SplashMon Help” item wired to `showHelp:`, which
/// ends in “help isn't available” because we ship no help book. We replace
/// that menu's contents with a single item that opens the in-app markdown
/// guide (a SwiftUI `Window` scene) instead.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// Kept alive for the process lifetime; owns the menu-item target.
    static let menuProxy = HelpMenuProxy()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftUI builds the main menu around scene setup — often *after*
        // launch notifications fire, and no further activation events arrive
        // while the app stays focused. Retry on a short timer until the Help
        // menu exists (or we give up after ~60 s).
        DispatchQueue.main.async { Self.installHelpMenuItem() }
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            Self.installHelpMenuItem()
            if Self.installed || Self.attempts > 60 {
                timer.invalidate()
            } else {
                Self.attempts += 1
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        DispatchQueue.main.async { Self.installHelpMenuItem() }
    }

    private static var installed = false
    private static var attempts = 0

    private static func installHelpMenuItem() {
        guard !installed else { return }
        guard let mainMenu = NSApp.mainMenu else { return }
        let helpMenu = NSApp.helpMenu
            ?? mainMenu.items.compactMap(\.submenu).first { $0.title == "Help" }
        guard let helpMenu else { return }
        installed = true

        // Drop the synthesized contents (the dead “SplashMon Help” item plus
        // the help-search field) and install ours.
        for item in helpMenu.items {
            helpMenu.removeItem(item)
        }
        let item = NSMenuItem(
            title: "SplashMon Help…",
            action: #selector(HelpMenuProxy.open(_:)),
            keyEquivalent: "")
        item.target = menuProxy
        helpMenu.addItem(item)
    }
}

/// Menu-item target that bridges AppKit back into SwiftUI scene space.
final class HelpMenuProxy: NSObject {
    @objc func open(_ sender: Any?) {
        NotificationCenter.default.post(name: .splashMonOpenHelp, object: nil)
    }
}