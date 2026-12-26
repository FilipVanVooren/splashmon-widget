import AppKit
import SplashMonCore
import SwiftUI

/// Compact fleet glance for the macOS menu bar (MacBook / Mac Studio): one
/// row per server with its live decode TPS, plus the aggregate and the usual
/// controls. Shares the app's MonitorModel, so it never double-polls.
struct MenuBarContent: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("splashmon")
                    .font(.headline)
                Spacer()
                Text(Formatting.clock())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if model.snapshots.isEmpty {
                Text(model.paused ? "Paused — no data yet." : "Connecting…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Divider()
                ForEach(model.snapshots) { snapshot in
                    MenuBarRow(snapshot: snapshot,
                               decodeTPS: model.rates[snapshot.url]?.decodeTPS
                                 ?? snapshot.engine.decodeTPS)
                }
                Divider()
                FleetAggregateLine()
            }

            HStack {
                Button(model.paused ? "Resume" : "Pause") {
                    model.togglePaused()
                }
                Button("Refresh") {
                    Task { await model.refreshNow() }
                }
                Spacer()
                Button("Open SplashMon") {
                    openWindow(id: "main")
                }
                Button("Settings…") {
                    model.showSettings = true
                    openWindow(id: "main")
                }
                Button("Help…") {
                    openWindow(id: "help")
                }
            }
            .buttonStyle(.link)
            .font(.footnote)

            Divider()
            HStack {
                Spacer()
                Button("Quit splashmon") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.link)
                .font(.footnote)
                Spacer()
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}

private struct MenuBarRow: View {
    var snapshot: ServerSnapshot
    var decodeTPS: Double?

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(color: StatusStyle.online(snapshot.online), size: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.label).font(.subheadline.weight(.medium))
                Text(snapshot.online ? (snapshot.model ?? "—") : (snapshot.error ?? "offline"))
                    .font(.caption2)
                    .foregroundStyle(snapshot.online ? Color.secondary : Color.red)
                    .lineLimit(1)
            }
            Spacer()
            Text(Formatting.humanRate(decodeTPS))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
    }
}

private struct FleetAggregateLine: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        let online = model.snapshots.filter(\.online)
        let total = online.reduce(0.0) { partial, snap in
            partial + (model.rates[snap.url]?.decodeTPS ?? snap.engine.decodeTPS ?? 0)
        }
        let downs = model.snapshots.count - online.count
        HStack {
            Text("Σ \(Formatting.humanRate(total)) decode")
                .font(.footnote.weight(.semibold))
            if downs > 0 {
                Text("\(downs) down").font(.caption).foregroundStyle(.red)
            }
            if model.paused {
                Text("⏸ paused").font(.caption).foregroundStyle(.yellow)
            }
            Spacer()
            Text("\(online.count)/\(model.snapshots.count) up")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}