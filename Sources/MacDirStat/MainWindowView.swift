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
                .navigationSplitViewColumnWidth(min: 220, ideal: 246, max: 300)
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
                SidebarCapacityCard(
                    volume: state.volume,
                    isLowSpace: isLowSpace,
                    freeDeltaBytes: state.freeSpaceDeltaBytes
                )
            }

            Section("Views") {
                if state.isViewingInternalDrive {
                    Label("Overview", systemImage: "square.grid.2x2")
                        .tag(SidebarSection.overview)
                }
                Label(state.isViewingInternalDrive ? "All Folders" : "Scanned Folder", systemImage: "folder")
                    .tag(SidebarSection.allFolders)
                Label("Largest Files", systemImage: "doc.text.magnifyingglass")
                    .tag(SidebarSection.largestFiles)
            }

            Section("Locations") {
                Button {
                    state.switchBackToInternalDrive()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "internaldrive")
                            .foregroundStyle(state.isViewingInternalDrive ? Color.accentColor : Color.secondary)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                        Text("Macintosh HD")
                            .fontWeight(state.isViewingInternalDrive ? .semibold : .regular)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if !state.isViewingInternalDrive {
                            Text("Switch")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ForEach(state.externalVolumes, id: \.url) { item in
                    let isActive = (state.activeRootPath == item.url.path)
                    Button {
                        state.startScan(rootPath: item.url.path)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "externaldrive.fill")
                                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(item.metrics.volumeName)
                                .fontWeight(isActive ? .semibold : .regular)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(ByteFormat.compactMenuBar(item.metrics.availableBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isScanning)
                }

                Button {
                    state.chooseFolderToScan()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "folder.badge.plus")
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                        Text("Scan Folder…")
                            .foregroundStyle(Color.accentColor)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.isScanning)
            }

            if state.isViewingInternalDrive,
               let shortcuts = state.tree?.smartShortcuts.sorted(by: { $0.sizeBytes > $1.sizeBytes }), !shortcuts.isEmpty {
                let maxShortcut = shortcuts.first?.sizeBytes ?? 1
                Section("Quick Jumps") {
                    ForEach(shortcuts) { node in
                        HStack(spacing: 7) {
                            Image(systemName: iconName(for: node))
                                .font(.callout)
                                .foregroundStyle(state.color(for: node, maxSiblingSize: maxShortcut))
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(node.displayName)
                                .lineLimit(1)
                            Spacer(minLength: 4)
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
                VStack(spacing: 10) {
                    if let overview = state.tree?.overview {
                        let maxTop = overview.children.first?.sizeBytes ?? 1
                        StorageBreakdownBar(
                            volume: state.volume,
                            overviewChildren: overview.children,
                            hoveredNode: state.hoveredNode,
                            colorResolver: { state.color(for: $0, maxSiblingSize: maxTop) },
                            onSelectNode: { node in
                                state.navigateTo(node)
                            }
                        )
                    }

                    breadcrumbAndStatusStrip(for: activeNode)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

                Divider()

                VSplitView {
                    TreemapCanvasView(
                        parentNode: activeNode,
                        colorMode: state.colorMode,
                        colorResolver: { state.color(for: $0, maxSiblingSize: $1, explicitColorIndex: $2) },
                        isScanning: state.isScanning,
                        scanProgress: state.scanProgress,
                        selectedNodeID: Bindable(state).selectedNodeID,
                        hoveredNode: Bindable(state).hoveredNode,
                        onColorMapUpdated: { state.treemapColorOverrides = $0 },
                        onDrillDown: { state.navigateTo($0) },
                        onRevealInFinder: { state.revealInFinder($0) },
                        onQuickLook: { state.quickLook($0) },
                        onCopyPath: { state.copyPath($0) },
                        onRequestTrash: { state.confirmMoveToTrash($0) },
                        onCancelScan: { state.cancelScan() }
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 230, idealHeight: 390)

                    VStack(spacing: 0) {
                        if let selected = state.selectedNode {
                            let maxSib = activeNode.children.map(\.sizeBytes).max() ?? 1
                            selectionInspectorBar(for: selected, parentSize: activeNode.sizeBytes, maxSiblingSize: maxSib)
                            Divider()
                        }
                        tableSection(for: activeNode)
                    }
                    .frame(minHeight: 170, idealHeight: 260)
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
                Button("Stop scan") {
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
                Button("Scan drive") {
                    state.startScan()
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func breadcrumbAndStatusStrip(for activeNode: DiskNode) -> some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    let crumbs = breadcrumbs(for: activeNode)
                    ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        let isCurrent = (crumb.id == activeNode.id)
                        Button {
                            if !isCurrent {
                                state.navigateTo(crumb)
                            }
                        } label: {
                            Text(crumb.displayName)
                                .font(.callout.weight(isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    isCurrent ? Color.primary.opacity(0.07) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 28)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                if let snap = state.tree?.snapshot {
                    HStack(spacing: 5) {
                        Text(ByteFormat.string(activeNode.sizeBytes))
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("\(activeNode.fileCount.formatted()) files")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(snap.scannedAt.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }

                Picker("Color mode", selection: Bindable(state).colorMode) {
                    ForEach(TreemapColorMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 214)
                .help("Switch treemap color mode (⌘⇧M)")
            }
        }
    }

    @ViewBuilder
    private func selectionInspectorBar(for node: DiskNode, parentSize: Int64, maxSiblingSize: Int64) -> some View {
        let share = parentSize > 0 ? (Double(node.sizeBytes) / Double(parentSize)) * 100.0 : 0

        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3.5)
                .fill(state.color(for: node, maxSiblingSize: maxSiblingSize))
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(node.displayName)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text("\(ByteFormat.string(node.sizeBytes)) (\(String(format: "%.1f%%", share)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if !node.shortPath.isEmpty {
                    Text(node.shortPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if node.canDrillDown {
                    Button {
                        state.navigateTo(node)
                    } label: {
                        Label("Open", systemImage: "arrow.right.circle")
                    }
                    .controlSize(.small)
                }

                if state.isShowingFlatList, node.parent != nil {
                    Button {
                        state.jumpToEnclosingFolder(of: node)
                    } label: {
                        Label("Show in folder", systemImage: "folder.badge.questionmark")
                    }
                    .controlSize(.small)
                }

                if node.hasRealDiskPath {
                    Button {
                        state.quickLook(node)
                    } label: {
                        Label("Quick Look", systemImage: "eye")
                    }
                    .controlSize(.small)

                    Button {
                        state.revealInFinder(node)
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .controlSize(.small)

                    Button {
                        state.copyPath(node)
                    } label: {
                        Label("Copy path", systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)

                    Button(role: .destructive) {
                        state.confirmMoveToTrash(node)
                    } label: {
                        Label("Trash", systemImage: "trash")
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    @ViewBuilder
    private func tableSection(for activeNode: DiskNode) -> some View {
        @Bindable var state = state
        let denom = max(Double(activeNode.sizeBytes), 1.0)
        let maxSib = activeNode.children.map(\.sizeBytes).max() ?? 1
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
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(state.color(for: row.node, maxSiblingSize: maxSib))
                        .frame(width: 11, height: 11)
                        .accessibilityHidden(true)
                    Image(systemName: rowIconName(for: row.node))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 15)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.displayName)
                            .font(.body.weight(row.node.isDirectory ? .medium : .regular))
                            .lineLimit(1)
                        Text(row.shortPath.isEmpty ? (row.node.isDirectory ? "Folder" : "File") : row.shortPath)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        state.hoveredNode = row.node
                    } else if state.hoveredNode?.id == row.node.id {
                        state.hoveredNode = nil
                    }
                }
                .onTapGesture(count: 2) {
                    if row.node.canDrillDown {
                        state.navigateTo(row.node)
                    } else if row.node.hasRealDiskPath {
                        state.revealInFinder(row.node)
                    }
                }
            }
            .width(min: 240, ideal: 380)

            TableColumn("On Disk", value: \.sizeBytes) { row in
                Text(ByteFormat.string(row.sizeBytes))
                    .font(.body.weight(.medium).monospacedDigit())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 84, ideal: 100, max: 130)

            TableColumn("Share", value: \.share) { row in
                let relativeFill = maxSib > 0 ? min(max(Double(row.sizeBytes) / Double(maxSib), 0), 1) : 0
                HStack(spacing: 8) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.45))
                            Capsule()
                                .fill(state.color(for: row.node, maxSiblingSize: maxSib))
                                .frame(width: max(CGFloat(relativeFill) * g.size.width, row.sizeBytes > 0 ? 4 : 0))
                        }
                    }
                    .frame(width: 68, height: 6)
                    .accessibilityHidden(true)

                    Text(String(format: "%.1f%%", row.share * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .width(min: 124, ideal: 136, max: 160)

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
                    Button("Open Folder") { state.navigateTo(row.node) }
                }
                if state.isShowingFlatList, row.node.parent != nil {
                    Button("Show in Enclosing Folder") { state.jumpToEnclosingFolder(of: row.node) }
                }
                if row.node.hasRealDiskPath {
                    Button("Quick Look") { state.quickLook(row.node) }
                    Button("Reveal in Finder") { state.revealInFinder(row.node) }
                    Button("Copy Path") { state.copyPath(row.node) }
                    Divider()
                    Button("Move to Trash…", role: .destructive) { state.confirmMoveToTrash(row.node) }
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

    private func rowIconName(for node: DiskNode) -> String {
        if node.isDirectory {
            if node.name.hasSuffix(".app") { return "app.fill" }
            return "folder.fill"
        }
        let lower = node.name.lowercased()
        if lower.hasSuffix(".dmg") || lower.hasSuffix(".iso") || lower.hasSuffix(".img") || lower.hasSuffix(".raw") || lower.hasSuffix(".qcow2") {
            return "opticaldiscdrive"
        }
        if lower.hasSuffix(".sqlite") || lower.hasSuffix(".db") {
            return "cylinder.split.1x2"
        }
        if lower.hasSuffix(".zip") || lower.hasSuffix(".tar") || lower.hasSuffix(".gz") {
            return "doc.zipper"
        }
        if lower.hasSuffix(".mp4") || lower.hasSuffix(".mov") || lower.hasSuffix(".mkv") {
            return "film"
        }
        return "doc"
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
