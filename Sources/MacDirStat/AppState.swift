import AppKit
import Foundation
import MacDirStatCore
import Observation
import SwiftUI

public enum SidebarSection: Hashable, Sendable {
    case overview
    case allFolders
    case largestFiles
    case shortcut(String) // shortPath
}

@MainActor
@Observable
final class AppState {
    var volume: VolumeMetrics = VolumeMetrics.current()
    var externalVolumes: [(url: URL, metrics: VolumeMetrics)] = VolumeMetrics.mountedExternalVolumes()
    var activeRootPath: String = "/System/Volumes/Data"
    var tree: DiskTree?
    var sidebarSelection: SidebarSection? = .overview
    var currentNode: DiskNode?
    var navigationHistory: [DiskNode] = []
    var selectedNodeID: DiskNode.ID?
    var hoveredNode: DiskNode?
    var searchText: String = ""
    var colorMode: TreemapColorMode = .byFolder
    var treemapColorOverrides: [String: Int] = [:]

    var isScanning: Bool = false
    var scanProgress: ScanProgress?
    var scanError: String?

    var showingCleanupSheet: Bool = false
    var pendingTrashNode: DiskNode?
    var trashError: String?

    private var scanner: DiskScanner?
    private var volumeTimer: Timer?
    private var internalTreeCache: DiskTree?

    init() {
        if let saved = SnapshotStore.load() {
            let built = DiskTree(snapshot: saved)
            self.tree = built
            self.internalTreeCache = built
            self.currentNode = built.overview
        }
        startVolumePolling()
    }

    func startVolumePolling() {
        volumeTimer?.invalidate()
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshVolume()
            }
        }
    }

    func refreshVolume() {
        volume = VolumeMetrics.current(volumeURL: URL(fileURLWithPath: activeRootPath))
        externalVolumes = VolumeMetrics.mountedExternalVolumes()
    }

    var isViewingInternalDrive: Bool {
        activeRootPath == "/System/Volumes/Data" || activeRootPath == "/"
    }

    func switchBackToInternalDrive() {
        activeRootPath = "/System/Volumes/Data"
        refreshVolume()
        if let cached = internalTreeCache {
            tree = cached
            sidebarSelection = .overview
            navigationHistory.removeAll()
            currentNode = cached.overview
            selectedNodeID = nil
            hoveredNode = nil
        } else {
            startScan(rootPath: "/System/Volumes/Data")
        }
    }

    func chooseFolderToScan() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan"
        panel.message = "Choose any folder or external drive to visualize in MacDirStat."
        if panel.runModal() == .OK, let url = panel.url {
            startScan(rootPath: url.path)
        }
    }

    /// Difference between live free space and the last scan snapshot (or previous scan).
    var freeSpaceDeltaBytes: Int64? {
        guard let snap = tree?.snapshot else { return nil }
        let liveDelta = volume.availableBytes - snap.volume.availableBytes
        if abs(liveDelta) >= 100_000_000 {
            return liveDelta
        }
        if let snapDelta = snap.freeSpaceDeltaBytes, abs(snapDelta) >= 100_000_000 {
            return snapDelta
        }
        return nil
    }

    var activeDisplayNode: DiskNode? {
        guard let tree else { return nil }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let hits = tree.search(query: trimmed)
            let total = hits.reduce(Int64(0)) { $0 + $1.sizeBytes }
            return DiskNode(
                id: "__search_\(trimmed)__",
                name: "Search: \(trimmed)",
                displayName: "Search: “\(trimmed)”",
                fullPath: "",
                shortPath: "\(hits.count) matches",
                sizeBytes: total,
                fileCount: Int64(hits.count),
                errorCount: 0,
                isDirectory: true,
                isSynthetic: true,
                paletteIndex: 0,
                children: hits
            )
        }
        return currentNode ?? tree.overview
    }

    var isShowingFlatList: Bool {
        guard let active = activeDisplayNode, let tree else { return false }
        return active === tree.largestFiles || active.id.hasPrefix("__search_")
    }

    var selectedNode: DiskNode? {
        guard let id = selectedNodeID, let active = activeDisplayNode else { return nil }
        return active.children.first(where: { $0.id == id })
    }

    var canGoBack: Bool {
        !navigationHistory.isEmpty
    }

    var canGoUp: Bool {
        guard let cur = currentNode, let tree else { return false }
        if cur === tree.overview || cur === tree.largestFiles || cur === tree.root {
            return false
        }
        return cur.parent != nil || cur !== tree.overview
    }

    func cycleColorMode() {
        let all = TreemapColorMode.allCases
        if let idx = all.firstIndex(of: colorMode) {
            colorMode = all[(idx + 1) % all.count]
        }
    }

    func applySidebarSelection(_ section: SidebarSection?) {
        guard let tree, let section else { return }
        searchText = ""
        selectedNodeID = nil
        hoveredNode = nil
        navigationHistory.removeAll()
        switch section {
        case .overview:
            currentNode = tree.overview
        case .allFolders:
            currentNode = tree.root
        case .largestFiles:
            currentNode = tree.largestFiles
        case .shortcut(let shortPath):
            currentNode = tree.byPath[shortPath] ?? tree.overview
        }
    }

    func navigateTo(_ node: DiskNode, recordHistory: Bool = true) {
        guard node.canDrillDown else {
            selectedNodeID = node.id
            return
        }
        if recordHistory, let current = currentNode, current.id != node.id {
            navigationHistory.append(current)
        }
        searchText = ""
        currentNode = node
        selectedNodeID = nil
        hoveredNode = nil
    }

    func jumpToEnclosingFolder(of node: DiskNode) {
        guard let parent = node.parent else { return }
        searchText = ""
        if let current = currentNode, current.id != parent.id {
            navigationHistory.append(current)
        }
        currentNode = parent
        selectedNodeID = node.id
        hoveredNode = nil
    }

    func goBack() {
        guard let prev = navigationHistory.popLast() else { return }
        currentNode = prev
        selectedNodeID = nil
        hoveredNode = nil
    }

    func goUp() {
        guard let cur = currentNode, let tree else { return }
        if let parent = cur.parent {
            navigateTo(parent)
        } else if cur !== tree.overview {
            navigateTo(tree.overview)
        }
    }

    func startScan(rootPath: String? = nil) {
        guard !isScanning else { return }
        let targetRoot = rootPath ?? activeRootPath
        let isInternal = (targetRoot == "/System/Volumes/Data" || targetRoot == "/")
        activeRootPath = targetRoot
        isScanning = true
        scanError = nil
        scanProgress = ScanProgress(entriesVisited: 0, bytesCounted: 0, currentPath: "Starting scan…")

        let prevAvail = isInternal ? (internalTreeCache?.snapshot.volume.availableBytes ?? volume.availableBytes) : nil
        let minSize: Int64 = isInternal ? 4_000_000 : 1_000_000
        let activeScanner = DiskScanner()
        self.scanner = activeScanner

        Task { [weak self] in
            guard let self else { return }
            do {
                let snapshot = try await activeScanner.scan(
                    rootPath: targetRoot,
                    minSizeBytes: minSize,
                    previousAvailableBytes: prevAvail
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.scanProgress = progress
                    }
                }
                if isInternal {
                    try? SnapshotStore.save(snapshot)
                }
                let built = DiskTree(snapshot: snapshot)
                self.tree = built
                if isInternal {
                    self.internalTreeCache = built
                }
                self.volume = snapshot.volume
                self.navigationHistory.removeAll()
                self.selectedNodeID = nil
                self.hoveredNode = nil
                if isInternal {
                    if let sel = self.sidebarSelection {
                        self.applySidebarSelection(sel)
                    } else {
                        self.currentNode = built.overview
                    }
                } else {
                    self.sidebarSelection = .allFolders
                    self.currentNode = built.root
                }
                self.isScanning = false
                self.scanProgress = nil
                self.scanner = nil
            } catch DiskScannerError.cancelled {
                self.isScanning = false
                self.scanProgress = nil
                self.scanner = nil
            } catch {
                self.scanError = error.localizedDescription
                self.isScanning = false
                self.scanProgress = nil
                self.scanner = nil
            }
        }
    }

    func cancelScan() {
        scanner?.cancel()
    }

    func revealInFinder(_ node: DiskNode) {
        guard node.hasRealDiskPath else { return }
        let url = URL(fileURLWithPath: node.fullPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func quickLook(_ node: DiskNode) {
        guard node.hasRealDiskPath else { return }
        let url = URL(fileURLWithPath: node.fullPath)
        QuickLookController.shared.preview(url: url)
    }

    func copyPath(_ node: DiskNode) {
        guard node.hasRealDiskPath else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(node.fullPath, forType: .string)
    }

    func confirmMoveToTrash(_ node: DiskNode) {
        guard node.hasRealDiskPath else { return }
        pendingTrashNode = node
    }

    func executeMoveToTrash() {
        guard let node = pendingTrashNode else { return }
        pendingTrashNode = nil
        let url = URL(fileURLWithPath: node.fullPath)
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            refreshVolume()
            node.parent?.children.removeAll { $0.id == node.id }
            if selectedNodeID == node.id { selectedNodeID = nil }
        } catch {
            trashError = "Could not move “\(node.displayName)” to Trash: \(error.localizedDescription)"
        }
    }

    /// Resolves semantic Apple system colors respecting the active `TreemapColorMode`
    /// and graph-colored neighbor overrides from the active treemap layout.
    func color(for node: DiskNode, maxSiblingSize: Int64, explicitColorIndex: Int? = nil) -> Color {
        switch colorMode {
        case .byFolder:
            let idx = explicitColorIndex ?? treemapColorOverrides[node.id] ?? node.paletteIndex
            return Self.tileColor(for: idx)
        case .byCategory:
            switch StorageCategory.classify(node: node) {
            case .simulatorsAndEmulators: return .blue
            case .developerAndCode: return .purple
            case .cachesAndBuilds: return .orange
            case .appsAndSystem: return .teal
            case .databasesAndImages: return .indigo
            case .mediaAndDocs: return .pink
            case .trashAndTemp: return .red
            case .other: return .gray
            }
        case .heatMap:
            let ratio = maxSiblingSize > 0 ? min(max(Double(node.sizeBytes) / Double(maxSiblingSize), 0), 1) : 0
            if ratio >= 0.72 { return .red }
            if ratio >= 0.45 { return .orange }
            if ratio >= 0.25 { return .yellow }
            if ratio >= 0.12 { return .teal }
            return .blue
        }
    }

    /// Semantic palette using exclusively Apple system colors (adapts to Light/Dark/Increase Contrast).
    /// Indices 0...8 are vibrant hues for real folders; index 9 is neutral gray reserved for synthetic rollups.
    static func tileColor(for index: Int) -> Color {
        if index == 9 { return .gray }
        switch abs(index) % 9 {
        case 0: return .blue
        case 1: return .teal
        case 2: return .purple
        case 3: return .orange
        case 4: return .indigo
        case 5: return .mint
        case 6: return .pink
        case 7: return .cyan
        default: return .green
        }
    }
}
