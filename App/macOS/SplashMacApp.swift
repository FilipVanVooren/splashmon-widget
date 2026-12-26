import SwiftUI

/// MacBook / Mac Studio entry point: the same native app plus a menu-bar
/// extra so the fleet lives next to the clock.
@main
struct SplashMonMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var model = MonitorModel()
    @AppStorage(ThemePreference.storageKey) private var appearance = "system"

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(model)
                .preferredColorScheme(ThemePreference.colorScheme(for: appearance))
                .onOpenURL { url in
                    model.handleURL(url)
                }
        }
        .defaultSize(width: 1020, height: 700)

        #if os(macOS)
        // The in-app guide as its own window so the rewired Help menu (and
        // the toolbar ? button) can open it even from the menu bar.
        Window("SplashMon Help", id: "help") {
            HelpView()
                .environment(model)
                .preferredColorScheme(ThemePreference.colorScheme(for: appearance))
        }
        .defaultSize(width: 800, height: 840)
        #endif

        MenuBarExtra {
            MenuBarContent()
                .environment(model)
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
    }
}

/// Always-alive menu-bar label that also listens for the Help-menu request,
/// so the guide opens even when no main window exists yet.
private struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "gauge.with.dots.needle.bottom.50percent")
            .onReceive(
                NotificationCenter.default.publisher(for: .splashMonOpenHelp)
            ) { _ in
                openWindow(id: "help")
            }
    }
}