import MacDirStatCore
import SwiftUI

/// Apple System Settings–inspired segmented capacity bar showing top storage categories + free space.
struct StorageBreakdownBar: View {
    let volume: VolumeMetrics
    let overviewChildren: [DiskNode]
    let hoveredNode: DiskNode?
    let colorResolver: (DiskNode) -> Color
    let onSelectNode: (DiskNode) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var topSegments: [DiskNode] {
        Array(overviewChildren.prefix(6))
    }

    var body: some View {
        let total = max(Double(volume.totalBytes), 1.0)
        let topSum = topSegments.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let otherUsed = max(volume.usedBytes - topSum, 0)

        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { geo in
                let w = geo.size.width
                HStack(spacing: 1.5) {
                    ForEach(topSegments) { node in
                        let frac = max(Double(node.sizeBytes) / total, 0)
                        let segW = max(CGFloat(frac) * w, frac > 0.004 ? 4 : 0)
                        if segW > 0 {
                            let isHighlighted = (hoveredNode?.id == node.id)
                            Rectangle()
                                .fill(colorResolver(node).opacity(isHighlighted ? 1.0 : 0.86))
                                .frame(width: segW)
                                .help("\(node.displayName) — \(ByteFormat.string(node.sizeBytes))")
                                .onTapGesture {
                                    onSelectNode(node)
                                }
                        }
                    }

                    if otherUsed > 0 {
                        let frac = Double(otherUsed) / total
                        let segW = max(CGFloat(frac) * w, 3)
                        Rectangle()
                            .fill(Color.secondary.opacity(0.38))
                            .frame(width: segW)
                            .help("Other data & system — \(ByteFormat.string(otherUsed))")
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Color(nsColor: .quaternaryLabelColor).opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.75)
                )
            }
            .frame(height: 11)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Storage breakdown")
            .accessibilityValue("\(ByteFormat.string(volume.availableBytes)) available of \(ByteFormat.string(volume.totalBytes))")

            HStack(spacing: 14) {
                ForEach(topSegments.prefix(5)) { node in
                    Button {
                        onSelectNode(node)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(colorResolver(node))
                                .frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            Text(node.displayName)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(ByteFormat.string(node.sizeBytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 20)
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
                        .background(Circle().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.45)))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text("Available")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(volume.availableBytes))
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredNode?.id)
    }
}

/// Compact circular storage gauge + optional delta badge for the top of the macOS sidebar.
struct SidebarCapacityCard: View {
    let volume: VolumeMetrics
    let isLowSpace: Bool
    let freeDeltaBytes: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: CGFloat(volume.usedFraction))
                        .stroke(
                            isLowSpace ? Color.orange : Color.accentColor,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    Text(String(format: "%.0f%%", volume.usedPercent))
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(isLowSpace ? Color.orange : Color.primary)
                }
                .frame(width: 40, height: 40)
                .accessibilityLabel("Disk usage")
                .accessibilityValue("\(Int(volume.usedPercent)) percent used")

                VStack(alignment: .leading, spacing: 2) {
                    Text(volume.volumeName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(ByteFormat.string(volume.availableBytes)) free")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isLowSpace ? Color.orange : Color.primary)
                    Text("of \(ByteFormat.string(volume.totalBytes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            if let delta = freeDeltaBytes {
                let gained = delta > 0
                HStack(spacing: 4) {
                    Image(systemName: gained ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text(gained ? "+\(ByteFormat.string(delta)) freed since scan" : "\(ByteFormat.string(delta)) since scan")
                        .font(.caption2.weight(.medium).monospacedDigit())
                }
                .foregroundStyle(gained ? Color.green : Color.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((gained ? Color.green : Color.orange).opacity(0.12), in: Capsule())
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }
}
