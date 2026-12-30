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

    private var isLow: Bool {
        state.volume.availableGigabytes < lowSpaceThresholdGB
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + live capacity
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(state.volume.volumeName, systemImage: isLow ? "externaldrive.badge.exclamationmark" : "internaldrive")
                        .font(.headline)
                        .foregroundStyle(isLow ? Color.orange : Color.primary)
                    Spacer()
                    Text("\(ByteFormat.string(state.volume.availableBytes)) free")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isLow ? Color.orange : Color.primary)
                }

                ProgressView(value: state.volume.usedFraction)
                    .tint(isLow ? .orange : .accentColor)

                HStack {
                    Text("\(ByteFormat.string(state.volume.usedBytes)) used of \(ByteFormat.string(state.volume.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f%%", state.volume.usedPercent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Top storage consumers from last scan
            if let top = state.tree?.overview.children.prefix(6), !top.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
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

                    ForEach(Array(top)) { node in
                        Button {
                            openMainWindow()
                            state.sidebarSelection = .overview
                            state.navigateTo(node, recordHistory: false)
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(AppState.tileColor(for: node.paletteIndex))
                                    .frame(width: 8, height: 8)
                                    .accessibilityHidden(true)
                                Text(node.displayName)
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteFormat.string(node.sizeBytes))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 28)
                    }
                }
                Divider()
            }

            // Scan progress if running
            if state.isScanning, let p = state.scanProgress {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning \(p.entriesVisited.formatted()) items…")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop") {
                        state.cancelScan()
                    }
                    .controlSize(.small)
                }
                Divider()
            }

            // Quick actions
            VStack(spacing: 4) {
                Button {
                    openMainWindow()
                } label: {
                    Label("Open MacDirStat", systemImage: "macwindow")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .controlSize(.regular)

                HStack(spacing: 8) {
                    Button {
                        openMainWindow()
                        state.startScan()
                    } label: {
                        Label("Rescan Drive", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(state.isScanning)

                    if CleanupRunner.isAvailable {
                        Button {
                            openMainWindow()
                            state.showingCleanupSheet = true
                        } label: {
                            Label("Clean Up…", systemImage: "sparkles")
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
        .frame(width: 310)
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }
}
