import Foundation

/// Single source of truth for the version strings shown inside the app, so
/// the sidebar footer, About pane and crash triage all agree with the bundle.
enum BuildInfo {
    /// Marketing version (CFBundleShortVersionString), e.g. "1.3.0"-style.
    static var version: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String
        return (value?.isEmpty == false) ? value! : "dev"
    }

    /// Build number (CFBundleVersion).
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Sidebar-footer branding: "splashmon 1.3".
    static var brandLine: String { "splashmon \(version)" }
}