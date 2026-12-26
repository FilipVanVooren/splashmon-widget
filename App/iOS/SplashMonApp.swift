import SwiftUI

/// iPhone / iPad entry point. One shared UI tree; the split view collapses to
/// a stack on compact widths automatically.
@main
struct SplashMonApp: App {
    @State private var model = MonitorModel()
    @AppStorage(ThemePreference.storageKey) private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(ThemePreference.colorScheme(for: appearance))
                .onOpenURL { url in
                    model.handleURL(url)
                }
        }
    }
}