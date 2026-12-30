import AppKit
import MacDirStatCore
import SwiftUI

/// Native SwiftUI Canvas squarified treemap with cushion shading, cursor-tracking glass spotlight,
/// multi-mode colorization, nested mosaic sub-tiles, floating hover HUD, and live scan pill.
struct TreemapCanvasView: View {
    let parentNode: DiskNode
    let colorMode: TreemapColorMode
    let colorResolver: (DiskNode, Int64, Int?) -> Color
    let isScanning: Bool
    let scanProgress: ScanProgress?
    @Binding var selectedNodeID: DiskNode.ID?
    @Binding var hoveredNode: DiskNode?
    let onColorMapUpdated: ([String: Int]) -> Void
    let onDrillDown: (DiskNode) -> Void
    let onRevealInFinder: (DiskNode) -> Void
    let onQuickLook: (DiskNode) -> Void
    let onCopyPath: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void
    let onCancelScan: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lastClickID: String?
    @State private var lastClickTime: Date = .distantPast
    @State private var hoverPoint: CGPoint?
    @State private var cachedSize: CGSize = .zero
    @State private var cachedNodeID: String = ""
    @State private var cachedChildCount: Int = 0
    @State private var tiles: [TreemapTile] = []

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let activeTiles = computeTilesIfNeeded(bounds: bounds)
            let maxSiblingSize = activeTiles.map(\.node.sizeBytes).max() ?? 1

            ZStack(alignment: .topLeading) {
                // Sunken glass plate behind the mosaic
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(nsColor: .underPageBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                    )

                Canvas(opaque: false, rendersAsynchronously: false) { context, _ in
                    drawAllTiles(in: &context, activeTiles: activeTiles, maxSiblingSize: maxSiblingSize)
                }
                .padding(4)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    handleHover(phase, activeTiles: activeTiles)
                }
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleTap(at: value.location, activeTiles: activeTiles)
                        }
                )
                .contextMenu {
                    contextMenuContent(activeTiles: activeTiles)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Disk usage treemap for \(parentNode.displayName)")
                .accessibilityHint("Displays \(activeTiles.count) proportional storage blocks in \(colorMode.label) color mode. Use the table below for full keyboard navigation.")

                // Floating frosted-glass hover HUD pill
                if let hovered = hoveredNode, let pt = hoverPoint {
                    hoverHUD(for: hovered, maxSiblingSize: maxSiblingSize, near: pt, in: geo.size)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Non-blocking floating Liquid Glass live scan pill (bottom-center)
                if isScanning, let progress = scanProgress {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            liveScanPill(progress: progress)
                            Spacer()
                        }
                        .padding(.bottom, 14)
                    }
                }
            }
            .onAppear {
                recompute(bounds: insetBounds(geo.size))
            }
            .onChange(of: geo.size) { _, newSize in
                recompute(bounds: insetBounds(newSize))
            }
            .onChange(of: parentNode.id) { _, _ in
                recompute(bounds: insetBounds(geo.size))
            }
            .onChange(of: parentNode.children.count) { _, _ in
                recompute(bounds: insetBounds(geo.size))
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: parentNode.id)
        }
    }

    // MARK: - Canvas Drawing

    private func drawAllTiles(in context: inout GraphicsContext, activeTiles: [TreemapTile], maxSiblingSize: Int64) {
        let isDark = (colorScheme == .dark)
        let isHighContrast = (colorSchemeContrast == .increased)
        let gapColor = Color(nsColor: .underPageBackgroundColor)

        for tile in activeTiles {
            drawTile(
                tile,
                maxSiblingSize: maxSiblingSize,
                in: &context,
                isDark: isDark,
                isHighContrast: isHighContrast,
                gapColor: gapColor
            )
        }
    }

    private func drawTile(
        _ tile: TreemapTile,
        maxSiblingSize: Int64,
        in context: inout GraphicsContext,
        isDark: Bool,
        isHighContrast: Bool,
        gapColor: Color
    ) {
        let insetRect = tile.rect.insetBy(dx: 1.75, dy: 1.75)
        guard insetRect.width > 1.5, insetRect.height > 1.5 else { return }

        let isHovered = (hoveredNode?.id == tile.node.id)
        let isSelected = (selectedNodeID == tile.node.id)
        let isDimmed = (hoveredNode != nil && !isHovered && !isSelected)

        let cornerRadius: CGFloat = min(7, min(insetRect.width, insetRect.height) * 0.22)
        let path = Path(roundedRect: insetRect, cornerRadius: cornerRadius)
        let baseColor = colorResolver(tile.node, maxSiblingSize, tile.colorIndex)

        let topOpacity: Double = isSelected ? (isDark ? 0.94 : 0.96)
            : isHovered ? (isDark ? 0.90 : 0.94)
            : isDimmed ? (isDark ? 0.52 : 0.70)
            : (isDark ? 0.74 : 0.86)
        let bottomOpacity: Double = isSelected ? (isDark ? 0.78 : 0.86)
            : isHovered ? (isDark ? 0.74 : 0.82)
            : isDimmed ? (isDark ? 0.42 : 0.60)
            : (isDark ? 0.58 : 0.76)

        context.drawLayer { tileCtx in
            tileCtx.clip(to: path)
            tileCtx.fill(
                Path(insetRect),
                with: .linearGradient(
                    Gradient(colors: [baseColor.opacity(topOpacity), baseColor.opacity(bottomOpacity)]),
                    startPoint: CGPoint(x: insetRect.minX, y: insetRect.minY),
                    endPoint: CGPoint(x: insetRect.maxX, y: insetRect.maxY)
                )
            )

            // Tactile cursor-tracking glass spotlight inside the hovered tile
            if isHovered, !reduceMotion, let pt = hoverPoint {
                let localCenter = CGPoint(x: pt.x - 4, y: pt.y - 4)
                let radius = max(min(insetRect.width, insetRect.height) * 0.85, 70)
                tileCtx.fill(
                    Path(insetRect),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.24), Color.white.opacity(0.0)]),
                        center: localCenter,
                        startRadius: 2,
                        endRadius: radius
                    )
                )
            }

            // Soft top specular highlight
            let sheenH = min(insetRect.height * 0.45, 56)
            let sheenRect = CGRect(x: insetRect.minX, y: insetRect.minY, width: insetRect.width, height: sheenH)
            tileCtx.fill(
                Path(sheenRect),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(isHovered || isSelected ? 0.24 : 0.14), Color.white.opacity(0.0)]),
                    startPoint: CGPoint(x: insetRect.midX, y: insetRect.minY),
                    endPoint: CGPoint(x: insetRect.midX, y: insetRect.minY + sheenH)
                )
            )

            // Nested mosaic sub-tiles inside larger folder blocks
            drawSubTiles(for: tile, inside: insetRect, cornerRadius: cornerRadius, isDark: isDark, in: &tileCtx)

            // Subtle top scrim behind label for WCAG AA contrast
            if insetRect.width > 54 && insetRect.height > 24 {
                let scrimH = min(insetRect.height, insetRect.height > 42 ? 46 : 26)
                let scrimRect = CGRect(x: insetRect.minX, y: insetRect.minY, width: insetRect.width, height: scrimH)
                tileCtx.fill(
                    Path(scrimRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.black.opacity(isDark ? 0.26 : 0.30), Color.black.opacity(0.0)]),
                        startPoint: CGPoint(x: insetRect.midX, y: insetRect.minY),
                        endPoint: CGPoint(x: insetRect.midX, y: insetRect.minY + scrimH)
                    )
                )
            }

            tileCtx.stroke(path, with: .color(Color.white.opacity(isHovered || isSelected ? 0.40 : 0.16)), lineWidth: 1.0)
        }

        if isSelected {
            context.stroke(path, with: .color(Color(nsColor: .labelColor)), lineWidth: 2.2)
        } else if isHovered {
            context.stroke(path, with: .color(Color.white.opacity(0.92)), lineWidth: 1.6)
        } else if isHighContrast {
            context.stroke(path, with: .color(gapColor), lineWidth: 1.5)
        } else {
            context.stroke(path, with: .color(gapColor.opacity(0.65)), lineWidth: 0.75)
        }

        drawTileLabel(for: tile, inside: insetRect, isHovered: isHovered, in: &context)
    }

    private func drawSubTiles(
        for tile: TreemapTile,
        inside insetRect: CGRect,
        cornerRadius: CGFloat,
        isDark: Bool,
        in tileCtx: inout GraphicsContext
    ) {
        guard !tile.subTiles.isEmpty else { return }
        let labelReserve: CGFloat = insetRect.height > 54 ? 38 : (insetRect.height > 34 ? 22 : 0)
        let subClipRect = CGRect(
            x: insetRect.minX + 4,
            y: insetRect.minY + labelReserve + 3,
            width: max(insetRect.width - 8, 0),
            height: max(insetRect.height - labelReserve - 7, 0)
        )
        guard subClipRect.width > 18 && subClipRect.height > 14 else { return }

        tileCtx.drawLayer { subCtx in
            subCtx.clip(to: Path(roundedRect: subClipRect, cornerRadius: max(cornerRadius - 3, 2)))
            for sub in tile.subTiles {
                let sr = sub.rect.intersection(subClipRect).insetBy(dx: 0.9, dy: 0.9)
                guard sr.width > 2.5, sr.height > 2.5 else { continue }
                let subPath = Path(roundedRect: sr, cornerRadius: 2.5)
                let shade: Color = (sub.shadeIndex % 2 == 0)
                    ? Color.white.opacity(isDark ? 0.10 : 0.16)
                    : Color.black.opacity(isDark ? 0.20 : 0.11)
                subCtx.fill(subPath, with: .color(shade))
                subCtx.stroke(subPath, with: .color(Color.white.opacity(0.08)), lineWidth: 0.5)
            }
        }
    }

    private func drawTileLabel(
        for tile: TreemapTile,
        inside insetRect: CGRect,
        isHovered: Bool,
        in context: inout GraphicsContext
    ) {
        guard insetRect.width > 54 && insetRect.height > 24 else { return }
        let pad: CGFloat = insetRect.width > 96 ? 8 : 5
        let showChevron = isHovered && tile.node.canDrillDown && insetRect.width > 82
        let rightReserve: CGFloat = showChevron ? 16 : 0
        let maxTextW = max(insetRect.width - pad * 2 - rightReserve, 12)
        let titleSize: CGFloat = insetRect.width > 190 && insetRect.height > 96 ? 13.5 : (insetRect.width > 115 ? 12 : 11)

        let fittedTitle = Self.fitLabel(tile.node.displayName, maxWidth: maxTextW, fontSize: titleSize)
        let resolvedTitle = context.resolve(
            Text(fittedTitle)
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(Color.white)
        )

        context.drawLayer { textCtx in
            let clipRect = CGRect(x: insetRect.minX + pad, y: insetRect.minY + 3, width: maxTextW, height: insetRect.height - 6)
            textCtx.clip(to: Path(clipRect))
            textCtx.draw(resolvedTitle, at: CGPoint(x: insetRect.minX + pad, y: insetRect.minY + 6), anchor: .topLeading)

            if insetRect.height > 40 && insetRect.width > 64 {
                let sharePct = parentNode.sizeBytes > 0
                    ? (Double(tile.node.sizeBytes) / Double(parentNode.sizeBytes)) * 100.0
                    : 0
                let sizeLabel = insetRect.width > 155
                    ? "\(ByteFormat.string(tile.node.sizeBytes)) · \(String(format: "%.1f%%", sharePct))"
                    : ByteFormat.string(tile.node.sizeBytes)
                let resolvedSize = textCtx.resolve(
                    Text(sizeLabel)
                        .font(.system(size: max(titleSize - 1.5, 10), weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.90))
                )
                textCtx.draw(resolvedSize, at: CGPoint(x: insetRect.minX + pad, y: insetRect.minY + 6 + titleSize + 3), anchor: .topLeading)
            }
        }

        if showChevron {
            let chev = context.resolve(
                Text(Image(systemName: "chevron.right.circle.fill"))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.90))
            )
            context.draw(chev, at: CGPoint(x: insetRect.maxX - 7, y: insetRect.minY + 7), anchor: .topTrailing)
        }
    }

    // MARK: - Pointer & Overlays

    private func handleHover(_ phase: HoverPhase, activeTiles: [TreemapTile]) {
        switch phase {
        case .active(let location):
            hoverPoint = location
            let adjusted = CGPoint(x: location.x - 4, y: location.y - 4)
            let hit = hitTest(adjusted, in: activeTiles)?.node
            if hoveredNode?.id != hit?.id {
                hoveredNode = hit
            }
        case .ended:
            hoverPoint = nil
            hoveredNode = nil
        }
    }

    private func handleTap(at location: CGPoint, activeTiles: [TreemapTile]) {
        let adjusted = CGPoint(x: location.x - 4, y: location.y - 4)
        guard let hit = hitTest(adjusted, in: activeTiles) else { return }
        let now = Date()
        let isDoubleClick = (lastClickID == hit.node.id) && (now.timeIntervalSince(lastClickTime) < 0.35)
        lastClickID = hit.node.id
        lastClickTime = now

        if isDoubleClick && hit.node.canDrillDown {
            onDrillDown(hit.node)
        } else {
            selectedNodeID = hit.node.id
        }
    }

    @ViewBuilder
    private func contextMenuContent(activeTiles: [TreemapTile]) -> some View {
        let fallbackNode = activeTiles.first(where: { $0.node.id == selectedNodeID })?.node
        if let target = hoveredNode ?? fallbackNode {
            if target.canDrillDown {
                Button("Open Folder") { onDrillDown(target) }
            }
            if target.hasRealDiskPath {
                Button("Quick Look") { onQuickLook(target) }
                Button("Reveal in Finder") { onRevealInFinder(target) }
                Button("Copy Path") { onCopyPath(target) }
                Divider()
                Button("Move to Trash…", role: .destructive) { onRequestTrash(target) }
            }
        } else {
            Text("Click a block to inspect")
        }
    }

    @ViewBuilder
    private func hoverHUD(for node: DiskNode, maxSiblingSize: Int64, near point: CGPoint, in containerSize: CGSize) -> some View {
        let share = parentNode.sizeBytes > 0 ? (Double(node.sizeBytes) / Double(parentNode.sizeBytes)) * 100.0 : 0
        let hudW: CGFloat = 264
        let hudH: CGFloat = colorMode == .byCategory ? 68 : 54
        let rawX = point.x + 16
        let rawY = point.y + 18
        let x = (rawX + hudW > containerSize.width - 12) ? max(12, point.x - hudW - 14) : max(12, rawX)
        let y = (rawY + hudH > containerSize.height - 12) ? max(12, point.y - hudH - 14) : max(12, rawY)

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(colorResolver(node, maxSiblingSize, nil))
                    .frame(width: 9, height: 9)
                Text(node.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(ByteFormat.string(node.sizeBytes))
                    .font(.caption.weight(.bold).monospacedDigit())
            }
            HStack(spacing: 6) {
                Text(node.shortPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(String(format: "%.1f%%", share))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if colorMode == .byCategory {
                Text(StorageCategory.classify(node: node).label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: hudW)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.75), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        .offset(x: x, y: y)
    }

    @ViewBuilder
    private func liveScanPill(progress: ScanProgress) -> some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 1) {
                Text("Scanning \(progress.entriesVisited.formatted()) items · \(ByteFormat.string(progress.bytesCounted))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                Text(progress.currentPath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 260, alignment: .leading)
            }
            Button("Stop") {
                onCancelScan()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.75), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.20), radius: 12, y: 4)
    }

    // MARK: - Layout Helpers

    private func insetBounds(_ size: CGSize) -> CGRect {
        CGRect(x: 0, y: 0, width: max(size.width - 8, 0), height: max(size.height - 8, 0))
    }

    private func computeTilesIfNeeded(bounds: CGRect) -> [TreemapTile] {
        let inner = insetBounds(bounds.size)
        if cachedSize == inner.size && cachedNodeID == parentNode.id && cachedChildCount == parentNode.children.count {
            return tiles
        }
        return SquarifiedTreemap.layout(children: parentNode.children, in: inner)
    }

    private func recompute(bounds: CGRect) {
        cachedSize = bounds.size
        cachedNodeID = parentNode.id
        cachedChildCount = parentNode.children.count
        let computed = SquarifiedTreemap.layout(children: parentNode.children, in: bounds)
        tiles = computed
        var map: [String: Int] = [:]
        map.reserveCapacity(computed.count)
        for t in computed {
            map[t.node.id] = t.colorIndex
        }
        onColorMapUpdated(map)
    }

    private func hitTest(_ point: CGPoint, in tiles: [TreemapTile]) -> TreemapTile? {
        tiles.first(where: { $0.rect.contains(point) })
    }

    private static func fitLabel(_ text: String, maxWidth: CGFloat, fontSize: CGFloat) -> String {
        let avgCharW = fontSize * 0.56
        let maxChars = max(Int(floor(maxWidth / avgCharW)), 3)
        if text.count <= maxChars { return text }
        let cut = max(maxChars - 1, 2)
        return String(text.prefix(cut)) + "…"
    }
}
