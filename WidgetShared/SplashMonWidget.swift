import SplashMonCore
import SwiftUI
import WidgetKit

/// Widget extension entry point (compiled into both the iOS and macOS
/// extension targets). One configurable kind covers home screen, Lock Screen,
/// StandBy and Notification Center placements.
@main
struct SplashMonWidgetBundle: WidgetBundle {
    var body: some Widget {
        SplashMonServerWidget()
    }
}

struct SplashMonServerWidget: Widget {
    /// Accessory families (Lock Screen / StandBy) are Apple-platform-specific;
    /// macOS desktop widgets use the system families.
    #if os(iOS)
    private var supportedFamilies: [WidgetFamily] {
        [
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryInline, .accessoryRectangular,
        ]
    }
    #else
    private var supportedFamilies: [WidgetFamily] {
        [.systemSmall, .systemMedium, .systemLarge]
    }
    #endif

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: SplashMonConstants.widgetKind,
            intent: SelectServerIntent.self,
            provider: SnapshotTimelineProvider()
        ) { entry in
            WidgetRootView(entry: entry)
        }
        .configurationDisplayName("SplashMon")
        .description("Live throughput, sessions and memory from your Splash servers.")
        .supportedFamilies(supportedFamilies)
    }
}