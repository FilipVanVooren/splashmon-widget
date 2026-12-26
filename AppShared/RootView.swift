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

/// Lean global header for the toolbar: the headline number first, everything
/// else demoted or dropped (per-server dots live in the sidebar, the clock was
/// noise at toolbar size).
struct AggregateHeader: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            if model.snapshots.isEmpty {
                Text("connecting…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let online = model.snapshots.filter(\.online)
                let total = online.reduce(0.0) { partial, snap in
                    let rate = model.rates[snap.url]?.decodeTPS ?? snap.engine.decodeTPS
                    return partial + (rate ?? 0)
                }
                let downs = model.snapshots.count - online.count
                HStack(spacing: 10) {
                    Text("Σ \(Formatting.humanRate(total))")
                        .font(.headline.monospacedDigit())
                    Text("decode")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(online.count)/\(model.snapshots.count) up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if downs > 0 {
                        Text("\(downs) down")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                    }
                    if model.paused {
                        Image(systemName: "pause.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("Polling paused")
                    }
                }
            }
        }
    }
}