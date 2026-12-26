import SplashMonCore
import SwiftUI

/// Live sessions for the selected server — port of upstream's
/// `ui/sessions.py` table: id, phase, priority, prompt progress, generated
/// tokens, age; oldest first.
struct SessionsView: View {
    var snapshot: ServerSnapshot

    var body: some View {
        Group {
            if snapshot.sessions.isEmpty {
                ContentUnavailableView(
                    "No active requests",
                    systemImage: "tray",
                    description: Text(
                        snapshot.online
                            ? "This server is idle. Requests appear here from admission through decode."
                            : "Server unreachable — showing last known state (empty)."))
            } else {
                List(snapshot.sessions) { session in
                    SessionRow(session: session)
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !snapshot.sessions.isEmpty {
                HStack(spacing: 14) {
                    Label("\(snapshot.sessions.count) active", systemImage: "number")
                    Label("busy lanes \(snapshot.queue.busyLanes)", systemImage: "cpu")
                    if snapshot.queue.queued > 0 {
                        Label("\(snapshot.queue.queued) queued", systemImage: "hourglass")
                    }
                    Spacer()
                    Text("oldest first")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .font(.footnote)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }
}

struct SessionRow: View {
    var session: SessionInfo

    var body: some View {
        HStack(spacing: 10) {
            // Phase chip, coloured like the widget chips.
            Text(PhaseStyle.label(for: session.phase))
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(PhaseStyle.color(for: session.phase).opacity(0.18), in: Capsule())
                .foregroundStyle(PhaseStyle.color(for: session.phase))
                .frame(width: 74, alignment: .center)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(session.shortID)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(session.priority)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                    if let kvMode = session.kvMode {
                        Text(kvMode)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                progressLine
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                Text(generatedLabel)
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                Text(Formatting.duration(session.ageMs / 1000))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var progressLine: some View {
        if session.prefillDone {
            // Decoding: show generated vs max_new_tokens.
            HStack(spacing: 6) {
                FractionBar(
                    fraction: session.maxNewTokens.map {
                        Double(session.generatedTokens) / Double(max(1, $0))
                    } ?? 0,
                    tint: PhaseStyle.color(for: "decode"), height: 5)
                    .frame(maxWidth: 180)
                if let maxNew = session.maxNewTokens {
                    Text("\(session.generatedTokens)/\(maxNew)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } else {
            // Prefill/queued: show prompt processed vs total.
            HStack(spacing: 6) {
                FractionBar(
                    fraction: session.promptTokens > 0
                        ? Double(session.promptProcessed) / Double(session.promptTokens) : 0,
                    tint: PhaseStyle.color(for: session.phase), height: 5)
                    .frame(maxWidth: 180)
                Text("\(session.promptProcessed)/\(session.promptTokens) prompt")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var generatedLabel: String {
        if session.prefillDone {
            return "\(Formatting.humanInt(Double(session.generatedTokens))) tok"
        }
        return "—"
    }
}