import SplashMonCore
import SwiftUI
import WidgetKit

// MARK: - Root

/// Family dispatcher: every widget family gets a purpose-built layout; all of
/// them deep-link into the app on tap.
struct WidgetRootView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallWidgetLayout(entry: entry)
            case .systemMedium:
                MediumWidgetLayout(entry: entry)
            case .systemLarge:
                LargeWidgetLayout(entry: entry)
            default:
                accessoryContent
            }
        }
        .splashWidgetChrome(isSystem: family.isSystemFamily)
    }

    /// Accessory families exist on iOS/iPadOS (Lock Screen, StandBy); on other
    /// platforms the gallery only offers system families anyway.
    @ViewBuilder
    private var accessoryContent: some View {
        #if os(iOS)
        switch family {
        case .accessoryCircular:
            CircularWidgetLayout(entry: entry)
        case .accessoryInline:
            InlineWidgetLayout(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetLayout(entry: entry)
        default:
            SmallWidgetLayout(entry: entry)
        }
        #else
        SmallWidgetLayout(entry: entry)
        #endif
    }
}

extension WidgetFamily {
    var isSystemFamily: Bool {
        switch self {
        case .systemSmall, .systemMedium, .systemLarge:
            return true
        default:
            return false
        }
    }
}

private extension View {
    /// System families get the adapting card background; accessory families
    /// are drawn by the system (Lock Screen / StandBy / Notification Center).
    @ViewBuilder
    func splashWidgetChrome(isSystem: Bool) -> some View {
        if isSystem {
            self.containerBackground(for: .widget) { cardBackground }
        } else {
            self
        }
    }
}

// MARK: - Shared little pieces

struct WidgetHeader: View {
    var title: String
    var online: Bool
    var ready: Bool
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(color: StatusStyle.online(online), size: compact ? 6 : 8)
            Text(title)
                .font((compact ? Font.caption2 : Font.caption).weight(.semibold))
                .lineLimit(1)
            if online {
                StatusDot(
                    color: StatusStyle.readyDot(ready), size: compact ? 5 : 6, hollow: !ready)
            }
            Spacer(minLength: 2)
        }
    }
}

struct MissingWidgetContent: View {
    var reason: String
    var compact: Bool = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("SplashMon")
                .font(.caption.weight(.semibold))
            Text(reason)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(compact ? 4 : 10)
    }
}

/// Big decode number + unit caption.
struct TPSBlock: View {
    var rate: Double?
    var size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Formatting.humanRate(rate))
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("t/s")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct QueueChips: View {
    var queued: Int
    var prefilling: Int
    var decoding: Int

    var body: some View {
        HStack(spacing: 8) {
            chip("Q", queued, PhaseStyle.color(for: "queued"))
            chip("P", prefilling, PhaseStyle.color(for: "prefill"))
            chip("D", decoding, PhaseStyle.color(for: "decode"))
        }
        .font(.caption2.monospacedDigit())
    }

    private func chip(_ letter: String, _ count: Int, _ tint: Color) -> some View {
        HStack(spacing: 2) {
            Text(letter).foregroundStyle(tint).fontWeight(.bold)
            Text("\(count)")
        }
    }
}

struct KVBar: View {
    var usedFraction: Double?
    var cachedFraction: Double?

    var body: some View {
        StackedBar(
            segments: [
                .init(fraction: usedFraction ?? 0, color: .green),
                .init(fraction: cachedFraction ?? 0, color: .yellow),
            ],
            height: 5)
    }
}

struct SessionMiniRow: View {
    var session: SessionCacheEntry

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(PhaseStyle.color(for: session.phase))
                .frame(width: 6, height: 6)
            Text(String(session.id.prefix(8)))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(detail)
                .font(.caption2.monospacedDigit())
            Text(Formatting.duration(session.ageMs / 1000))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var detail: String {
        if session.promptTokens > 0, session.promptProcessed < session.promptTokens {
            return "\(session.promptProcessed)/\(session.promptTokens) prompt"
        }
        if let maxNew = session.maxNewTokens {
            return "\(session.generatedTokens)/\(maxNew)"
        }
        return "\(session.generatedTokens) tok"
    }
}

/// Compact rate for tight spaces (accessory families): 412 / 1.2K.
private func compactRate(_ rate: Double?) -> String {
    guard let rate else { return "—" }
    if rate >= 1000 { return String(format: "%.1fK", rate / 1000) }
    if rate >= 100 { return String(format: "%.0f", rate) }
    return String(format: "%.0f", rate)
}

// MARK: - System small

struct SmallWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            content
        }
        .padding(12)
    }

    @ViewBuilder
    private var content: some View {
        switch entry.mode {
        case .missing(let reason):
            MissingWidgetContent(reason: reason, compact: true)
        case .fleet:
            fleetContent
        case .server:
            if let server = entry.server {
                serverContent(server)
            } else {
                MissingWidgetContent(reason: "No data yet", compact: true)
            }
        }
    }

    private func serverContent(_ server: ServerCache) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(
                title: server.model ?? server.label, online: server.online, ready: server.ready,
                compact: true)
            Spacer(minLength: 0)
            TPSBlock(rate: server.decodeTPSLive, size: 30)
            Sparkline(values: server.decodeSpark, height: 22, lineWidth: 1.5)
            KVBar(usedFraction: server.kvUsedFraction, cachedFraction: server.kvCachedFraction)
            HStack {
                QueueChips(queued: server.queued, prefilling: server.prefilling, decoding: server.decoding)
                Spacer()
                Text(Formatting.percent(server.kvUsedFraction))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var fleetContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(
                title: "Fleet · \(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount) up",
                online: entry.aggregate.onlineCount > 0,
                ready: entry.aggregate.onlineCount == entry.aggregate.totalCount, compact: true)
            Spacer(minLength: 0)
            Text("Σ decode")
                .font(.caption2)
                .foregroundStyle(.secondary)
            TPSBlock(rate: entry.aggregate.totalDecodeTPS, size: 28)
            if let top = entry.fleetServers.max(by: { $0.decodeTPSLive ?? 0 < $1.decodeTPSLive ?? 0 }) {
                HStack(spacing: 4) {
                    StatusDot(color: StatusStyle.online(top.online), size: 5)
                    Text(top.label).font(.caption2).lineLimit(1)
                    Spacer()
                    Text(compactRate(top.decodeTPSLive)).font(.caption2.monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - System medium

struct MediumWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            content
                .overlay(alignment: .topTrailing) {
                    if !isMissing {
                        refreshButton
                    }
                }
        }
        .padding(12)
    }

    private var isMissing: Bool {
        if case .missing = entry.mode { return true }
        return false
    }

    private var refreshButton: some View {
        Button(intent: RefreshWidgetIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(5)
                .background(Color.secondary.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Refresh widget")
    }

    @ViewBuilder
    private var content: some View {
        switch entry.mode {
        case .missing(let reason):
            MissingWidgetContent(reason: reason)
        case .fleet:
            fleetContent
        case .server:
            if let server = entry.server {
                serverContent(server)
            } else {
                MissingWidgetContent(reason: "No data yet")
            }
        }
    }

    private func serverContent(_ server: ServerCache) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(
                        title: server.model ?? server.label, online: server.online,
                        ready: server.ready)
                    if !server.online {
                        Text(server.error ?? "offline")
                            .font(.caption2)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    TPSBlock(rate: server.decodeTPSLive, size: 32)
                    Sparkline(values: server.decodeSpark, height: 26, lineWidth: 1.5)
                        .frame(maxWidth: 170)
                }
                VStack(alignment: .leading, spacing: 5) {
                    MiniStat(label: "prefill", value: Formatting.humanRate(server.prefillTPSLive))
                    MiniStat(
                        label: "TTFT",
                        value: "\(Formatting.millis(server.ttftP50Ms)) / \(Formatting.millis(server.ttftP95Ms))")
                    MiniStat(
                        label: "Metal",
                        value: "\(Formatting.humanBytes(server.metalCurrent.map(Double.init))) peak \(Formatting.humanBytes(server.metalPeak.map(Double.init)))")
                    QueueChips(
                        queued: server.queued, prefilling: server.prefilling,
                        decoding: server.decoding)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            KVBar(usedFraction: server.kvUsedFraction, cachedFraction: server.kvCachedFraction)
            HStack(spacing: 10) {
                Text("KV \(Formatting.percent(server.kvUsedFraction)) used · \(Formatting.percent(server.kvCachedFraction)) cached")
                Spacer()
                if let uptime = server.uptimeSeconds {
                    Text("up \(Formatting.duration(uptime))")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var fleetContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(
                title: "Fleet · \(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount) up",
                online: entry.aggregate.onlineCount > 0,
                ready: entry.aggregate.onlineCount == entry.aggregate.totalCount)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Σ decode").font(.caption2).foregroundStyle(.secondary)
                    TPSBlock(rate: entry.aggregate.totalDecodeTPS, size: 32)
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(entry.fleetServers.prefix(4)) { server in
                        HStack(spacing: 5) {
                            StatusDot(color: StatusStyle.online(server.online), size: 6)
                            Text(server.label).font(.caption2).lineLimit(1)
                            Spacer()
                            Text(compactRate(server.decodeTPSLive))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct MiniStat: View {
    var label: String
    var value: String

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

// MARK: - System large

struct LargeWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            content
                .overlay(alignment: .topTrailing) {
                    if !isMissing {
                        Button(intent: RefreshWidgetIntent()) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(5)
                                .background(Color.secondary.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Refresh widget")
                    }
                }
        }
        .padding(14)
    }

    private var isMissing: Bool {
        if case .missing = entry.mode { return true }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch entry.mode {
        case .missing(let reason):
            MissingWidgetContent(reason: reason)
        case .fleet:
            fleetContent
        case .server:
            if let server = entry.server {
                serverContent(server)
            } else {
                MissingWidgetContent(reason: "No data yet")
            }
        }
    }

    private func serverContent(_ server: ServerCache) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(
                title: server.model ?? server.label, online: server.online, ready: server.ready)
            if !server.online {
                Label(server.error ?? "offline", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("decode · live").font(.caption2).foregroundStyle(.secondary)
                    TPSBlock(rate: server.decodeTPSLive, size: 34)
                    Text("avg \(Formatting.humanRate(server.decodeTPSAvg))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    MiniStat(label: "prefill", value: Formatting.humanRate(server.prefillTPSLive))
                    MiniStat(
                        label: "TTFT p50/p95",
                        value: "\(Formatting.millis(server.ttftP50Ms)) / \(Formatting.millis(server.ttftP95Ms))")
                    MiniStat(label: "ITL p50", value: Formatting.millis(server.itlP50Ms))
                    if let acceptance = server.draftAcceptance {
                        MiniStat(label: "draft", value: Formatting.percent(acceptance))
                    }
                }
            }
            Sparkline(values: server.decodeSpark, height: 40, lineWidth: 2)
            KVBar(usedFraction: server.kvUsedFraction, cachedFraction: server.kvCachedFraction)
            HStack(spacing: 10) {
                Text("KV \(Formatting.percent(server.kvUsedFraction)) · cache \(Formatting.percent(server.kvCachedFraction))")
                Spacer()
                QueueChips(
                    queued: server.queued, prefilling: server.prefilling, decoding: server.decoding)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Divider()
            if server.sessions.isEmpty {
                Text("No active requests")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Sessions · oldest first")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(server.sessions.prefix(3).enumerated()), id: \.offset) { _, session in
                    SessionMiniRow(session: session)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if let charged = server.govCharged, let limit = server.govLimit {
                    MiniStat(
                        label: "gov",
                        value: "\(Formatting.humanBytes(Double(charged)))/\(Formatting.humanBytes(Double(limit)))")
                }
                if let used = server.diskUsed, let limit = server.diskLimit {
                    MiniStat(
                        label: "disk",
                        value: "\(Formatting.humanBytes(Double(used)))/\(Formatting.humanBytes(Double(limit)))")
                }
                Spacer()
                Text(
                    Formatting.clock(timestamp: entry.capturedAt ?? entry.date.timeIntervalSince1970)
                )
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
            }
            .font(.caption2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var fleetContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(
                title: "Fleet · \(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount) up",
                online: entry.aggregate.onlineCount > 0,
                ready: entry.aggregate.onlineCount == entry.aggregate.totalCount)
            Text("Σ decode · live").font(.caption2).foregroundStyle(.secondary)
            TPSBlock(rate: entry.aggregate.totalDecodeTPS, size: 36)
            Divider()
            ForEach(entry.fleetServers) { server in
                HStack(spacing: 6) {
                    StatusDot(color: StatusStyle.online(server.online), size: 7)
                    Text(server.label)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text(server.model ?? "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Formatting.humanRate(server.decodeTPSLive))
                        .font(.caption.monospacedDigit())
                }
                KVBar(usedFraction: server.kvUsedFraction, cachedFraction: server.kvCachedFraction)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Accessory families (Lock Screen, StandBy, Notification Center)

struct CircularWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            switch entry.mode {
            case .missing:
                Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                    .font(.body)
            case .fleet:
                VStack(spacing: 1) {
                    StatusDot(
                        color: entry.aggregate.onlineCount > 0 ? .green : .red, size: 5)
                    Text(compactRate(entry.aggregate.totalDecodeTPS))
                        .font(.system(.callout, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.5)
                    Text("\(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount)")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
            case .server:
                if let server = entry.server {
                    VStack(spacing: 1) {
                        StatusDot(
                            color: server.online ? server.engineReadyColor : .red, size: 5)
                        Text(compactRate(server.decodeTPSLive))
                            .font(.system(.callout, design: .rounded).weight(.bold))
                            .minimumScaleFactor(0.5)
                        Text("t/s").font(.system(size: 8)).foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                }
            }
        }
    }
}

struct InlineWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            switch entry.mode {
            case .missing:
                Text("SplashMon — open app to configure")
            case .fleet:
                Text(
                    "● Fleet \(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount) · Σ \(Formatting.humanRate(entry.aggregate.totalDecodeTPS))")
            case .server:
                if let server = entry.server {
                    Text(
                        "\(server.online ? "●" : "○") \(server.label) \(compactRate(server.decodeTPSLive)) t/s")
                } else {
                    Text("SplashMon")
                }
            }
        }
    }
}

struct RectangularWidgetLayout: View {
    var entry: SnapshotEntry

    var body: some View {
        Link(destination: entry.deepLink) {
            switch entry.mode {
            case .missing(let reason):
                VStack(alignment: .leading, spacing: 2) {
                    Text("SplashMon").font(.caption2.weight(.semibold))
                    Text(reason).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            case .fleet:
                rectangularFleet
            case .server:
                if let server = entry.server {
                    rectangularServer(server)
                }
            }
        }
    }

    private func rectangularServer(_ server: ServerCache) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            WidgetHeader(
                title: server.label, online: server.online, ready: server.ready, compact: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(compactRate(server.decodeTPSLive))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .monospacedDigit()
                Text("t/s decode").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Sparkline(values: server.decodeSpark, height: 16, lineWidth: 1)
                    .frame(width: 60)
            }
            KVBar(usedFraction: server.kvUsedFraction, cachedFraction: server.kvCachedFraction)
            HStack {
                QueueChips(
                    queued: server.queued, prefilling: server.prefilling, decoding: server.decoding)
                Spacer()
                Text(Formatting.millis(server.ttftP50Ms))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var rectangularFleet: some View {
        VStack(alignment: .leading, spacing: 3) {
            WidgetHeader(
                title: "Fleet \(entry.aggregate.onlineCount)/\(entry.aggregate.totalCount)",
                online: entry.aggregate.onlineCount > 0,
                ready: entry.aggregate.onlineCount == entry.aggregate.totalCount, compact: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(compactRate(entry.aggregate.totalDecodeTPS))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                Text("t/s Σ decode").font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(entry.fleetServers.prefix(3)) { server in
                HStack(spacing: 5) {
                    StatusDot(color: StatusStyle.online(server.online), size: 5)
                    Text(server.label).font(.caption2).lineLimit(1)
                    Spacer()
                    Text(compactRate(server.decodeTPSLive))
                        .font(.caption2.monospacedDigit())
                }
            }
        }
    }
}

private extension ServerCache {
    var engineReadyColor: Color { StatusStyle.readyDot(ready) }
}