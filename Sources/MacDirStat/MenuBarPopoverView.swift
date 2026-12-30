import AppKit
import MacDirStatCore
import SwiftUI

struct MenuBarLabelView: View {
    @Environment(AppState.self) private var state
    @AppStorage("macdirstat.showTextInMenuBar") private var showTextInMenuBar: Bool = true
    @AppStorage("macdirstat.lowSpaceThresholdGB") private var lowSpaceThresholdGB: Double = 50

    private var isLow: Bool {
        state.volume.availableGigabytes < lowSpaceThresholdGB
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isLow ? "externaldrive.badge.exclamationmark" : "internaldrive")
            if showTextInMenuBar {
                Text(ByteFormat.compactMenuBar(state.volume.availableBytes))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("MacDirStat: \(ByteFormat.string(state.volume.availableBytes)) free")
    }
}

struct MenuBarPopoverView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @AppStorage("macdirstat.lowSpaceThresholdGB") private var lowSpaceThresholdGB: Double = 50

    @State private var hoveredRowID: String?

    private var isLow: Bool {
        state.volume.availableGigabytes < lowSpaceThresholdGB
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + segmented capacity bar
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label(state.volume.volumeName, systemImage: isLow ? "externaldrive.badge.exclamationmark" : "internaldrive")
                        .font(.headline)
                        .foregroundStyle(isLow ? Color.orange : Color.primary)
                    Spacer()
                    Text("\(ByteFormat.string(state.volume.availableBytes)) free")
                        .font(.callout.weight(.bold).monospacedDigit())
                        .foregroundStyle(isLow ? Color.orange : Color.primary)
                }

                miniSegmentedBar

                HStack {
                    Text("\(ByteFormat.string(state.volume.usedBytes)) used of \(ByteFormat.string(state.volume.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f%%", state.volume.usedPercent))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Top storage consumers with live hover pills & mini bars
            if let top = state.tree?.overview.children.prefix(6), !top.isEmpty {
                let maxSize = max(Double(top.first?.sizeBytes ?? 1), 1.0)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Largest locations")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let scannedAt = state.tree?.snapshot.scannedAt {
                            Text(scannedAt.formatted(.relative(presentation: .named)))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.bottom, 2)

                    ForEach(Array(top)) { node in
                        let isHovered = (hoveredRowID == node.id)
                        Button {
                            openMainWindow()
                            state.sidebarSelection = .overview
                            state.navigateTo(node, recordHistory: false)
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(AppState.tileColor(for: node.paletteIndex))
                                    .frame(width: 9, height: 9)
                                    .accessibilityHidden(true)

                                Text(node.displayName)
                                    .font(.callout)
                                    .lineLimit(1)

                                Spacer(minLength: 6)

                                // Subtle relative size capsule
                                Capsule()
                                    .fill(AppState.tileColor(for: node.paletteIndex).opacity(0.65))
                                    .frame(width: max(CGFloat(Double(node.sizeBytes) / maxSize) * 34, 4), height: 4)
                                    .accessibilityHidden(true)

                                Text(ByteFormat.string(node.sizeBytes))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 56, alignment: .trailing)
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 7)
                            .background(
                                isHovered ? Color.primary.opacity(0.08) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 28)
                        .onHover { inside in
                            hoveredRowID = inside ? node.id : (hoveredRowID == node.id ? nil : hoveredRowID)
                        }
                    }
                }
                Divider()
            }

            if state.isScanning, let p = state.scanProgress {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning \(p.entriesVisited.formatted()) items…")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop") { state.cancelScan() }
                        .controlSize(.small)
                }
                Divider()
            }

            // Quick actions
            VStack(spacing: 6) {
                Button {
                    openMainWindow()
                } label: {
                    Label("Open MacDirStat", systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                HStack(spacing: 8) {
                    Button {
                        openMainWindow()
                        state.startScan()
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(state.isScanning)

                    if CleanupRunner.isAvailable {
                        Button {
                            openMainWindow()
                            state.showingCleanupSheet = true
                        } label: {
                            Label("Clean up…", systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }

            Divider()

            HStack {
                SettingsLink {
                    Text("Settings…")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
                Button("Quit MacDirStat") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .padding(14)
        .frame(width: 324)
    }

    @ViewBuilder
    private var miniSegmentedBar: some View {
        let total = max(Double(state.volume.totalBytes), 1.0)
        let top = Array((state.tree?.overview.children ?? []).prefix(5))
        let topSum = top.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let otherUsed = max(state.volume.usedBytes - topSum, 0)

        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 1) {
                ForEach(top) { node in
                    let frac = max(Double(node.sizeBytes) / total, 0)
                    let segW = max(CGFloat(frac) * w, frac > 0.01 ? 3 : 0)
                    if segW > 0 {
                        Rectangle()
                            .fill(AppState.tileColor(for: node.paletteIndex))
                            .frame(width: segW)
                    }
                }
                if otherUsed > 0 {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.4))
                        .frame(width: max(CGFloat(Double(otherUsed) / total) * w, 2))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(nsColor: .quaternaryLabelColor).opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .frame(height: 8)
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }
}
