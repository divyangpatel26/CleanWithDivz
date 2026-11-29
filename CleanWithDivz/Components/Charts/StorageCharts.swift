import Charts
import SwiftUI

/// Horizontal segmented usage bar.
struct StorageBar: View {
    struct Segment: Identifiable {
        let id: String
        let value: Double
        let color: Color
    }

    let segments: [Segment]
    let total: Double
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: total > 0 ? max(0, geo.size.width * segment.value / total) : 0)
                }
                Spacer(minLength: 0)
            }
            .background(Color.primary.opacity(0.08))
            .clipShape(Capsule())
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.5), value: segments.map(\.value))
    }
}

struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 8
    var colors: [Color] = Theme.brandColors

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(AngularGradient(colors: colors + [colors.first ?? Theme.blue], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: progress)
        }
    }
}

/// Donut chart of disk usage built with Swift Charts.
struct StorageDonutChart: View {
    struct Slice: Identifiable {
        let id: String
        let title: String
        let bytes: Int64
        let color: Color
    }

    let slices: [Slice]
    let centerValue: String
    let centerTitle: String
    /// Slice to emphasise (e.g. the legend row under the pointer).
    var highlighted: String?

    var body: some View {
        ZStack {
            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Size", Double(max(slice.bytes, 0))),
                    innerRadius: .ratio(0.66),
                    outerRadius: .ratio(highlighted == slice.id ? 1.0 : 0.94),
                    angularInset: 1.2
                )
                .cornerRadius(3)
                .foregroundStyle(slice.color)
            }
            .chartLegend(.hidden)
            .animation(.spring(response: 0.35), value: highlighted)

            VStack(spacing: 2) {
                let focus = slices.first { $0.id == highlighted }
                Text(focus.map { $0.bytes.formattedBytes } ?? centerValue)
                    .font(.metricSmall)
                    .monospacedDigit()
                Text(focus?.title ?? centerTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Compact horizontal bars of bytes by file kind (top five).
struct KindBreakdownChart: View {
    let breakdown: [FileKind: Int64]

    private var entries: [(kind: FileKind, bytes: Int64)] {
        breakdown.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) }
    }

    var body: some View {
        let maximum = Double(entries.first?.bytes ?? 1)
        if entries.isEmpty {
            Text("No files").font(.caption).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(entries, id: \.kind) { entry in
                    HStack(spacing: 6) {
                        Text(entry.kind.title).font(.caption2).foregroundStyle(.secondary)
                            .frame(width: 70, alignment: .leading).lineLimit(1)
                        GeometryReader { geo in
                            Capsule().fill(entry.kind.color)
                                .frame(width: max(3, geo.size.width * Double(entry.bytes) / maximum))
                        }
                        .frame(height: 6)
                        Text(entry.bytes.formattedBytes).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 58, alignment: .trailing)
                    }
                }
            }
        }
    }
}
