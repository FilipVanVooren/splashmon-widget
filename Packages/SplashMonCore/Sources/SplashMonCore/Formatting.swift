import Foundation

/// Display formatting helpers: human numbers, bytes, rates and durations.
/// Port of `splashmon.fmt` — rounding rules match 1:1 so the UI reads the
/// same as the terminal monitor.
public enum Formatting {
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    /// 1234 -> 1.2K; 12_345_678 -> 12.3M. nil -> "-".
    public static func humanInt(_ value: Double?) -> String {
        guard var current = value else { return "-" }
        for unit in ["", "K", "M", "B"] {
            if abs(current) < 1000 || unit == "B" {
                if unit.isEmpty {
                    return String(format: "%.0f", current)
                }
                if current >= 100 {
                    return String(format: "%.0f%@", current, unit)
                }
                return String(format: "%.1f%@", current, unit)
            }
            current /= 1000
        }
        return String(format: "%.0fB", current)
    }

    /// Convenience overload so optional counters flow straight into the UI.
    public static func humanInt(_ value: Int?) -> String {
        humanInt(value.map(Double.init))
    }

    /// Convenience overload so optional byte counters flow straight into the UI.
    public static func humanBytes(_ value: Int?, suffix: String = "B") -> String {
        humanBytes(value.map(Double.init), suffix: suffix)
    }

    /// Binary (1024-based) byte humanisation, htop style: 31.2GB, 512MB.
    public static func humanBytes(_ value: Double?, suffix: String = "B") -> String {
        guard var current = value else { return "-" }
        let negative = current < 0
        current = abs(current)
        let units = ["", "K", "M", "G", "T", "P"]
        for (index, unit) in units.enumerated() {
            if current < 1024 || index == units.count - 1 {
                let text: String
                if unit.isEmpty {
                    text = String(format: "%.0f%@", current, suffix)
                } else if current >= 100 {
                    text = String(format: "%.0f%@%@", current, unit, suffix)
                } else {
                    text = String(format: "%.1f%@%@", current, unit, suffix)
                }
                return (negative ? "-" : "") + text
            }
            current /= 1024
        }
        return String(format: "%.1fP%@", current, suffix)
    }

    /// Tokens-per-second style rate: 412 t/s, 7.4K t/s. nil -> "-".
    public static func humanRate(_ value: Double?, per: String = "t/s") -> String {
        guard let current = value else { return "-" }
        if current >= 1000 {
            return String(format: "%.1fK %@", current / 1000, per)
        }
        if current >= 100 {
            return String(format: "%.0f %@", current, per)
        }
        return String(format: "%.1f %@", current, per)
    }

    /// 0.623 -> "62%"; nil -> "-".
    public static func percent(_ fraction: Double?, digits: Int = 0) -> String {
        guard let fraction else { return "-" }
        return String(format: "%.\(digits)f%%", fraction * 100)
    }

    /// Latency in ms with adaptive precision: 2.4ms, 118ms, 1.23s.
    public static func millis(_ value: Double?) -> String {
        guard let value else { return "-" }
        if value >= 1000 {
            return String(format: "%.2fs", value / 1000)
        }
        if value >= 100 {
            return String(format: "%.0fms", value)
        }
        return String(format: "%.1fms", value)
    }

    /// Epoch-seconds length as a compact duration: 3h04m, 12m30s, 45s.
    public static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds >= 0 else { return "-" }
        let total = Int(seconds)  // truncates toward zero, like Python int()
        if total < 60 {
            return "\(total)s"
        }
        let (minutes, secs) = total.dividing(by: 60)
        if minutes < 60 {
            return String(format: "%dm%02ds", minutes, secs)
        }
        let (hours, mins) = minutes.dividing(by: 60)
        if hours < 48 {
            return String(format: "%dh%02dm", hours, mins)
        }
        let (days, restHours) = hours.dividing(by: 24)
        return String(format: "%dd%02dh", days, restHours)
    }

    /// Human freshness string for a past timestamp: "just now", "42s ago",
    /// "7m ago", "2h 05m ago".
    public static func relativeAge(of date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 3 { return "just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        if seconds < 3600 { return "\(seconds / 60)m ago" }
        return "\(seconds / 3600)h \(String(format: "%02d", (seconds % 3600) / 60))m ago"
    }

    /// Local HH:MM:SS for a timestamp (default now).
    public static func clock(timestamp: Double? = nil) -> String {
        let date = Date(timeIntervalSince1970: timestamp ?? Date().timeIntervalSince1970)
        return clockFormatter.string(from: date)
    }
}

private extension Int {
    /// divmod equivalent.
    func dividing(by other: Int) -> (Int, Int) {
        (self / other, self % other)
    }
}