import SwiftUI

/// iPhone / iPad entry point. One shared UI tree; the split view collapses to
/// a stack on compact widths automatically.
@main
struct SplashMonApp: App {
    @State private var model = MonitorModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { url in
                    model.handleURL(url)
                }
        }
    }
}