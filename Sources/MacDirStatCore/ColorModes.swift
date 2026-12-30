import Foundation

/// Colorization strategy for the treemap canvas and table swatches.
public enum TreemapColorMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case byFolder
    case byCategory
    case heatMap

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .byFolder: return "Folders"
        case .byCategory: return "Categories"
        case .heatMap: return "Heat Map"
        }
    }

    public var systemImage: String {
        switch self {
        case .byFolder: return "square.grid.2x2"
        case .byCategory: return "tag"
        case .heatMap: return "flame"
        }
    }
}

/// Semantic developer-aware storage category used in Category color mode.
public enum StorageCategory: String, CaseIterable, Identifiable, Sendable {
    case simulatorsAndEmulators
    case developerAndCode
    case cachesAndBuilds
    case appsAndSystem
    case databasesAndImages
    case mediaAndDocs
    case trashAndTemp
    case other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .simulatorsAndEmulators: return "Simulators & Emulators"
        case .developerAndCode: return "Code & Worktrees"
        case .cachesAndBuilds: return "Caches & Builds"
        case .appsAndSystem: return "Apps & System"
        case .databasesAndImages: return "Disk Images & DBs"
        case .mediaAndDocs: return "Media & iCloud"
        case .trashAndTemp: return "Trash & Temp"
        case .other: return "Other"
        }
    }

    public static func classify(node: DiskNode) -> StorageCategory {
        let p = node.shortPath.lowercased()
        let n = node.name.lowercased()

        if p.contains("/.trash") || p.contains("/tmp") || p.contains("/temp") || n.hasPrefix("deleting-") {
            return .trashAndTemp
        }
        if p.contains("coresimulator") || p.contains("simulatorruntime") || p.contains("/.android") || p.contains("library/android") || n.hasSuffix(".avd") {
            return .simulatorsAndEmulators
        }
        if p.contains("node_modules") || p.contains("/caches") || p.contains("/.cache") || p.contains("deriveddata") || p.contains("/.gradle") || p.contains("/.npm") || p.contains("/.m2") || n == ".next" || n == ".build" || n == "build" {
            return .cachesAndBuilds
        }
        if p.contains("docker") || n.hasSuffix(".raw") || n.hasSuffix(".dmg") || n.hasSuffix(".iso") || n.hasSuffix(".img") || n.hasSuffix(".qcow2") || n.hasSuffix(".sqlite") || n.hasSuffix(".db") {
            return .databasesAndImages
        }
        if p.contains("/.t3") || p.contains("/development") || p.contains("xcode") || p.contains("/.claude") || p.contains("/.copilot") || p.contains("/.codex") || p.contains("/opt") {
            return .developerAndCode
        }
        if p.hasPrefix("/applications") || p.hasPrefix("/system") || p.hasPrefix("/library") || p.hasPrefix("/private") || n.hasSuffix(".app") {
            return .appsAndSystem
        }
        if p.contains("mobile documents") || p.contains("cloudstorage") || p.contains("/photos") || p.contains("/movies") || p.contains("/music") || p.contains("/messages") || p.contains("/mail") {
            return .mediaAndDocs
        }
        return .other
    }
}
