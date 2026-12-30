import CoreGraphics
import Foundation

/// A positioned rectangle in a squarified treemap.
public struct TreemapTile: Identifiable, @unchecked Sendable {
    public let id: String
    public let node: DiskNode
    public let rect: CGRect
    public let colorIndex: Int
    public let subTiles: [TreemapSubTile]

    public init(node: DiskNode, rect: CGRect, colorIndex: Int? = nil, subTiles: [TreemapSubTile] = []) {
        self.id = node.id
        self.node = node
        self.rect = rect
        self.colorIndex = colorIndex ?? node.paletteIndex
        self.subTiles = subTiles
    }
}

/// Subtle interior division inside a large parent tile for classic WinDirStat density.
public struct TreemapSubTile: Sendable {
    public let rect: CGRect
    public let shadeIndex: Int

    public init(rect: CGRect, shadeIndex: Int) {
        self.rect = rect
        self.shadeIndex = shadeIndex
    }
}

/// Pure, deterministic squarified treemap layout engine (Bruls, Huizing, van Wijk 2000).
public enum SquarifiedTreemap {
    public struct WeightedItem {
        public let index: Int
        public let weight: Double

        public init(index: Int, weight: Double) {
            self.index = index
            self.weight = weight
        }
    }

    public struct LayoutRect {
        public let index: Int
        public let rect: CGRect

        public init(index: Int, rect: CGRect) {
            self.index = index
            self.rect = rect
        }
    }

    /// Computes squarified treemap tiles for a node's children inside `bounds`.
    public static func layout(
        children: [DiskNode],
        in bounds: CGRect,
        maxVisibleTiles: Int = 65,
        includeSubTiles: Bool = true
    ) -> [TreemapTile] {
        guard bounds.width > 1, bounds.height > 1 else { return [] }
        let positive = children.filter { $0.sizeBytes > 0 }.sorted { $0.sizeBytes > $1.sizeBytes }
        guard !positive.isEmpty else { return [] }

        let total = positive.reduce(Double(0)) { $0 + Double($1.sizeBytes) }
        guard total > 0 else { return [] }

        // Group tiny tail items so the canvas stays responsive and legible.
        let area = Double(bounds.width * bounds.height)
        let minByteThreshold = total * (20.0 / max(area, 1.0))

        var visible: [DiskNode] = []
        var grouped: [DiskNode] = []
        for node in positive {
            if visible.count < maxVisibleTiles && Double(node.sizeBytes) >= minByteThreshold {
                visible.append(node)
            } else {
                grouped.append(node)
            }
        }
        if visible.isEmpty {
            visible = Array(positive.prefix(maxVisibleTiles))
            grouped = Array(positive.dropFirst(maxVisibleTiles))
        } else if grouped.count == 1 {
            visible.append(grouped[0])
            grouped = []
        } else if !grouped.isEmpty {
            let groupedSize = grouped.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let groupedFiles = grouped.reduce(Int64(0)) { $0 + $1.fileCount }
            let bundle = DiskNode(
                id: "__grouped_\(grouped.first?.id ?? "tail")__",
                name: "Smaller items",
                displayName: "Smaller items (\(grouped.count))",
                fullPath: "",
                shortPath: "\(grouped.count) items",
                sizeBytes: groupedSize,
                fileCount: groupedFiles,
                errorCount: 0,
                isDirectory: true,
                isSynthetic: true,
                paletteIndex: 9,
                children: grouped
            )
            visible.append(bundle)
        }

        let weighted = visible.enumerated().map { WeightedItem(index: $0.offset, weight: Double($0.element.sizeBytes)) }
        let rects = squarify(items: weighted, in: bounds)
        let assignedColors = assignNonCollidingColors(nodes: visible, rects: rects)

        return rects.enumerated().map { offset, lr in
            let node = visible[lr.index]
            let colorIdx = assignedColors[offset]
            var subTiles: [TreemapSubTile] = []
            if includeSubTiles && lr.rect.width > 34 && lr.rect.height > 26 && node.children.count >= 2 {
                // Skip single-child pass-through chains so sub-tiles show meaningful structure.
                var subSource = node.children
                var hops = 0
                while let first = subSource.first,
                      !first.children.isEmpty,
                      Double(first.sizeBytes) > Double(node.sizeBytes) * 0.92,
                      hops < 8 {
                    subSource = (first.children + Array(subSource.dropFirst())).sorted { $0.sizeBytes > $1.sizeBytes }
                    hops += 1
                }
                let insetRect = lr.rect.insetBy(dx: 3, dy: 3)
                if insetRect.width > 20 && insetRect.height > 16 {
                    let topSubs = Array(subSource.filter { $0.sizeBytes > 0 }.prefix(24))
                    let subWeighted = topSubs.enumerated().map { WeightedItem(index: $0.offset, weight: Double($0.element.sizeBytes)) }
                    let subRects = squarify(items: subWeighted, in: insetRect)
                    subTiles = subRects.enumerated().map { idx, sr in
                        TreemapSubTile(rect: sr.rect, shadeIndex: idx % 6)
                    }
                }
            }
            return TreemapTile(node: node, rect: lr.rect, colorIndex: colorIdx, subTiles: subTiles)
        }
    }

    /// Planar graph-coloring pass so touching tiles never collide onto the same hue.
    /// Synthetic rollup tiles keep index 9 (neutral gray); real tiles cycle across 9 vibrant hues (0...8).
    private static func assignNonCollidingColors(nodes: [DiskNode], rects: [LayoutRect]) -> [Int] {
        let count = rects.count
        var colors = Array(repeating: 0, count: count)
        var usageCounts = Array(repeating: 0, count: 9)

        // Precompute adjacency (sharing an edge of at least 4pt)
        let expanded = rects.map { $0.rect.insetBy(dx: -2.5, dy: -2.5) }
        var neighbors = Array(repeating: [Int](), count: count)
        for i in 0..<count {
            for j in (i + 1)..<count {
                let inter = expanded[i].intersection(expanded[j])
                if !inter.isNull && (inter.width > 4 || inter.height > 4) {
                    neighbors[i].append(j)
                    neighbors[j].append(i)
                }
            }
        }

        // Color largest tiles first (rects are already roughly descending by size)
        var assigned = Array(repeating: false, count: count)
        for i in 0..<count {
            let node = nodes[rects[i].index]
            if node.isSynthetic || node.paletteIndex == 9 {
                colors[i] = 9
                assigned[i] = true
                continue
            }

            var forbidden = Set<Int>()
            for n in neighbors[i] where assigned[n] {
                forbidden.insert(colors[n])
            }

            let preferred = abs(node.paletteIndex) % 9
            // Pick among available hues, preferring the least-used hue (with a gentle nod to preferred on ties)
            let candidates = (0..<9).filter { !forbidden.contains($0) }
            let chosen: Int
            if !candidates.isEmpty {
                chosen = candidates.min { a, b in
                    if usageCounts[a] != usageCounts[b] {
                        return usageCounts[a] < usageCounts[b]
                    }
                    let distA = (a - preferred + 9) % 9
                    let distB = (b - preferred + 9) % 9
                    return distA < distB
                } ?? preferred
            } else {
                chosen = preferred
            }

            colors[i] = chosen
            usageCounts[chosen] += 1
            assigned[i] = true
        }

        return colors
    }

    /// Core squarified treemap algorithm operating on pre-sorted positive weights.
    public static func squarify(items: [WeightedItem], in bounds: CGRect) -> [LayoutRect] {
        let sorted = items.filter { $0.weight > 0 }.sorted { $0.weight > $1.weight }
        guard !sorted.isEmpty, bounds.width > 0, bounds.height > 0 else { return [] }

        let totalWeight = sorted.reduce(0.0) { $0 + $1.weight }
        let totalArea = Double(bounds.width * bounds.height)
        guard totalWeight > 0, totalArea > 0 else { return [] }

        // Normalize weights to pixel areas so sum(areas) == totalArea.
        let scale = totalArea / totalWeight
        let remaining = sorted.map { (index: $0.index, area: $0.weight * scale) }
        var rect = bounds
        var output: [LayoutRect] = []
        output.reserveCapacity(sorted.count)

        var cursor = 0
        while cursor < remaining.count && rect.width > 0.001 && rect.height > 0.001 {
            let shortSide = Double(min(rect.width, rect.height))
            var row: [(index: Int, area: Double)] = [remaining[cursor]]
            var rowSum = remaining[cursor].area
            cursor += 1

            while cursor < remaining.count {
                let candidate = remaining[cursor]
                let currentWorst = worstAspectRatio(row: row, rowSum: rowSum, side: shortSide)
                let nextWorst = worstAspectRatio(row: row + [candidate], rowSum: rowSum + candidate.area, side: shortSide)
                if nextWorst <= currentWorst {
                    row.append(candidate)
                    rowSum += candidate.area
                    cursor += 1
                } else {
                    break
                }
            }

            // Lay out `row` along the shorter edge of `rect`
            if rect.width >= rect.height {
                let stripWidth = min(CGFloat(rowSum / Double(rect.height)), rect.width)
                var y = rect.minY
                for (idx, item) in row.enumerated() {
                    let h: CGFloat = (idx == row.count - 1)
                        ? max(rect.maxY - y, 0)
                        : min(CGFloat(item.area / max(Double(stripWidth), 0.0001)), max(rect.maxY - y, 0))
                    output.append(LayoutRect(index: item.index, rect: CGRect(x: rect.minX, y: y, width: stripWidth, height: h)))
                    y += h
                }
                rect = CGRect(x: rect.minX + stripWidth, y: rect.minY, width: max(rect.width - stripWidth, 0), height: rect.height)
            } else {
                let stripHeight = min(CGFloat(rowSum / Double(rect.width)), rect.height)
                var x = rect.minX
                for (idx, item) in row.enumerated() {
                    let w: CGFloat = (idx == row.count - 1)
                        ? max(rect.maxX - x, 0)
                        : min(CGFloat(item.area / max(Double(stripHeight), 0.0001)), max(rect.maxX - x, 0))
                    output.append(LayoutRect(index: item.index, rect: CGRect(x: x, y: rect.minY, width: w, height: stripHeight)))
                    x += w
                }
                rect = CGRect(x: rect.minX, y: rect.minY + stripHeight, width: rect.width, height: max(rect.height - stripHeight, 0))
            }
        }

        return output
    }

    private static func worstAspectRatio(row: [(index: Int, area: Double)], rowSum: Double, side: Double) -> Double {
        guard side > 0, rowSum > 0 else { return .infinity }
        var minArea = Double.infinity
        var maxArea = 0.0
        for item in row {
            if item.area < minArea { minArea = item.area }
            if item.area > maxArea { maxArea = item.area }
        }
        guard minArea > 0 else { return .infinity }
        let s2 = side * side
        let sum2 = rowSum * rowSum
        return max((s2 * maxArea) / sum2, sum2 / (s2 * minArea))
    }
}
