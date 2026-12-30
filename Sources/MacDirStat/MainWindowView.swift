import MacDirStatCore
import SwiftUI

struct MainWindowView: View {
    @Environment(AppState.self) private var state
    @AppStorage("macdirstat.lowSpaceThresholdGB") private var lowSpaceThresholdGB: Double = 50

    @State private var sortOrder: [KeyPathComparator<NodeRow>] = [
        KeyPathComparator(\.sizeBytes, order: .reverse)
    ]

    struct NodeRow: Identifiable {
        let id: String
        let node: DiskNode
        let displayName: String
        let shortPath: String
        let sizeBytes: Int64
        let share: Double
        let fileCount: Int64
    }

    var body: some View {
        @Bindable var state = state

        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            detailContent
        }
        .searchable(text: $state.searchText, placement: .toolbar, prompt: "Filter folders or files")
        .toolbar(id: "main") {
            ToolbarItem(id: "back", placement: .navigation) {
                Button {
                    state.goBack()
                } label: {
                    Label("Back", systemImage: "chevron.backward")
                }
                .disabled(!state.canGoBack)
                .help("Go back (⌘[)")
            }

            ToolbarItem(id: "up", placement: .navigation) {
                Button {
                    state.goUp()
                } label: {
                    Label("Enclosing Folder", systemImage: "arrow.up")
                }
                .disabled(!state.canGoUp)
                .help("Go to enclosing folder (⌘↑)")
            }

            ToolbarItem(id: "reveal", placement: .automatic) {
                Button {
                    if let node = state.selectedNode ?? state.currentNode {
                        state.revealInFinder(node)
                    }
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .disabled(!(state.selectedNode?.hasRealDiskPath ?? state.currentNode?.hasRealDiskPath ?? false))
                .help("Reveal selected item in Finder (⌘⇧R)")
            }

            ToolbarItem(id: "cleanup", placement: .automatic) {
                Button {
                    state.showingCleanupSheet = true
                } label: {
                    Label("Clean Up…", systemImage: "sparkles")
                }
                .help("Preview and run automated disk cleanup (⌘⇧K)")
            }

            ToolbarItem(id: "rescan", placement: .primaryAction) {
                if state.isScanning {
                    Button {
                        state.cancelScan()
                    } label: {
                        Label("Stop Scan", systemImage: "xmark.circle")
                    }
                    .help("Stop current disk scan (⌘.)")
                } else {
                    Button {
                        state.startScan()
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
                    .help("Rescan internal drive (⌘R)")
                }
            }
        }
        .sheet(isPresented: $state.showingCleanupSheet) {
            CleanupSheetView()
                .environment(state)
        }
        .alert(
            "Move “\(state.pendingTrashNode?.displayName ?? "")” to Trash?",
            isPresented: Binding(
                get: { state.pendingTrashNode != nil },
                set: { if !$0 { state.pendingTrashNode = nil } }
            )
        ) {
            Button("Move to Trash", role: .destructive) {
                state.executeMoveToTrash()
            }
            Button("Cancel", role: .cancel) {
                state.pendingTrashNode = nil
            }
        } message: {
            if let node = state.pendingTrashNode {
                Text("\(node.shortPath) (\(ByteFormat.string(node.sizeBytes))). You can restore it from Trash if needed.")
            }
        }
        .alert(
            "Unable to Move to Trash",
            isPresented: Binding(
                get: { state.trashError != nil },
                set: { if !$0 { state.trashError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { state.trashError = nil }
        } message: {
            Text(state.trashError ?? "")
        }
        .navigationTitle(state.activeDisplayNode?.displayName ?? state.volume.volumeName)
        .navigationSubtitle(subtitleText)
    }

    private var subtitleText: String {
        let freeStr = ByteFormat.string(state.volume.availableBytes)
        let totalStr = ByteFormat.string(state.volume.totalBytes)
        return "\(freeStr) free of \(totalStr)"
    }

    private var isLowSpace: Bool {
        state.volume.availableGigabytes < lowSpaceThresholdGB
    }

    @ViewBuilder
    private var sidebarContent: some View {
        @Bindable var state = state

        List(selection: $state.sidebarSelection) {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: isLowSpace ? "externaldrive.badge.exclamationmark" : "internaldrive")
                            .foregroundStyle(isLowSpace ? Color.orange : Color.accentColor)
                            .accessibilityHidden(true)
                        Text(state.volume.volumeName)
                            .font(.headline)
                        Spacer()
                        Text(String(format: "%.0f%%", state.volume.usedPercent))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    ProgressView(value: state.volume.usedFraction)
                        .tint(isLowSpace ? .orange : .accentColor)
                        .accessibilityLabel("Disk capacity used")
                        .accessibilityValue("\(Int(state.volume.usedPercent)) percent")

                    HStack {
                        Text("\(ByteFormat.string(state.volume.availableBytes)) free")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(isLowSpace ? Color.orange : Color.primary)
                        Spacer()
                        Text("of \(ByteFormat.string(state.volume.totalBytes))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Views") {
                Label("Overview", systemImage: "square.grid.2x2")
                    .tag(SidebarSection.overview)
                Label("All Folders", systemImage: "folder")
                    .tag(SidebarSection.allFolders)
                Label("Largest Files", systemImage: "doc.text.magnifyingglass")
                    .tag(SidebarSection.largestFiles)
            }

            if let shortcuts = state.tree?.smartShortcuts, !shortcuts.isEmpty {
                Section("Quick Jumps") {
                    ForEach(shortcuts) { node in
                        HStack {
                            Label(node.displayName, systemImage: iconName(for: node))
                                .lineLimit(1)
                            Spacer()
                            Text(ByteFormat.string(node.sizeBytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .tag(SidebarSection.shortcut(node.shortPath))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: state.sidebarSelection) { _, newValue in
            state.applySidebarSelection(newValue)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let activeNode = state.activeDisplayNode {
            VStack(spacing: 0) {
                headerStrip(for: activeNode)
                Divider()

                VSplitView {
                    TreemapCanvasView(
                        parentNode: activeNode,
                        selectedNodeID: Bindable(state).selectedNodeID,
                        hoveredNode: Bindable(state).hoveredNode,
                        onDrillDown: { state.navigateTo($0) },
                        onRevealInFinder: { state.revealInFinder($0) },
                        onCopyPath: { state.copyPath($0) },
                        onRequestTrash: { state.confirmMoveToTrash($0) }
                    )
                    .padding(10)
                    .frame(minHeight: 210, idealHeight: 360)

                    tableSection(for: activeNode)
                        .frame(minHeight: 160, idealHeight: 250)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        } else if state.isScanning {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text("Scanning \(state.volume.volumeName)…")
                    .font(.title3.weight(.medium))
                if let p = state.scanProgress {
                    Text("\(p.entriesVisited.formatted()) items · \(ByteFormat.string(p.bytesCounted))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(p.currentPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 460)
                }
                Button("Stop Scan") {
                    state.cancelScan()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("No Disk Scan Yet", systemImage: "internaldrive")
            } description: {
                Text("Scan your internal drive to map storage by folder, Xcode simulators, and developer caches.")
            } actions: {
                Button("Scan Drive") {
                    state.startScan()
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func headerStrip(for activeNode: DiskNode) -> some View {
        HStack(spacing: 12) {
            // Breadcrumbs
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    let crumbs = breadcrumbs(for: activeNode)
                    ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        Button {
                            if crumb.id != activeNode.id {
                                state.navigateTo(crumb)
                            }
                        } label: {
                            Text(crumb.displayName)
                                .font(.callout.weight(crumb.id == activeNode.id ? .semibold : .regular))
                                .foregroundStyle(crumb.id == activeNode.id ? Color.primary : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 28)
                    }
                }
            }

            Spacer()

            if state.isScanning, let p = state.scanProgress {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning \(p.entriesVisited.formatted()) items…")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else if let hovered = state.hoveredNode {
                HStack(spacing: 6) {
                    Circle()
                        .fill(AppState.tileColor(for: hovered.paletteIndex))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(hovered.shortPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 320, alignment: .trailing)
                    Text(ByteFormat.string(hovered.sizeBytes))
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
            } else if let snap = state.tree?.snapshot {
                Text("\(ByteFormat.string(activeNode.sizeBytes)) · Scanned \(snap.scannedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func tableSection(for activeNode: DiskNode) -> some View {
        @Bindable var state = state
        let denom = max(Double(activeNode.sizeBytes), 1.0)
        let rows: [NodeRow] = activeNode.children.map { child in
            NodeRow(
                id: child.id,
                node: child,
                displayName: child.displayName,
                shortPath: child.shortPath,
                sizeBytes: child.sizeBytes,
                share: Double(child.sizeBytes) / denom,
                fileCount: child.fileCount
            )
        }.sorted(using: sortOrder)

        Table(rows, selection: $state.selectedNodeID, sortOrder: $sortOrder) {
            TableColumn("Location", value: \.displayName) { row in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(AppState.tileColor(for: row.node.paletteIndex))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    Image(systemName: row.node.isDirectory ? "folder.fill" : "doc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.displayName)
                            .lineLimit(1)
                        if row.shortPath != row.displayName && !row.shortPath.isEmpty {
                            Text(row.shortPath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if row.node.canDrillDown {
                        state.navigateTo(row.node)
                    } else if row.node.hasRealDiskPath {
                        state.revealInFinder(row.node)
                    }
                }
            }
            .width(min: 220, ideal: 360)

            TableColumn("On Disk", value: \.sizeBytes) { row in
                Text(ByteFormat.string(row.sizeBytes))
                    .font(.body.monospacedDigit())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 100, max: 130)

            TableColumn("Share", value: \.share) { row in
                HStack(spacing: 6) {
                    ProgressView(value: min(max(row.share, 0), 1))
                        .tint(AppState.tileColor(for: row.node.paletteIndex))
                        .frame(width: 48)
                        .accessibilityHidden(true)
                    Text(String(format: "%.1f%%", row.share * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .width(min: 100, ideal: 112, max: 130)

            TableColumn("Files", value: \.fileCount) { row in
                Text(row.node.isDirectory ? row.fileCount.formatted() : "1")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90, max: 120)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: NodeRow.ID.self) { ids in
            if let id = ids.first, let row = rows.first(where: { $0.id == id }) {
                if row.node.canDrillDown {
                    Button("Open Folder") {
                        state.navigateTo(row.node)
                    }
                }
                if row.node.hasRealDiskPath {
                    Button("Reveal in Finder") {
                        state.revealInFinder(row.node)
                    }
                    Button("Copy Path") {
                        state.copyPath(row.node)
                    }
                    Divider()
                    Button("Move to Trash…", role: .destructive) {
                        state.confirmMoveToTrash(row.node)
                    }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first, let row = rows.first(where: { $0.id == id }) {
                if row.node.canDrillDown {
                    state.navigateTo(row.node)
                } else if row.node.hasRealDiskPath {
                    state.revealInFinder(row.node)
                }
            }
        }
    }

    private func breadcrumbs(for node: DiskNode) -> [DiskNode] {
        guard let tree = state.tree else { return [node] }
        if node === tree.overview || node === tree.largestFiles || node.id.hasPrefix("__search_") {
            return [node]
        }
        var trail = node.breadcrumbs()
        if trail.first?.id != tree.overview.id && state.sidebarSelection == .overview {
            trail.insert(tree.overview, at: 0)
        }
        return trail
    }

    private func iconName(for node: DiskNode) -> String {
        switch node.shortPath {
        case "~/Library/Developer/CoreSimulator": return "iphone"
        case "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime": return "opticaldiscdrive"
        case "~/.t3/worktrees": return "arrow.triangle.branch"
        case "~/.t3/scratch": return "doc.on.clipboard"
        case "~/Library/Containers/com.docker.docker": return "shippingbox"
        case "~/.android": return "candybarphone"
        case "~/Library/Developer/Xcode": return "hammer"
        case "/Applications": return "app.badge"
        case "~/Development": return "chevron.left.forwardslash.chevron.right"
        case "~/.Trash": return "trash"
        default: return "folder"
        }
    }
}
