import SwiftUI

/// Interactive Space Lens treemap. Tile area is proportional to size; colour shows the dominant file type.
struct TreemapView: View {
    let nodes: [FolderNode]
    var selectedID: URL?
    var onSelect: (FolderNode) -> Void
    var onOpen: (FolderNode) -> Void

    @State private var hovered: URL?

    var body: some View {
        GeometryReader { geo in
            let rects = TreemapLayout.squarify(
                nodes.map { (id: $0.id, value: Double($0.size)) },
                in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(nodes) { node in
                    if let rect = rects[node.id] {
                        TreemapTile(node: node, size: rect.size,
                                    isSelected: selectedID == node.id, isHovered: hovered == node.id)
                            .frame(width: max(rect.width - 3, 0), height: max(rect.height - 3, 0))
                            .offset(x: rect.minX + 1.5, y: rect.minY + 1.5)
                            .onHover { inside in
                                if inside { hovered = node.id } else if hovered == node.id { hovered = nil }
                            }
                            .onTapGesture {
                                if node.isDirectory { onOpen(node) } else { onSelect(node) }
                            }
                            .contextMenu {
                                if node.isDirectory { Button("Open") { onOpen(node) } }
                                Button("Select") { onSelect(node) }
                                Button("Reveal in Finder") { FinderActions.reveal([node.url]) }
                            }
                            .help("\(node.name) — \(node.size.formattedBytes)")
                    }
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: nodes.map(\.id))
        }
    }
}

private struct TreemapTile: View {
    let node: FolderNode
    let size: CGSize
    let isSelected: Bool
    let isHovered: Bool

    var body: some View {
        let color = node.dominantKind.color
        RoundedRectangle(cornerRadius: min(10, min(size.width, size.height) / 4), style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(isHovered ? 0.95 : 0.80), color.opacity(isHovered ? 0.75 : 0.58)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                RoundedRectangle(cornerRadius: min(10, min(size.width, size.height) / 4), style: .continuous)
                    .strokeBorder(isSelected ? Color.white : Color.white.opacity(0.18), lineWidth: isSelected ? 2.5 : 1)
            )
            .overlay(alignment: .topLeading) {
                if size.width > 70, size.height > 38 {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            if node.isDirectory {
                                Image(systemName: node.isPackage ? "shippingbox.fill" : "folder.fill").font(.caption2)
                            }
                            Text(node.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        }
                        Text(node.size.formattedBytes).font(.system(size: 11, weight: .medium)).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1)
                    .padding(8)
                }
            }
            .scaleEffect(isHovered ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .contentShape(Rectangle())
    }
}
