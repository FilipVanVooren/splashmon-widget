import SplashMonCore
import SwiftUI

/// The Overview tab: throughput, latency, engine state and request totals —
/// the native twin of upstream's `ui/overview.py`.
struct ServerOverviewView: View {
    var snapshot: ServerSnapshot
    var history: ServerHistory?

    private var decodeLive: Double? {
        history?.latestDecodeTPS ?? snapshot.engine.decodeTPS
    }
    private var prefillLive: Double? {
        history?.latestPrefillTPS ?? snapshot.engine.prefillTPS
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !snapshot.online {
                    offlineBanner
                }
                badgeRow
                throughputCard
                latencyGrid
                requestsGrid
            }
            .padding()
            .frame(maxWidth: 900, alignment: .leading)
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Server unreachable").fontWeight(.semibold)
                Text(snapshot.error ?? "unknown error")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var badgeRow: some View {
        HStack(spacing: 8) {
            Badge(
                text: snapshot.engine.ready ? "ready" : "starting",
                tint: snapshot.engine.ready ? .green : .yellow)
            Badge(text: snapshot.engine.pressure, tint: pressureTint)
            Badge(text: snapshot.engine.thermal, tint: thermalTint)
            if let share = snapshot.engine.gpuShare {
                Badge(text: "GPU \(share)%", tint: .blue)
            }
            if let context = snapshot.engine.maxContext {
                Badge(text: "ctx \(Formatting.humanInt(Double(context)))", tint: .secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var pressureTint: Color {
        switch snapshot.engine.pressure {
        case "nominal", "normal": return .green
        case "warning", "elevated": return .orange
        case "critical", "urgent": return .red
        default: return .secondary
        }
    }

    private var thermalTint: Color {
        switch snapshot.engine.thermal {
        case "nominal": return .green
        case "fair", "moderate": return .orange
        case "serious", "critical": return .red
        default: return .secondary
        }
    }

    private var throughputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("decode")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Formatting.humanRate(decodeLive))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("engine avg \(Formatting.humanRate(snapshot.engine.decodeTPS))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("prefill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Formatting.humanRate(prefillLive))
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                    Text("engine avg \(Formatting.humanRate(snapshot.engine.prefillTPS))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let uptime = history?.uptimeSeconds(now: Date().timeIntervalSince1970)
                    ?? snapshot.uptimeSeconds()
                {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("uptime").font(.caption).foregroundStyle(.secondary)
                        Text(Formatting.duration(uptime))
                            .font(.headline.monospacedDigit())
                    }
                }
            }
            Sparkline(values: history?.decodeSpark ?? [], height: 56, lineWidth: 2)
                .accessibilityLabel("Decode throughput sparkline")
            Sparkline(values: history?.prefillSpark ?? [], height: 28, lineWidth: 1.5)
                .accessibilityLabel("Prefill throughput sparkline")
        }
        .padding(14)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var latencyGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Latency & speculation").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                StatTile(title: "TTFT p50", value: Formatting.millis(snapshot.engine.ttftP50Ms))
                StatTile(title: "TTFT p95", value: Formatting.millis(snapshot.engine.ttftP95Ms))
                StatTile(title: "ITL p50", value: Formatting.millis(snapshot.engine.itlP50Ms))
                StatTile(title: "ITL p95", value: Formatting.millis(snapshot.engine.itlP95Ms))
                StatTile(
                    title: "Cycle", value: Formatting.millis(snapshot.engine.cycleMs),
                    subtitle: "per decode step")
                StatTile(
                    title: "Draft acceptance",
                    value: snapshot.engine.draftAcceptance.map { Formatting.percent($0) } ?? "—",
                    subtitle: snapshot.engine.draftAcceptance == nil ? "no speculation" : nil,
                    tint: (snapshot.engine.draftAcceptance ?? 0) > 0.8 ? .green : nil)
            }
        }
    }

    private var requestsGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Requests & cache").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                StatTile(title: "Submitted", value: Formatting.humanInt(Double(snapshot.totals.submitted)))
                StatTile(title: "Completed", value: Formatting.humanInt(Double(snapshot.totals.completed)), tint: .green)
                StatTile(title: "Cancelled", value: Formatting.humanInt(Double(snapshot.totals.cancelled)))
                StatTile(title: "Timed out", value: Formatting.humanInt(Double(snapshot.totals.timedOut)))
                StatTile(
                    title: "Failed", value: Formatting.humanInt(Double(snapshot.totals.failed)),
                    tint: snapshot.totals.failed > 0 ? .red : nil)
                StatTile(
                    title: "Cache hit", value: Formatting.percent(snapshot.cache.hitRate),
                    subtitle: "token hit \(Formatting.percent(snapshot.cache.tokenHitRate))")
            }
        }
    }
}

/// Small pill used for engine badges.
struct Badge: View {
    var text: String
    var tint: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.18), in: Capsule())
            .foregroundStyle(tint.opacity(0.9))
    }
}