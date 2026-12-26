import SplashMonCore
import SwiftUI

/// Sidebar list of monitored servers — the native cousin of upstream's Fleet
/// tab. Selection drives the detail view.
struct FleetSidebar: View {
    @Environment(MonitorModel.self) private var model
    var selectedURL: String?
    /// Opens the in-app guide; threaded from RootView (window on macOS,
    /// sheet on iOS).
    var onShowHelp: () -> Void
    var onSelect: (String?) -> Void

    var body: some View {
        List(selection: Binding(get: { selectedURL }, set: { onSelect($0) })) {
            if model.snapshots.isEmpty && !model.paused {
                Text("Connecting…")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.snapshots) { snapshot in
                ServerCardRow(snapshot: snapshot,
                              decodeTPS: model.rates[snapshot.url]?.decodeTPS
                                ?? snapshot.engine.decodeTPS,
                              spark: model.history(for: snapshot.url)?.decodeSpark ?? [])
                    .tag(snapshot.url)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 260, ideal: 300)
        .safeAreaInset(edge: .bottom) {
            if let error = model.configurationError {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            } else if !model.snapshots.isEmpty {
                Divider()
                FleetFooter(onShowHelp: onShowHelp)
            }
        }
    }
}

/// Compact per-server row: status dots + **label** on line one, the server
/// **URL** on line two (or the offline error), live TPS + mini sparkline on
/// the right. The model name rides along as a tooltip.
struct ServerCardRow: View {
    var snapshot: ServerSnapshot
    var decodeTPS: Double?
    var spark: [Double]

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    StatusDot(color: StatusStyle.online(snapshot.online), size: 8)
                    Text(snapshot.label)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    if snapshot.online {
                        StatusDot(
                            color: StatusStyle.readyDot(snapshot.engine.ready), size: 6,
                            hollow: !snapshot.engine.ready)
                    }
                }
                Text(snapshot.online ? snapshot.url : (snapshot.error ?? snapshot.url))
                    .font(.caption)
                    .foregroundStyle(snapshot.online ? Color.secondary : Color.red)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Formatting.humanRate(decodeTPS))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                Sparkline(values: spark, height: 16, lineWidth: 1)
                    .frame(width: 64)
            }
        }
        .padding(.vertical, 5)
        .help(snapshot.model ?? snapshot.url)
        .accessibilityElement(children: .combine)
    }
}

/// Sidebar footer: fleet aggregate, brand + version, freshness, and a
/// permanently visible help button.
struct FleetFooter: View {
    @Environment(MonitorModel.self) private var model
    var onShowHelp: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                let online = model.snapshots.filter(\.online)
                let total = online.reduce(0.0) { partial, snap in
                    partial + (model.rates[snap.url]?.decodeTPS ?? snap.engine.decodeTPS ?? 0)
                }
                Text("Σ \(Formatting.humanRate(total)) decode")
                    .font(.footnote.weight(.semibold))
                HStack(spacing: 6) {
                    Text(BuildInfo.brandLine)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let updated = model.lastUpdated {
                        Text("· updated \(Formatting.relativeAge(of: updated))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer()
            Button(action: onShowHelp) {
                Image(systemName: "questionmark.circle")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("SplashMon help — what the numbers mean")
            .accessibilityLabel("Open help")
            if model.paused {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(.yellow)
                    .help("Polling paused")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}