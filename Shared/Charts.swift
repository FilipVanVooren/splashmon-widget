import SwiftUI

/// Dependency-free sparkline (the widget extension stays light, and the app
/// and widgets draw pixel-identical trends). Port of the TUI's spark concept.
///
/// Implemented with plain `Shape`s rather than `Canvas`: Canvas rasterisation
/// is unreliable inside WidgetKit extension processes (macOS desktop widgets
/// rendered fully blank with it), while Shape/Path drawing is bedrock.
public struct Sparkline: View {
    public var values: [Double]
    public var height: CGFloat
    public var lineWidth: CGFloat
    public var fill: Bool

    public init(
        values: [Double], height: CGFloat = 30, lineWidth: CGFloat = 1.5, fill: Bool = true
    ) {
        self.values = values
        self.height = height
        self.lineWidth = lineWidth
        self.fill = fill
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            // Flat zero baseline so idle servers still read as "a line".
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(height: max(1, lineWidth * 0.6))

            if !values.isEmpty {
                SparklineFillShape(values: values)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.35), .clear],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .opacity(fill ? 1 : 0)
                SparklineLineShape(values: values)
                    .stroke(
                        Color.accentColor,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: height)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard let latest = values.last else { return "No throughput history" }
        return String(format: "Throughput trend, latest %.0f tokens per second", latest)
    }
}

/// Polyline through normalised samples; a lone sample flattens across the
/// width so first paints still show a level.
struct SparklineLineShape: Shape {
    var values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let points = Self.points(values, in: rect)
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    /// Area under the polyline, closed along the bottom edge.
    static func points(_ samples: [Double], in rect: CGRect) -> [CGPoint] {
        guard !samples.isEmpty, rect.width > 1, rect.height > 1 else { return [] }
        let peak = max(samples.max() ?? 0, 0.0001)
        let usableHeight = rect.height
        func y(for value: Double) -> CGFloat {
            let ratio = CGFloat(value / peak)
            return rect.maxY - ratio * usableHeight
        }
        if samples.count == 1 {
            let flat = y(for: samples[0])
            return [CGPoint(x: rect.minX, y: flat), CGPoint(x: rect.maxX, y: flat)]
        }
        let stepX = rect.width / CGFloat(samples.count - 1)
        return samples.enumerated().map { index, value in
            CGPoint(
                x: rect.minX + CGFloat(index) * stepX,
                y: min(rect.maxY, max(rect.minY, y(for: value))))
        }
    }
}

struct SparklineFillShape: Shape {
    var values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let points = SparklineLineShape.points(values, in: rect)
        guard let first = points.first else { return path }
        path.move(to: CGPoint(x: first.x, y: rect.maxY))
        path.addLine(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Thin horizontal fraction bar (KV usage, governor charge, disk, …).
public struct FractionBar: View {
    public var fraction: Double?
    public var tint: Color
    public var height: CGFloat

    public init(fraction: Double?, tint: Color = Color.accentColor, height: CGFloat = 6) {
        self.fraction = fraction
        self.tint = tint
        self.height = height
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                if let fraction {
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * CGFloat(min(1, max(0, fraction))))
                }
            }
        }
        .frame(height: height)
    }
}

/// Stacked segments in one bar — used for the KV pool (active / cache / free).
public struct StackedBar: View {
    public struct Segment: Identifiable {
        public var fraction: Double
        public var color: Color
        public var id = UUID()

        public init(fraction: Double, color: Color) {
            self.fraction = fraction
            self.color = color
        }
    }

    public var segments: [Segment]
    public var height: CGFloat

    public init(segments: [Segment], height: CGFloat = 8) {
        self.segments = segments
        self.height = height
    }

    public var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(segments.filter { $0.fraction > 0 }) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: proxy.size.width * CGFloat(min(1, max(0, segment.fraction))))
                }
                Spacer(minLength: 0)
            }
        }
        .clipShape(Capsule())
        .frame(height: height)
        .overlay(Capsule().stroke(Color.secondary.opacity(0.25), lineWidth: 0.5))
    }
}

/// Small labelled statistic tile used across the detail screens.
public struct StatTile: View {
    public var title: String
    public var value: String
    public var subtitle: String?
    public var tint: Color?

    public init(title: String, value: String, subtitle: String? = nil, tint: Color? = nil) {
        self.title = title
        self.value = value
        self.tint = tint
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}