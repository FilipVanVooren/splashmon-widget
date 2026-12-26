import SplashMonCore
import SwiftUI

/// Server manager + monitoring settings — the native twin of upstream's CLI
/// flags (--url/--api-key/--interval/--demo). Edits stage into a draft and
/// apply through `MonitorModel.applyConfig`, which restarts polling and asks
/// WidgetKit to reload timelines.
struct SettingsView: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MonitorConfig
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
                }

                Section("Monitoring") {
                    HStack {
                        Text("Poll interval")
                        Slider(
                            value: $draft.pollIntervalSeconds, in: 0.25...10, step: 0.25)
                        Text("\(draft.pollIntervalSeconds, specifier: "%.2f")s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                    Toggle("Demo mode", isOn: $draft.demoEnabled)
                    if draft.demoEnabled {
                        Stepper(
                            "Simulated servers: \(draft.demoServerCount)",
                            value: $draft.demoServerCount, in: 1...4
                        )
                        .disabled(!draft.demoEnabled)
                    }
                }

                Section("Widgets") {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            "iPhone / iPad: long-press the Home Screen → + → search “SplashMon”.",
                            systemImage: "iphone")
                        Label(
                            "Lock Screen & StandBy: customize → Widgets → SplashMon (rectangular/circular).",
                            systemImage: "lock.fill")
                        Label(
                            "Mac: right-click the desktop → Edit Widgets… (or Notification Center).",
                            systemImage: "desktopcomputer")
                        Label(
                            "Widgets refresh about once a minute while this app runs anywhere on your account, and fetch directly when the cache goes stale.",
                            systemImage: "arrow.triangle.2.circlepath")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section("About") {
                    LabeledContent("Version", value: "1.0")
                    LabeledContent("Monitors", value: "Splash inference servers (/status)")
                    Link(destination: URL(string: "https://github.com/incoai/splash")!) {
                        Text("About Splash")
                    }
                }
            }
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

/// One editable server row: label, URL, optional API key, validity dot,
/// reorder + delete controls.
private struct ServerRow: View {
    @Binding var server: ServerConfig
    var index: Int
    var count: Int
    var isInvalid: Bool
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: isInvalid ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isInvalid ? .red : .green)
                    .accessibilityLabel(isInvalid ? "Invalid URL" : "Valid URL")
                TextField("Label", text: $server.label)
                    .textFieldStyle(.roundedBorder)
                Spacer(minLength: 8)
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                }
                .disabled(index == 0)
                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                }
                .disabled(index == count - 1)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
            }
            TextField("host:port or http://…", text: $server.url)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            SecureField("API key (optional)", text: apiKeyBinding)
                .textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 2)
    }

    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { server.apiKey ?? "" },
            set: { server.apiKey = $0.isEmpty ? nil : $0 }
        )
    }
}