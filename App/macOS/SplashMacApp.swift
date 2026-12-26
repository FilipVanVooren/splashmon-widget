import SwiftUI

/// MacBook / Mac Studio entry point: the same native app plus a menu-bar
/// extra so the fleet lives next to the clock.
@main
struct SplashMonMacApp: App {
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

        MenuBarExtra {
            MenuBarContent()
                .environment(model)
        } label: {
            Image(systemName: "gauge.with.dots.needle.bottom.50percent")
        }
        .menuBarExtraStyle(.window)
    }
}