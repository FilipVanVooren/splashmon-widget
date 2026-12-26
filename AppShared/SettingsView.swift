import SplashMonCore
import SwiftUI

/// Server manager + monitoring settings — the native twin of upstream's CLI
/// flags (--url/--api-key/--interval/--demo). Edits stage into a draft and
/// apply through `MonitorModel.applyConfig`, which restarts polling and asks
/// WidgetKit to reload timelines.
///
/// Layout notes (v1.1 rework): grouped form style for breathing room, every
/// input gets an explicit caption (no placeholder-only rows), and on macOS the
/// sheet is pinned to a comfortable fixed size instead of hugging content.
struct SettingsView: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var draft: MonitorConfig
    @AppStorage(ThemePreference.storageKey) private var appearance = "system"
    /// Per-row URL validation feedback, keyed by server id.
    @State private var invalidRows: Set<String> = []

    init() {
        // Draft starts from the live config; filled properly in .task below
        // (init cannot read @Environment yet).
        _draft = State(initialValue: .initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                serversSection
                monitoringSection
                appearanceSection
                widgetsSection
                aboutSection
            }
            .formStyle(.grouped)
            #if os(macOS)
            .frame(minWidth: 700, idealWidth: 760, minHeight: 640, idealHeight: 720)
            #endif
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // Invalid rows don't block Apply: the poller marks them
                    // unreachable (like upstream), and demo mode must stay
                    // usable while a URL is being fixed.
                    Button("Apply") {
                        apply()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .task {
                draft = model.config
                revalidate()
            }
        }
    }

    // MARK: Sections

    private var serversSection: some View {
        Section {
            ForEach(Array(draft.servers.enumerated()), id: \.element.id) { index, server in
                ServerRow(
                    server: serverBinding(at: index),
                    index: index,
                    count: draft.servers.count,
                    isInvalid: invalidRows.contains(server.id),
                    onMoveUp: { move(from: index, by: -1) },
                    onMoveDown: { move(from: index, by: 1) },
                    onDelete: { delete(at: index) })
            }
            Button {
                addServer()
            } label: {
                Label("Add server", systemImage: "plus")
            }
        } header: {
            Text("Servers")
        } footer: {
            Text(
                "Bare host:port or full http(s) URL. Unix-socket servers aren't supported — run splash serve on TCP.")
            .font(.caption)
        }
    }

    private var monitoringSection: some View {
        Section("Monitoring") {
            HStack(spacing: 12) {
                Text("Poll interval")
                Slider(value: $draft.pollIntervalSeconds, in: 0.25...10, step: 0.25)
                Text("\(draft.pollIntervalSeconds, specifier: "%.2f")s")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
            .padding(.vertical, 4)

            Toggle("Demo mode", isOn: $draft.demoEnabled)
                .padding(.vertical, 2)
            if draft.demoEnabled {
                Stepper(value: $draft.demoServerCount, in: 1...4) {
                    Text("Simulated servers: \(draft.demoServerCount)")
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: $appearance) {
                Label("System", systemImage: "circle.lefthalf.filled")
                    .tag("system")
                Label("Light", systemImage: "sun.max")
                    .tag("light")
                Label("Dark", systemImage: "moon.stars")
                    .tag("dark")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.vertical, 4)
        }
    }

    private var widgetsSection: some View {
        Section("Widgets") {
            VStack(alignment: .leading, spacing: 8) {
                HelpLine(
                    icon: "iphone",
                    text: "iPhone / iPad: long-press the Home Screen → + → search “SplashMon”.")
                HelpLine(
                    icon: "lock.fill",
                    text: "Lock Screen & StandBy: customize → Widgets → SplashMon (rectangular/circular).")
                HelpLine(
                    icon: "desktopcomputer",
                    text: "Mac: right-click the desktop → Edit Widgets… (or Notification Center).")
                HelpLine(
                    icon: "arrow.triangle.2.circlepath",
                    text: "Widgets refresh about once a minute while this app runs anywhere on your account, and fetch directly when the cache goes stale.")
            }
            .padding(.vertical, 4)
        }
    }

    private var aboutSection: some View {
        Section("About") {
            #if os(macOS)
            Button("Open in-app help…") {
                openWindow(id: "help")
            }
            #endif
            LabeledContent("Version", value: "\(BuildInfo.version) (\(BuildInfo.build))")
            LabeledContent("Monitors", value: "Splash inference servers (/status)")
            Link(destination: URL(string: "https://github.com/incoai/splash")!) {
                Text("About Splash")
            }
            Link(destination: URL(string: "https://github.com/FilipVanVooren/splashmon-widget")!) {
                Text("splashmon-widget on GitHub")
            }
        }
    }

    // MARK: Draft mutations

    private func serverBinding(at index: Int) -> Binding<ServerConfig> {
        Binding(
            get: { draft.servers[index] },
            set: { newValue in
                draft.servers[index] = newValue
                revalidate()
            })
    }

    private func addServer() {
        draft.servers.append(ServerConfig(label: "server \(draft.servers.count + 1)", url: ""))
    }

    private func delete(at index: Int) {
        guard draft.servers.indices.contains(index) else { return }
        draft.servers.remove(at: index)
        revalidate()
    }

    private func move(from source: Int, by delta: Int) {
        let target = source + delta
        guard draft.servers.indices.contains(source), draft.servers.indices.contains(target)
        else { return }
        draft.servers.swapAt(source, target)
    }

    private func revalidate() {
        invalidRows = []
        for server in draft.servers where !server.url.trimmingCharacters(in: .whitespaces).isEmpty {
            if (try? normalizeURL(server.url)) == nil {
                invalidRows.insert(server.id)
            }
        }
    }

    private func apply() {
        // Drop empty-URL rows; keep everything else as typed.
        var cleaned = draft
        cleaned.servers.removeAll { $0.url.trimmingCharacters(in: .whitespaces).isEmpty }
        if cleaned.servers.isEmpty {
            cleaned = .initial
        }
        model.applyConfig(cleaned)
        dismiss()
    }
}

/// One editable server: validity dot + label on the first line, then clearly
/// labelled URL and API-key fields with room to breathe.
private struct ServerRow: View {
    @Binding var server: ServerConfig
    var index: Int
    var count: Int
    var isInvalid: Bool
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isInvalid ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isInvalid ? Color.red : Color.green)
                    .accessibilityLabel(isInvalid ? "Invalid URL" : "Valid URL")
                TextField("Label", text: $server.label)
                    .textFieldStyle(.roundedBorder)
                Spacer(minLength: 12)
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                }
                .disabled(index == 0)
                .help("Move up")
                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                }
                .disabled(index == count - 1)
                .help("Move down")
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .help("Remove server")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Server URL")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("host:port or http://…", text: $server.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API key (optional)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("Bearer token, if the server requires one", text: apiKeyBinding)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 6)
    }

    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { server.apiKey ?? "" },
            set: { server.apiKey = $0.isEmpty ? nil : $0 }
        )
    }
}

/// Icon + text row used in the widget help section.
private struct HelpLine: View {
    var icon: String
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
    }
}