import AppIntents
import SplashMonCore
import WidgetKit

/// Widget configuration.
///
/// Two modes, no dynamic-options resolver needed (Xcode 27's App Intents
/// requires custom types to satisfy the private `_IntentValue` protocol for
/// pickable parameters — see docs/PLAN.md §5/v2 notes):
///
/// - **Auto (default):** leave everything empty; the widget shows the fleet
///   aggregate from the app's shared cache, with per-server rows on the
///   medium/large layouts.
/// - **Single server:** type a `host:port` (plus optional API key). Point
///   different widget instances at different machines from the gallery.
struct SelectServerIntent: AppIntent, WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SplashMon"
    static let description = IntentDescription(
        "Leave empty to follow the fleet in the SplashMon app, or pin one server.")

    @Parameter(
        title: "Server URL",
        description: "host:port — empty means “follow the app's fleet”")
    var customURL: String?

    @Parameter(title: "API key", description: "Optional bearer token for the server above")
    var customAPIKey: String?
}

/// Medium/large widgets get a manual refresh button; it asks WidgetKit to
/// rebuild this kind's timeline right away (budget-throttled by the system).
struct RefreshWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh"
    static let description = IntentDescription("Fetch the latest server state now.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: SplashMonConstants.widgetKind)
        return .result()
    }
}