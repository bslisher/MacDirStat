import Foundation

/// Live capacity reading for the internal macOS Data volume.
public struct VolumeMetrics: Codable, Sendable, Equatable {
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let usedBytes: Int64
    public let volumeName: String
    public let capturedAt: Date

    public init(
        totalBytes: Int64,
        availableBytes: Int64,
        usedBytes: Int64,
        volumeName: String = "Macintosh HD",
        capturedAt: Date = Date()
    ) {
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.usedBytes = usedBytes
        self.volumeName = volumeName
        self.capturedAt = capturedAt
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    public var usedPercent: Double {
        usedFraction * 100.0
    }

    public var availableGigabytes: Double {
        Double(availableBytes) / 1_000_000_000.0
    }

    public static func current(volumeURL: URL = URL(fileURLWithPath: "/System/Volumes/Data")) -> VolumeMetrics {
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
        let target = FileManager.default.fileExists(atPath: volumeURL.path) ? volumeURL : fallbackURL

        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]

        if let values = try? target.resourceValues(forKeys: keys) {
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let availImportant = values.volumeAvailableCapacityForImportantUsage
            let availBasic = Int64(values.volumeAvailableCapacity ?? 0)
            // Use basic available (matches df/APFS container unallocated) when important is unavailable;
            // prefer basic available so users aren't surprised by purgeable space when low on disk.
            let avail = availBasic > 0 ? availBasic : (availImportant ?? 0)
            let used = max(total - avail, 0)
            let name = values.volumeName ?? "Macintosh HD"
            let displayName = (name == "Data") ? "Macintosh HD" : name
            return VolumeMetrics(
                totalBytes: total,
                availableBytes: avail,
                usedBytes: used,
                volumeName: displayName,
                capturedAt: Date()
            )
        }

        return VolumeMetrics(totalBytes: 0, availableBytes: 0, usedBytes: 0)
    }

    /// Discovers mounted external volumes under `/Volumes` (skipping internal OS/simulator mounts).
    public static func mountedExternalVolumes() -> [(url: URL, metrics: VolumeMetrics)] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsBrowsableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var result: [(url: URL, metrics: VolumeMetrics)] = []
        for url in urls {
            guard url.path.hasPrefix("/Volumes/"),
                  let vals = try? url.resourceValues(forKeys: Set(keys)),
                  vals.volumeIsBrowsable == true,
                  let total = vals.volumeTotalCapacity, total > 100_000_000
            else { continue }
            let metrics = VolumeMetrics.current(volumeURL: url)
            result.append((url: url, metrics: metrics))
        }
        return result.sorted { $0.metrics.volumeName.localizedCaseInsensitiveCompare($1.metrics.volumeName) == .orderedAscending }
    }
}

/// Compact flat record persisted in a snapshot file.
public struct DiskEntry: Codable, Sendable, Equatable {
    public let parentIndex: Int
    public let name: String
    public let sizeBytes: Int64
    public let fileCount: Int64 // -1 for individual files
    public let errorCount: Int64

    public var isDirectory: Bool { fileCount >= 0 }

    public init(parentIndex: Int, name: String, sizeBytes: Int64, fileCount: Int64, errorCount: Int64) {
        self.parentIndex = parentIndex
        self.name = name
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.errorCount = errorCount
    }
}

/// Serializable scan snapshot written to Application Support so MacDirStat opens instantly.
public struct DiskSnapshot: Codable, Sendable {
    public let version: Int
    public let scannedAt: Date
    public let rootPath: String
    public let homePath: String
    public let minSizeBytes: Int64
    public let volume: VolumeMetrics
    public let previousAvailableBytes: Int64?
    public let simulatorLabels: [String: String]
    public let entries: [DiskEntry]

    public init(
        version: Int = 1,
        scannedAt: Date = Date(),
        rootPath: String,
        homePath: String,
        minSizeBytes: Int64,
        volume: VolumeMetrics,
        previousAvailableBytes: Int64? = nil,
        simulatorLabels: [String: String],
        entries: [DiskEntry]
    ) {
        self.version = version
        self.scannedAt = scannedAt
        self.rootPath = rootPath
        self.homePath = homePath
        self.minSizeBytes = minSizeBytes
        self.volume = volume
        self.previousAvailableBytes = previousAvailableBytes
        self.simulatorLabels = simulatorLabels
        self.entries = entries
    }

    public var freeSpaceDeltaBytes: Int64? {
        guard let prev = previousAvailableBytes else { return nil }
        return volume.availableBytes - prev
    }
}

/// In-memory navigable node for treemap + table views.
public final class DiskNode: Identifiable, @unchecked Sendable {
    public let id: String
    public let name: String
    public let displayName: String
    public let fullPath: String
    public let shortPath: String
    public let sizeBytes: Int64
    public let fileCount: Int64
    public let errorCount: Int64
    public let isDirectory: Bool
    public let isSynthetic: Bool
    public let paletteIndex: Int
    public weak var parent: DiskNode?
    public var children: [DiskNode]

    public init(
        id: String,
        name: String,
        displayName: String,
        fullPath: String,
        shortPath: String,
        sizeBytes: Int64,
        fileCount: Int64,
        errorCount: Int64,
        isDirectory: Bool,
        isSynthetic: Bool = false,
        paletteIndex: Int = 0,
        parent: DiskNode? = nil,
        children: [DiskNode] = []
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.fullPath = fullPath
        self.shortPath = shortPath
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.errorCount = errorCount
        self.isDirectory = isDirectory
        self.isSynthetic = isSynthetic
        self.paletteIndex = paletteIndex
        self.parent = parent
        self.children = children
    }

    public var canDrillDown: Bool {
        isDirectory && !children.isEmpty
    }

    public var hasRealDiskPath: Bool {
        !isSynthetic && !fullPath.isEmpty
    }

    public func breadcrumbs() -> [DiskNode] {
        var trail: [DiskNode] = []
        var cur: DiskNode? = self
        while let node = cur {
            trail.append(node)
            cur = node.parent
        }
        return trail.reversed()
    }
}

/// Built tree with curated Overview, full folder hierarchy, and largest files view.
public final class DiskTree: @unchecked Sendable {
    public let snapshot: DiskSnapshot
    public let root: DiskNode
    public let overview: DiskNode
    public let largestFiles: DiskNode
    public let allNodes: [DiskNode]
    public let byPath: [String: DiskNode]
    public let smartShortcuts: [DiskNode]

    public init(snapshot: DiskSnapshot) {
        self.snapshot = snapshot
        let home = snapshot.homePath
        let labeler = FriendlyLabeler(homePath: home, simulatorLabels: snapshot.simulatorLabels)

        // 1. Reconstruct full paths and DiskNodes
        var paths: [String] = []
        paths.reserveCapacity(snapshot.entries.count)
        var built: [DiskNode] = []
        built.reserveCapacity(snapshot.entries.count)

        for entry in snapshot.entries {
            let fullPath: String
            if entry.parentIndex < 0 {
                fullPath = ""
            } else {
                let parentPath = paths[entry.parentIndex]
                fullPath = parentPath.isEmpty ? "/\(entry.name)" : "\(parentPath)/\(entry.name)"
            }
            paths.append(fullPath)

            let shortPath = labeler.shortPath(for: fullPath)
            let display = fullPath.isEmpty
                ? (snapshot.rootPath == "/System/Volumes/Data" || snapshot.rootPath == "/"
                    ? snapshot.volume.volumeName
                    : URL(fileURLWithPath: snapshot.rootPath).lastPathComponent)
                : labeler.displayName(for: fullPath, fallbackName: entry.name)
            let palette = abs(Self.stableHash(shortPath)) % 9

            let resolvedFullPath: String
            if snapshot.rootPath == "/System/Volumes/Data" || snapshot.rootPath == "/" {
                resolvedFullPath = fullPath.isEmpty ? "/" : fullPath
            } else {
                resolvedFullPath = fullPath.isEmpty ? snapshot.rootPath : snapshot.rootPath + fullPath
            }
            let resolvedShortPath = labeler.shortPath(for: resolvedFullPath)

            let node = DiskNode(
                id: fullPath.isEmpty ? "__root__" : resolvedFullPath,
                name: entry.name.isEmpty ? display : entry.name,
                displayName: display,
                fullPath: resolvedFullPath,
                shortPath: resolvedShortPath.isEmpty ? "/" : resolvedShortPath,
                sizeBytes: entry.sizeBytes,
                fileCount: max(entry.fileCount, entry.isDirectory ? 0 : 1),
                errorCount: entry.errorCount,
                isDirectory: entry.isDirectory,
                isSynthetic: false,
                paletteIndex: palette
            )
            built.append(node)
        }

        // 2. Wire parent-child relationships
        for (idx, entry) in snapshot.entries.enumerated() where entry.parentIndex >= 0 {
            let parentNode = built[entry.parentIndex]
            let childNode = built[idx]
            childNode.parent = parentNode
            parentNode.children.append(childNode)
        }

        // 3. Sort children descending and insert "Smaller items" remainder so totals match 100%
        for node in built where node.isDirectory {
            node.children.sort { $0.sizeBytes > $1.sizeBytes }
            let childSum = node.children.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let remainder = node.sizeBytes - childSum
            if remainder > 0 && !node.children.isEmpty {
                let childFiles = node.children.reduce(Int64(0)) { $0 + $1.fileCount }
                let remFiles = max(node.fileCount - childFiles, 0)
                let smallNode = DiskNode(
                    id: "\(node.id)#__smaller__",
                    name: "Smaller items",
                    displayName: "Smaller items",
                    fullPath: node.fullPath,
                    shortPath: node.shortPath,
                    sizeBytes: remainder,
                    fileCount: remFiles,
                    errorCount: 0,
                    isDirectory: false,
                    isSynthetic: true,
                    paletteIndex: 9,
                    parent: node
                )
                node.children.append(smallNode)
                node.children.sort { $0.sizeBytes > $1.sizeBytes }
            }
        }

        let rootNode = built.first ?? DiskNode(
            id: "__root__",
            name: snapshot.volume.volumeName,
            displayName: snapshot.volume.volumeName,
            fullPath: "/",
            shortPath: "/",
            sizeBytes: 0,
            fileCount: 0,
            errorCount: 0,
            isDirectory: true
        )

        var pathLookup: [String: DiskNode] = [:]
        pathLookup.reserveCapacity(built.count)
        for node in built {
            pathLookup[node.shortPath] = node
            pathLookup[node.fullPath] = node
        }

        // 4. Build curated Overview (flattens boring wrapper dirs like /Users, ~, ~/Library, ~/.t3)
        let expandedShortPaths: Set<String> = [
            "/",
            "/Users",
            "~",
            "~/Library",
            "~/Library/Developer",
            "~/Library/Containers",
            "~/.t3",
            "/System",
            "/System/Library",
            "/System/Library/AssetsV2"
        ]

        var overviewEntries: [DiskNode] = []
        func collectOverview(_ node: DiskNode) {
            if !node.isSynthetic && expandedShortPaths.contains(node.shortPath) && !node.children.isEmpty {
                for child in node.children {
                    collectOverview(child)
                }
            } else {
                overviewEntries.append(node)
            }
        }
        collectOverview(rootNode)
        overviewEntries.sort { $0.sizeBytes > $1.sizeBytes }

        let topCount = 26
        let topEntries = Array(overviewEntries.prefix(topCount))
        let restEntries = Array(overviewEntries.dropFirst(topCount))

        var overviewChildren = topEntries
        if !restEntries.isEmpty {
            let restSize = restEntries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let restFiles = restEntries.reduce(Int64(0)) { $0 + $1.fileCount }
            let otherGroup = DiskNode(
                id: "__overview_other__",
                name: "Other locations",
                displayName: "Other locations",
                fullPath: "",
                shortPath: "\(restEntries.count) locations",
                sizeBytes: restSize,
                fileCount: restFiles,
                errorCount: 0,
                isDirectory: true,
                isSynthetic: true,
                paletteIndex: 9,
                children: restEntries
            )
            overviewChildren.append(otherGroup)
            overviewChildren.sort { $0.sizeBytes > $1.sizeBytes }
        }

        let overviewTotal = overviewChildren.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let overviewNode = DiskNode(
            id: "__overview__",
            name: "Overview",
            displayName: "Overview",
            fullPath: "",
            shortPath: "Scanned allocations",
            sizeBytes: overviewTotal,
            fileCount: rootNode.fileCount,
            errorCount: rootNode.errorCount,
            isDirectory: true,
            isSynthetic: true,
            paletteIndex: 0,
            children: overviewChildren
        )

        // 5. Build Largest Files virtual node (top 200 individual files)
        let files = built
            .filter { !$0.isDirectory && !$0.isSynthetic }
            .sorted { $0.sizeBytes > $1.sizeBytes }
        let topFiles = Array(files.prefix(200))
        let filesTotal = topFiles.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let largestFilesNode = DiskNode(
            id: "__largest_files__",
            name: "Largest Files",
            displayName: "Largest Files",
            fullPath: "",
            shortPath: "Top \(topFiles.count) files",
            sizeBytes: filesTotal,
            fileCount: Int64(topFiles.count),
            errorCount: 0,
            isDirectory: true,
            isSynthetic: true,
            paletteIndex: 1,
            children: topFiles
        )

        // 6. Smart shortcuts for high-churn developer folders that exist in this scan
        let shortcutPaths = [
            "~/Library/Developer/CoreSimulator",
            "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime",
            "~/.t3/worktrees",
            "~/.t3/scratch",
            "~/Library/Containers/com.docker.docker",
            "~/.android",
            "~/Library/Developer/Xcode",
            "/Applications",
            "~/Development",
            "~/.Trash"
        ]
        var shortcuts: [DiskNode] = []
        for sp in shortcutPaths {
            if let found = pathLookup[sp], found.sizeBytes > 0 {
                shortcuts.append(found)
            }
        }

        self.root = rootNode
        self.overview = overviewNode
        self.largestFiles = largestFilesNode
        self.allNodes = built
        self.byPath = pathLookup
        self.smartShortcuts = shortcuts
    }

    public func search(query: String, limit: Int = 120) -> [DiskNode] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return [] }
        let matches = allNodes.filter { node in
            node !== root && !node.isSynthetic && (
                node.displayName.lowercased().contains(trimmed) ||
                node.name.lowercased().contains(trimmed) ||
                node.shortPath.lowercased().contains(trimmed)
            )
        }
        return Array(matches.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(limit))
    }

    private static func stableHash(_ text: String) -> Int {
        var h: UInt64 = 1469598103934665603
        for b in text.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return Int(truncatingIfNeeded: h)
    }
}

/// Human-friendly decimal byte formatting (matches macOS Finder & Disk Utility).
public enum ByteFormat {
    public static func string(_ bytes: Int64) -> String {
        let absBytes = Double(abs(bytes))
        let sign = bytes < 0 ? "-" : ""
        if absBytes >= 1_000_000_000_000 {
            return String(format: "%@%.2f TB", sign, absBytes / 1_000_000_000_000)
        } else if absBytes >= 100_000_000_000 {
            return String(format: "%@%.0f GB", sign, absBytes / 1_000_000_000)
        } else if absBytes >= 1_000_000_000 {
            return String(format: "%@%.1f GB", sign, absBytes / 1_000_000_000)
        } else if absBytes >= 1_000_000 {
            return String(format: "%@%.1f MB", sign, absBytes / 1_000_000)
        } else if absBytes >= 1_000 {
            return String(format: "%@%.0f KB", sign, absBytes / 1_000)
        }
        return "\(bytes) B"
    }

    public static func compactMenuBar(_ bytes: Int64) -> String {
        let gb = Double(max(bytes, 0)) / 1_000_000_000.0
        if gb >= 1000 {
            return String(format: "%.1f TB", gb / 1000.0)
        } else if gb >= 100 {
            return String(format: "%.0f GB", gb)
        } else if gb >= 10 {
            return String(format: "%.1f GB", gb)
        } else {
            return String(format: "%.2f GB", gb)
        }
    }
}
