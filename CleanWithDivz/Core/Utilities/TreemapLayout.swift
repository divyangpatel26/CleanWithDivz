import CoreGraphics

/// Squarified treemap layout (Bruls, Huizing & van Wijk). Larger values get larger, squarer tiles.
enum TreemapLayout {
    static func squarify<ID: Hashable>(_ items: [(id: ID, value: Double)], in rect: CGRect) -> [ID: CGRect] {
        let positive = items.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        guard !positive.isEmpty, rect.width > 0, rect.height > 0 else { return [:] }
        let total = positive.reduce(0) { $0 + $1.value }
        let scale = Double(rect.width * rect.height) / total
        var remaining = positive.map { (id: $0.id, area: $0.value * scale) }
        var bounds = rect
        var result: [ID: CGRect] = [:]

        while !remaining.isEmpty {
            let side = Double(min(bounds.width, bounds.height))
            var row = [remaining[0]]
            var index = 1
            while index < remaining.count {
                let candidate = row + [remaining[index]]
                if worstRatio(candidate.map(\.area), side: side) <= worstRatio(row.map(\.area), side: side) {
                    row = candidate
                    index += 1
                } else {
                    break
                }
            }
            let rowArea = row.reduce(0) { $0 + $1.area }
            if bounds.width >= bounds.height {
                // Column on the left edge.
                let width = CGFloat(rowArea / Double(bounds.height))
                var y = bounds.minY
                for item in row {
                    let height = CGFloat(item.area) / max(width, .ulpOfOne)
                    result[item.id] = CGRect(x: bounds.minX, y: y, width: width, height: height)
                    y += height
                }
                bounds = CGRect(x: bounds.minX + width, y: bounds.minY, width: max(0, bounds.width - width), height: bounds.height)
            } else {
                // Row along the top edge.
                let height = CGFloat(rowArea / Double(bounds.width))
                var x = bounds.minX
                for item in row {
                    let width = CGFloat(item.area) / max(height, .ulpOfOne)
                    result[item.id] = CGRect(x: x, y: bounds.minY, width: width, height: height)
                    x += width
                }
                bounds = CGRect(x: bounds.minX, y: bounds.minY + height, width: bounds.width, height: max(0, bounds.height - height))
            }
            remaining.removeFirst(row.count)
        }
        return result
    }

    private static func worstRatio(_ areas: [Double], side: Double) -> Double {
        guard let maxArea = areas.max(), let minArea = areas.min(), side > 0 else { return .infinity }
        let sum = areas.reduce(0, +)
        let sideSquared = side * side
        let sumSquared = sum * sum
        return max(sideSquared * maxArea / sumSquared, sumSquared / (sideSquared * minArea))
    }
}
