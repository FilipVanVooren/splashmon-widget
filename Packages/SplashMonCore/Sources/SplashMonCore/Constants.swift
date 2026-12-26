import Foundation

/// Shared identifiers used by the app targets, the widget extensions and the
/// core package. Bundle-id-flavoured placeholders: change them together in
/// `project.yml` (targets) and here (runtime lookups), then regenerate.
public enum SplashMonConstants {
    /// App Group container shared by app + widget extensions.
    public static let appGroupID = "group.dev.splashmon"

    /// Deep-link scheme registered by the apps (`splashmon://fleet`, …).
    public static let urlScheme = "splashmon"

    /// The single configurable widget kind.
    public static let widgetKind = "SplashMonServerWidget"

    /// Default server seeded into a fresh configuration (matches upstream CLI).
    public static let defaultServerURL = "http://127.0.0.1:8000"

    /// Deep-link hosts understood by the apps.
    public enum DeepLink {
        public static let fleet = "fleet"
        public static let server = "server"
        public static let settings = "settings"
    }
}