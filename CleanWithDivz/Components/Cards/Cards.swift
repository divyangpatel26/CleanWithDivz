import SwiftUI

/// Compact metric tile.
struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    var colors: [Color] = Theme.brandColors

    var body: some View {
        HStack(spacing: 12) {
            GradientIcon(symbol: symbol, colors: colors, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.metricSmall).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
    }
}

/// Disk capacity card with a usage bar.
struct StorageUsageCard: View {
    let disk: DiskInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GradientIcon(symbol: "internaldrive.fill", colors: [Theme.cyan, Theme.blue], size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(disk?.name ?? "Startup Disk").font(.sectionTitle)
                    Text(disk.map { "\($0.available.formattedBytes) available of \($0.total.formattedBytes)" } ?? "Capacity unavailable")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let disk {
                    Text("\(Int((disk.usedFraction * 100).rounded()))%")
                        .font(.metricSmall).monospacedDigit()
                }
            }
            if let disk {
                StorageBar(segments: [StorageBar.Segment(id: "used", value: Double(disk.used),
                                                         color: disk.usedFraction > 0.9 ? Theme.danger : Theme.blue)],
                           total: Double(disk.total))
                HStack {
                    Label("Used \(disk.used.formattedBytes)", systemImage: "circle.fill")
                        .foregroundStyle(disk.usedFraction > 0.9 ? Theme.danger : Theme.blue)
                    Spacer()
                    Label("Free \(disk.available.formattedBytes)", systemImage: "circle")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .labelStyle(DotLabelStyle())
            }
        }
        .card()
    }
}

struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 7))
            configuration.title.foregroundStyle(.secondary)
        }
    }
}

/// One of the three Smart Scan result cards.
struct ResultCard<Content: View>: View {
    let title: String
    let symbol: String
    let colors: [Color]
    let headline: String
    let caption: String
    let buttonTitle: String
    let action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                GradientIcon(symbol: symbol, colors: colors, size: 38)
                Text(title).font(.sectionTitle)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).font(.metric).monospacedDigit().contentTransition(.numericText())
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            content
            Spacer(minLength: 0)
            Button(buttonTitle, action: action)
                .buttonStyle(SecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, minHeight: 270, alignment: .topLeading)
        .card(padding: 20)
    }
}

/// A single labelled value row used in detail panes.
struct DetailRow: View {
    let label: String
    let value: String
    var selectable = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
            if selectable {
                Text(value).textSelection(.enabled).lineLimit(3)
            } else {
                Text(value).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
    }
}
