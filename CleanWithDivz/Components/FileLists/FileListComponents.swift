import QuickLookThumbnailing
import SwiftUI

struct FileIconView: View {
    let url: URL
    var size: CGFloat = 18

    var body: some View {
        Image(nsImage: IconProvider.shared.icon(for: url))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Quick Look thumbnail with a Finder-icon fallback.
struct FileThumbnailView: View {
    let url: URL
    var maxSize = CGSize(width: 260, height: 180)
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                FileIconView(url: url, size: 96)
            }
        }
        .frame(maxWidth: maxSize.width, maxHeight: maxSize.height)
        .task(id: url) {
            image = nil
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: maxSize, scale: NSScreen.main?.backingScaleFactor ?? 2,
                representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// Bottom bar with selection summary and the primary action.
struct SelectionActionBar<Actions: View>: View {
    let selectedCount: Int
    let selectedSize: Int64
    let totalCount: Int
    var onSelectAll: () -> Void
    var onDeselectAll: () -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 14) {
            Button("Select All", action: onSelectAll).buttonStyle(.link).disabled(totalCount == 0)
            Button("Deselect All", action: onDeselectAll).buttonStyle(.link).disabled(selectedCount == 0)
            Divider().frame(height: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(selectedSize.formattedBytes).font(.metricSmall).monospacedDigit().contentTransition(.numericText())
                Text("\(selectedCount.formattedCount) of \(totalCount.formattedCount) selected")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            actions
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .animation(.snappy, value: selectedSize)
    }
}

/// Checkbox bound to set membership, used in tables and lists.
struct SelectionCheckbox: View {
    let isOn: Bool
    let toggle: (Bool) -> Void

    var body: some View {
        Toggle("", isOn: Binding(get: { isOn }, set: toggle))
            .toggleStyle(.checkbox)
            .labelsHidden()
    }
}
