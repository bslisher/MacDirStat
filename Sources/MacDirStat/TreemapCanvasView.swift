import AppKit
import MacDirStatCore
import SwiftUI

/// Native SwiftUI Canvas squarified treemap with hover, selection, drill-down, and context menus.
struct TreemapCanvasView: View {
    let parentNode: DiskNode
    @Binding var selectedNodeID: DiskNode.ID?
    @Binding var hoveredNode: DiskNode?
    let onDrillDown: (DiskNode) -> Void
    let onRevealInFinder: (DiskNode) -> Void
    let onCopyPath: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lastClickID: String?
    @State private var lastClickTime: Date = .distantPast
    @State private var cachedSize: CGSize = .zero
    @State private var cachedNodeID: String = ""
    @State private var cachedChildCount: Int = 0
    @State private var tiles: [TreemapTile] = []

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let activeTiles = computeTilesIfNeeded(bounds: bounds)

            ZStack(alignment: .topLeading) {
                Canvas(opaque: false, rendersAsynchronously: false) { context, _ in
                    let strokeColor = Color(nsColor: .windowBackgroundColor)
                    let isHighContrast = (colorSchemeContrast == .increased)

                    for tile in activeTiles {
                        let insetRect = tile.rect.insetBy(dx: 1.5, dy: 1.5)
                        guard insetRect.width > 1, insetRect.height > 1 else { continue }

                        let isHovered = (hoveredNode?.id == tile.node.id)
                        let isSelected = (selectedNodeID == tile.node.id)

                        let cornerRadius: CGFloat = min(6, min(insetRect.width, insetRect.height) * 0.25)
                        let path = Path(roundedRect: insetRect, cornerRadius: cornerRadius)

                        let baseColor = AppState.tileColor(for: tile.node.paletteIndex)
                        let fillOpacity: Double = {
                            if isSelected { return colorScheme == .dark ? 0.86 : 0.94 }
                            if isHovered { return colorScheme == .dark ? 0.78 : 0.88 }
                            return colorScheme == .dark ? 0.66 : 0.84
                        }()

                        context.fill(path, with: .color(baseColor.opacity(fillOpacity)))
                        // Subtle top darkening scrim so white labels always clear WCAG AA contrast in Light & Dark Mode
                        if insetRect.width > 48 && insetRect.height > 22 {
                            let scrimHeight = min(insetRect.height, insetRect.height > 38 ? 44 : 26)
                            let scrimRect = CGRect(x: insetRect.minX, y: insetRect.minY, width: insetRect.width, height: scrimHeight)
                            context.drawLayer { scrimCtx in
                                scrimCtx.clip(to: path)
                                scrimCtx.fill(
                                    Path(scrimRect),
                                    with: .linearGradient(
                                        Gradient(colors: [Color.black.opacity(0.32), Color.black.opacity(0.0)]),
                                        startPoint: CGPoint(x: scrimRect.midX, y: scrimRect.minY),
                                        endPoint: CGPoint(x: scrimRect.midX, y: scrimRect.maxY)
                                    )
                                )
                            }
                        }

                        // Subtle nested WinDirStat sub-tiles inside larger parent tiles
                        if !tile.subTiles.isEmpty {
                            let labelReserve: CGFloat = insetRect.height > 52 ? 34 : (insetRect.height > 32 ? 20 : 0)
                            let subClipRect = CGRect(
                                x: insetRect.minX + 2,
                                y: insetRect.minY + labelReserve + 2,
                                width: max(insetRect.width - 4, 0),
                                height: max(insetRect.height - labelReserve - 4, 0)
                            )
                            if subClipRect.width > 16 && subClipRect.height > 12 {
                                context.drawLayer { layerCtx in
                                    layerCtx.clip(to: Path(roundedRect: subClipRect, cornerRadius: max(cornerRadius - 2, 2)))
                                    for sub in tile.subTiles {
                                        let sr = sub.rect.intersection(subClipRect).insetBy(dx: 0.75, dy: 0.75)
                                        guard sr.width > 2, sr.height > 2 else { continue }
                                        let subPath = Path(roundedRect: sr, cornerRadius: 2)
                                        let shade: Color = (sub.shadeIndex % 2 == 0)
                                            ? Color.white.opacity(colorScheme == .dark ? 0.11 : 0.16)
                                            : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.10)
                                        layerCtx.fill(subPath, with: .color(shade))
                                    }
                                }
                            }
                        }

                        // Border / selection ring
                        if isSelected {
                            context.stroke(path, with: .color(Color(nsColor: .labelColor)), lineWidth: 2.2)
                        } else if isHovered {
                            context.stroke(path, with: .color(Color.white.opacity(0.85)), lineWidth: 1.5)
                        } else if isHighContrast {
                            context.stroke(path, with: .color(strokeColor), lineWidth: 1.5)
                        } else {
                            context.stroke(path, with: .color(strokeColor.opacity(0.7)), lineWidth: 1)
                        }

                        // Draw legible title + size on tiles large enough to hold text cleanly
                        if insetRect.width > 48 && insetRect.height > 22 {
                            let pad: CGFloat = insetRect.width > 90 ? 7 : 4
                            let maxTextW = insetRect.width - pad * 2
                            let titleFontSize: CGFloat = insetRect.width > 180 && insetRect.height > 90 ? 13 : (insetRect.width > 110 ? 12 : 11)

                            let titleText = Text(tile.node.displayName)
                                .font(.system(size: titleFontSize, weight: .semibold))
                                .foregroundStyle(Color.white)
                            let resolvedTitle = context.resolve(titleText)

                            context.drawLayer { textCtx in
                                textCtx.clip(to: Path(CGRect(x: insetRect.minX + pad, y: insetRect.minY + 3, width: maxTextW, height: insetRect.height - 6)))
                                textCtx.draw(resolvedTitle, at: CGPoint(x: insetRect.minX + pad, y: insetRect.minY + 5), anchor: .topLeading)

                                if insetRect.height > 38 && insetRect.width > 60 {
                                    let sizeText = Text(ByteFormat.string(tile.node.sizeBytes))
                                        .font(.system(size: max(titleFontSize - 1, 10), weight: .medium).monospacedDigit())
                                        .foregroundStyle(Color.white.opacity(0.88))
                                    let resolvedSize = textCtx.resolve(sizeText)
                                    textCtx.draw(resolvedSize, at: CGPoint(x: insetRect.minX + pad, y: insetRect.minY + 5 + titleFontSize + 3), anchor: .topLeading)
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = hitTest(location, in: activeTiles)?.node
                        if hoveredNode?.id != hit?.id {
                            hoveredNode = hit
                        }
                    case .ended:
                        hoveredNode = nil
                    }
                }
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            guard let hit = hitTest(value.location, in: activeTiles) else { return }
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
                )
                .contextMenu {
                    if let target = hoveredNode ?? activeTiles.first(where: { $0.node.id == selectedNodeID })?.node {
                        if target.canDrillDown {
                            Button("Open Folder") {
                                onDrillDown(target)
                            }
                        }
                        if target.hasRealDiskPath {
                            Button("Reveal in Finder") {
                                onRevealInFinder(target)
                            }
                            Button("Copy Path") {
                                onCopyPath(target)
                            }
                            Divider()
                            Button("Move to Trash…", role: .destructive) {
                                onRequestTrash(target)
                            }
                        }
                    } else {
                        Text("Click a tile to inspect")
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Disk usage treemap for \(parentNode.displayName)")
                .accessibilityHint("Displays \(activeTiles.count) proportional storage blocks. Use the table below for full keyboard navigation.")
            }
            .onAppear {
                recompute(bounds: bounds)
            }
            .onChange(of: geo.size) { _, newSize in
                recompute(bounds: CGRect(origin: .zero, size: newSize))
            }
            .onChange(of: parentNode.id) { _, _ in
                recompute(bounds: bounds)
            }
            .onChange(of: parentNode.children.count) { _, _ in
                recompute(bounds: bounds)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: parentNode.id)
        }
    }

    private func computeTilesIfNeeded(bounds: CGRect) -> [TreemapTile] {
        if cachedSize == bounds.size && cachedNodeID == parentNode.id && cachedChildCount == parentNode.children.count {
            return tiles
        }
        return SquarifiedTreemap.layout(children: parentNode.children, in: bounds)
    }

    private func recompute(bounds: CGRect) {
        cachedSize = bounds.size
        cachedNodeID = parentNode.id
        cachedChildCount = parentNode.children.count
        tiles = SquarifiedTreemap.layout(children: parentNode.children, in: bounds)
    }

    private func hitTest(_ point: CGPoint, in tiles: [TreemapTile]) -> TreemapTile? {
        tiles.first(where: { $0.rect.contains(point) })
    }
}
