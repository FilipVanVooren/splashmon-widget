import SplashMonCore
import SwiftUI

/// Fleet sidebar + per-server detail, mirroring upstream's tab layout
/// (Fleet / Overview / Sessions / Memory) with the TUI status bar promoted
/// into the toolbar.
public struct RootView: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var section: DetailSection = .overview

    enum DetailSection: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case sessions = "Sessions"
        case memory = "Memory"

        var id: String { rawValue }
    }

    public init() {}

    public var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            FleetSidebar(selectedURL: model.selectedURL) { url in
                model.select(url: url)
            }
            .refreshable {
                await model.refreshNow()
            }
            .toolbar {
                ToolbarItem {
                    Button {
                        model.showSettings = true
                    } label: {
                        Label("Servers & settings", systemImage: "gearshape")
                    }
                    .help("Servers & settings")
                }
            }
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                AggregateHeader()
            }
            ToolbarItemGroup {
                Button {
                    model.togglePaused()
                } label: {
                    Label(
                        model.paused ? "Resume polling" : "Pause polling",
                        systemImage: model.paused ? "play.fill" : "pause.fill")
                }
                .help(model.paused ? "Resume polling" : "Pause polling")

                Button {
                    Task { await model.refreshNow() }
                } label: {
                    Label("Refresh now", systemImage: "arrow.clockwise")
                }
                .help("Refresh now")
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView()
        }
        .task {
            model.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.appDidEnterBackground()
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let snapshot = model.selectedSnapshot {
            let history = model.history(for: snapshot.url)
            VStack(spacing: 0) {
                Picker("Section", selection: $section) {
                    ForEach(DetailSection.allCases) { part in
                        Text(part.rawValue).tag(part)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch section {
                case .overview:
                    ServerOverviewView(snapshot: snapshot, history: history)
                case .sessions:
                    SessionsView(snapshot: snapshot)
                case .memory:
                    MemoryView(snapshot: snapshot)
                }
            }
            .navigationTitle(snapshot.model ?? snapshot.label)
        } else {
            ContentUnavailableView {
                Label("No servers yet", systemImage: "point.3.connected.trianglepath.dotted")
            } description: {
                Text("Add a Splash server in Settings, or flip on Demo mode to explore the UI.")
            } actions: {
                Button("Open Settings") { model.showSettings = true }
            }
        }
    }
}

/// One-line global header like the TUI status bar:
/// `n server(s) · Σ x t/s decode · ●○ dots · k down · HH:MM:SS`.
struct AggregateHeader: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 6) {
                if model.snapshots.isEmpty {
                    Text("connecting…")
                        .foregroundStyle(.secondary)
                } else {
                    let online = model.snapshots.filter(\.online)
                    let total = online.reduce(0.0) { partial, snap in
                        let rate = model.rates[snap.url]?.decodeTPS ?? snap.engine.decodeTPS
                        return partial + (rate ?? 0)
                    }
                    Text("\(model.snapshots.count) server\(model.snapshots.count == 1 ? "" : "s")")
                        .foregroundStyle(.secondary)
                    Text("Σ \(Formatting.humanRate(total)) decode")
                        .fontWeight(.semibold)
                    ForEach(online.prefix(6)) { snap in
                        StatusDot(color: StatusStyle.readyDot(snap.engine.ready), size: 7,
                                  hollow: !snap.engine.ready)
                    }
                    let downs = model.snapshots.count - online.count
                    if downs > 0 {
                        Text("\(downs) down").foregroundStyle(.red)
                    }
                    if model.paused {
                        Text("⏸ paused").foregroundStyle(.yellow)
                    }
                    Text(Formatting.clock())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .font(.footnote)
        }
    }
}