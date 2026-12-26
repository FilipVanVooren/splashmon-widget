import SplashMonCore
import SwiftUI

/// Memory & KV drill-down — port of upstream's `ui/memory.py`: KV pool pages,
/// Metal footprint, memory governor, SSD tier, state cache and weights
/// residency.
struct MemoryView: View {
    var snapshot: ServerSnapshot

    private var memory: MemoryFacts { snapshot.memory }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                kvCard
                metalCard
                governorCard
                diskCard
                stateAndWeights
            }
            .padding()
            .frame(maxWidth: 900, alignment: .leading)
        }
    }

    // MARK: KV pool

    private var kvCard: some View {
        Card("KV cache pool") {
            StackedBar(
                segments: [
                    .init(fraction: memory.kvUsedFraction ?? 0, color: .green),
                    .init(fraction: memory.kvCachedFraction ?? 0, color: .yellow),
                ],
                height: 10)
            HStack(spacing: 14) {
                LegendChip(color: .green, text: "active \(memory.kvPagesActive)")
                LegendChip(color: .yellow, text: "cache \(memory.kvPagesCache)")
                LegendChip(
                    color: Color.secondary.opacity(0.4),
                    text: "free \(memory.kvPagesFree)")
            }
            .font(.caption)
            HStack(spacing: 18) {
                StatTile(
                    title: "Allocated pages", value: Formatting.humanInt(memory.kvPagesAllocated),
                    subtitle: "block \(memory.kvBlockTokens) tok")
                StatTile(
                    title: "Active bytes", value: Formatting.humanBytes(memory.kvActiveBytes))
                StatTile(
                    title: "Allocated bytes", value: Formatting.humanBytes(memory.kvAllocatedBytes))
                StatTile(
                    title: "Reclaimable", value: Formatting.humanBytes(memory.kvReclaimableBytes),
                    tint: (memory.kvReclaimableBytes > 0) ? .orange : nil)
            }
        }
    }

    // MARK: Metal

    private var metalCard: some View {
        Card("Metal memory") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                StatTile(title: "Current", value: Formatting.humanBytes(memory.metalCurrent))
                StatTile(title: "Peak", value: Formatting.humanBytes(memory.metalPeak))
                StatTile(
                    title: "Allocated", value: Formatting.humanBytes(memory.metalAllocated))
                StatTile(
                    title: "Health",
                    value: memory.metalHealthy == true ? "healthy" : (memory.metalHealthy == false ? "FAULT" : "—"),
                    subtitle: memory.metalFailure?.isEmpty == false ? memory.metalFailure : nil,
                    tint: memory.metalHealthy == false ? .red : (memory.metalHealthy == true ? .green : nil))
            }
        }
    }

    // MARK: Governor

    private var governorCard: some View {
        Card("Memory governor") {
            if memory.govLimit != nil, memory.govCharged != nil {
                let fraction = Double(memory.govCharged ?? 0) / Double(max(1, memory.govLimit ?? 1))
                FractionBar(
                    fraction: fraction,
                    tint: fraction > 0.9 ? .red : (fraction > 0.75 ? .orange : .green),
                    height: 8)
                HStack {
                    Text("charged \(Formatting.humanBytes(memory.govCharged)) of \(Formatting.humanBytes(memory.govLimit))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let headroom = memory.govHeadroom {
                        Text("headroom \(Formatting.humanBytes(Double(headroom)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let pressure = memory.govSystemPressure {
                        Badge(text: pressure, tint: .blue)
                    }
                }
            } else {
                Text("No governor data reported.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Disk

    private var diskCard: some View {
        Card("SSD tier") {
            if let used = memory.diskUsed, let limit = memory.diskLimit, limit > 0 {
                let fraction = Double(used) / Double(limit)
                FractionBar(
                    fraction: fraction,
                    tint: fraction > 0.9 ? .red : (fraction > 0.75 ? .orange : .accentColor),
                    height: 8)
                HStack(spacing: 18) {
                    StatTile(title: "Used", value: Formatting.humanBytes(Double(used)),
                             subtitle: "of \(Formatting.humanBytes(Double(limit)))")
                    StatTile(
                        title: "Written / hour",
                        value: Formatting.humanBytes(memory.diskWrittenHour))
                    StatTile(
                        title: "Written / day",
                        value: Formatting.humanBytes(memory.diskWrittenDay))
                }
            } else {
                Text("No disk tier reported.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: State cache + weights

    private var stateAndWeights: some View {
        HStack(alignment: .top, spacing: 16) {
            Card("State cache") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                    StatTile(title: "Entries", value: Formatting.humanInt(memory.stateEntries))
                    StatTile(title: "In use", value: Formatting.humanInt(memory.stateInUse))
                    StatTile(title: "Bytes", value: Formatting.humanBytes(memory.stateBytes))
                    StatTile(title: "Active lanes", value: "\(memory.stateActiveLanes)")
                }
            }
            Card("Weights") {
                HStack(spacing: 8) {
                    Badge(
                        text: memory.weightsReleased == true ? "released" : "resident",
                        tint: memory.weightsReleased == true ? .orange : .green)
                    if memory.weightsRestoring == true {
                        Badge(text: "restoring", tint: .blue)
                    }
                    if let idle = memory.weightsIdleReleaseSeconds {
                        Text("idle release \(Formatting.duration(idle))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Titled card container used across MemoryView.
struct Card<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct LegendChip: View {
    var color: Color
    var text: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).monospacedDigit()
        }
    }
}