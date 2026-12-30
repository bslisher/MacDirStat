import CDiskScanner
import Foundation

public struct ScanProgress: Sendable {
    public let entriesVisited: Int64
    public let bytesCounted: Int64
    public let currentPath: String

    public init(entriesVisited: Int64, bytesCounted: Int64, currentPath: String) {
        self.entriesVisited = entriesVisited
        self.bytesCounted = bytesCounted
        self.currentPath = currentPath
    }
}

public enum DiskScannerError: LocalizedError {
    case cancelled
    case scanFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Scan was cancelled."
        case .scanFailed(let code):
            return "Disk scan failed with error code \(code)."
        }
    }
}

/// Bridges the native C `fts` APFS block scanner into Swift concurrency.
public final class DiskScanner: @unchecked Sendable {
    private let cancelBox = UnsafeMutablePointer<Int32>.allocate(capacity: 1)

    public init() {
        cancelBox.initialize(to: 0)
    }

    deinit {
        cancelBox.deinitialize(count: 1)
        cancelBox.deallocate()
    }

    public func cancel() {
        cancelBox.pointee = 1
    }

    public func scan(
        rootPath: String = "/System/Volumes/Data",
        minSizeBytes: Int64 = 4_000_000,
        previousAvailableBytes: Int64? = nil,
        onProgress: @escaping @Sendable (ScanProgress) -> Void
    ) async throws -> DiskSnapshot {
        cancelBox.pointee = 0
        let effectiveRoot = FileManager.default.fileExists(atPath: rootPath) ? rootPath : "/"

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                final class Collector {
                    var rows: [String: (size: Int64, files: Int64, errors: Int64, isDir: Bool)] = [:]
                    let onProgress: @Sendable (ScanProgress) -> Void
                    init(onProgress: @escaping @Sendable (ScanProgress) -> Void) {
                        self.onProgress = onProgress
                        self.rows.reserveCapacity(65536)
                    }
                }

                let collector = Collector(onProgress: onProgress)
                let ctx = Unmanaged.passUnretained(collector).toOpaque()

                let entryCB: MDSEntryCallback = { rawPtr, rawCtx in
                    guard let rawPtr, let rawCtx else { return }
                    let raw = rawPtr.pointee
                    let col = Unmanaged<Collector>.fromOpaque(rawCtx).takeUnretainedValue()
                    let path = raw.path.map { String(cString: $0) } ?? ""
                    col.rows[path] = (raw.size_bytes, raw.file_count, raw.error_count, raw.is_directory)
                }

                let progressCB: MDSProgressCallback = { visited, bytes, pathPtr, rawCtx in
                    guard let rawCtx else { return }
                    let col = Unmanaged<Collector>.fromOpaque(rawCtx).takeUnretainedValue()
                    let path = pathPtr.map { String(cString: $0) } ?? ""
                    col.onProgress(ScanProgress(entriesVisited: visited, bytesCounted: bytes, currentPath: path))
                }

                let rc = effectiveRoot.withCString { cRoot in
                    mds_scan_volume(cRoot, minSizeBytes, self.cancelBox, entryCB, progressCB, ctx)
                }

                if rc == 1 {
                    continuation.resume(throwing: DiskScannerError.cancelled)
                    return
                }
                if rc < 0 {
                    continuation.resume(throwing: DiskScannerError.scanFailed(-rc))
                    return
                }

                let sortedKeys = collector.rows.keys.sorted()
                var indexByKey: [String: Int] = [:]
                indexByKey.reserveCapacity(sortedKeys.count)
                for (i, k) in sortedKeys.enumerated() {
                    indexByKey[k] = i
                }

                var entries: [DiskEntry] = []
                entries.reserveCapacity(sortedKeys.count)

                for key in sortedKeys {
                    guard let row = collector.rows[key] else { continue }
                    if key.isEmpty {
                        entries.append(DiskEntry(
                            parentIndex: -1,
                            name: "",
                            sizeBytes: row.size,
                            fileCount: row.isDir ? row.files : -1,
                            errorCount: row.errors
                        ))
                    } else {
                        let parentPath: String
                        let leafName: String
                        if let slash = key.lastIndex(of: "/") {
                            parentPath = String(key[..<slash])
                            leafName = String(key[key.index(after: slash)...])
                        } else {
                            parentPath = ""
                            leafName = key
                        }
                        let parentIdx = indexByKey[parentPath] ?? 0
                        entries.append(DiskEntry(
                            parentIndex: parentIdx,
                            name: leafName,
                            sizeBytes: row.size,
                            fileCount: row.isDir ? row.files : -1,
                            errorCount: row.errors
                        ))
                    }
                }

                let homePath = FileManager.default.homeDirectoryForCurrentUser.path
                let simLabels = FriendlyLabeler.discoverSimulatorLabels(homePath: homePath)
                let volume = VolumeMetrics.current(volumeURL: URL(fileURLWithPath: effectiveRoot))
                let snapshot = DiskSnapshot(
                    scannedAt: Date(),
                    rootPath: effectiveRoot,
                    homePath: homePath,
                    minSizeBytes: minSizeBytes,
                    volume: volume,
                    previousAvailableBytes: previousAvailableBytes,
                    simulatorLabels: simLabels,
                    entries: entries
                )
                continuation.resume(returning: snapshot)
            }
        }
    }
}

/// Persists the most recent scan snapshot in `~/Library/Application Support/MacDirStat`.
public enum SnapshotStore {
    public static var storageDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacDirStat", isDirectory: true)
    }

    public static var snapshotURL: URL {
        storageDirectory.appendingPathComponent("last-scan.json")
    }

    public static func save(_ snapshot: DiskSnapshot) throws {
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let tmp = snapshotURL.appendingPathExtension("tmp")
        try data.write(to: tmp, options: .atomic)
        if FileManager.default.fileExists(atPath: snapshotURL.path) {
            try FileManager.default.removeItem(at: snapshotURL)
        }
        try FileManager.default.moveItem(at: tmp, to: snapshotURL)
    }

    public static func load() -> DiskSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(DiskSnapshot.self, from: data)
    }
}
