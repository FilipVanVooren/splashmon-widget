import SplashMonCore
import SwiftUI

/// Fleet sidebar + per-server detail, mirroring upstream's tab layout
/// (Fleet / Overview / Sessions / Memory) with the fleet aggregate promoted
/// into the toolbar as a live sparkline.
public struct RootView: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #else
    @State private var showHelp = false
    #endif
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
            FleetSidebar(selectedURL: model.selectedURL, onShowHelp: openHelp) { url in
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
                    openHelp()
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                }
                .help("Help — what the numbers mean")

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
        #if os(iOS)
        .sheet(isPresented: $showHelp) {
            HelpView()
        }
        #endif
        // The rewired macOS Help-menu item posts this notification.
        .onReceive(
            NotificationCenter.default.publisher(for: .splashMonOpenHelp)
        ) { _ in
            openHelp()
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

    /// Help entry point: a dedicated window on macOS (reachable from the
    /// rewired Help menu even with no main window open), a sheet on iOS.
    private func openHelp() {
        #if os(macOS)
        openWindow(id: "help")
        #else
        showHelp = true
        #endif
    }

    /// Detail column: segmented section picker pinned to the very top, then
    /// the section content forced to fill from the top edge. The explicit
    /// frames matter: without them a compact-ideal child (e.g. the empty
    /// sessions state) lets macOS centre the whole stack vertically.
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
                .padding(.vertical, 10)
                .frame(minHeight: 44)

                Group {
                    switch section {
                    case .overview:
                        ServerOverviewView(snapshot: snapshot, history: history)
                    case .sessions:
                        SessionsView(snapshot: snapshot)
                    case .memory:
                        MemoryView(snapshot: snapshot)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

/// Toolbar centrepiece: fleet decode trend as a sparkline (same visual
/// language as the sidebar rows) next to the headline Σ number. Per-server
/// dots and the clock were removed in v1.1 — they lived better elsewhere.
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
                    Sparkline(values: model.fleetSpark, height: 20, lineWidth: 1.5)
                        .frame(width: 110)
                        .accessibilityLabel("Fleet decode throughput trend")
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Σ \(Formatting.humanRate(total))")
                            .font(.headline.monospacedDigit())
                        Text("\(online.count)/\(model.snapshots.count) up · decode")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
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