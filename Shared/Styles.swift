import SwiftUI

#if canImport(AppKit)
    import AppKit

    private let neutralGray = Color(NSColor.systemGray)
    /// Widget/card background that adapts to light & dark on macOS.
    public let cardBackground = Color(NSColor.windowBackgroundColor)
#else
    import UIKit

    private let neutralGray = Color(UIColor.systemGray)
    /// Widget/card background that adapts to light & dark on iOS/iPadOS.
    public let cardBackground = Color(UIColor.secondarySystemGroupedBackground)
#endif

/// Semantic colours shared by the app and the widgets so both render phases
/// and states identically. Fixed hues (not asset-catalog colours) keep the
/// widget extension dependency-free; they read correctly in light/dark.
public enum PhaseStyle {
    public static func color(for phase: String) -> Color {
        switch phase {
        case "decode": return .green
        case "prefill": return .orange
        case "queued": return neutralGray
        case "waiting_resources", "waiting_prefix", "waiting_mask": return .yellow
        default: return .secondary
        }
    }

    public static func label(for phase: String) -> String {
        phase.replacingOccurrences(of: "_", with: " ")
    }
}

public enum StatusStyle {
    public static func online(_ isOnline: Bool) -> Color { isOnline ? .green : .red }

    /// Filled dot when the engine reports ready, dim otherwise (mirrors the
    /// TUI status bar's ● / ○ glyphs).
    public static func readyDot(_ ready: Bool) -> Color { ready ? .green : .yellow }
}

/// User theme preference ("system" / "light" / "dark"), stored under a single
/// key read by both the settings picker and the scene layer.
public enum ThemePreference {
    public static let storageKey = "splashmon.appearance"

    public static func colorScheme(for key: String) -> ColorScheme? {
        switch key {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

public extension Notification.Name {
    /// Posted when the user asks for the in-app guide from a place that is
    /// not a SwiftUI view (the rewired macOS Help-menu item).
    static let splashMonOpenHelp = Notification.Name("splashmon.openHelp")
}

/// Colored status dot with an optional pulse-free hollow variant.
public struct StatusDot: View {
    public var color: Color
    public var size: CGFloat
    public var hollow: Bool

    public init(color: Color, size: CGFloat = 8, hollow: Bool = false) {
        self.color = color
        self.size = size
        self.hollow = hollow
    }

    public var body: some View {
        Circle()
            .fill(hollow ? Color.clear : color)
            .overlay(Circle().stroke(color, lineWidth: hollow ? 1.5 : 0))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}