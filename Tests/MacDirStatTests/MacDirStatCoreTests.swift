import CoreGraphics
import Foundation
import Testing
@testable import MacDirStatCore

@Suite("MacDirStatCore")
struct MacDirStatCoreTests {

    @Test("Squarified treemap conserves total area and stays within bounds")
    func treemapAreaAndBounds() {
        let weights: [Double] = [151, 117, 58, 48, 46, 42, 37, 33, 32, 27, 25, 21, 19, 14, 8, 5, 3, 2, 1]
        let items = weights.enumerated().map { SquarifiedTreemap.WeightedItem(index: $0.offset, weight: $0.element) }

        for size in [CGSize(width: 900, height: 420), CGSize(width: 400, height: 400), CGSize(width: 320, height: 500)] {
            let bounds = CGRect(origin: .zero, size: size)
            let rects = SquarifiedTreemap.squarify(items: items, in: bounds)
            #expect(rects.count == items.count)

            var totalArea: Double = 0
            for lr in rects {
                #expect(lr.rect.minX >= -0.01)
                #expect(lr.rect.minY >= -0.01)
                #expect(lr.rect.maxX <= size.width + 0.01)
                #expect(lr.rect.maxY <= size.height + 0.01)
                #expect(lr.rect.width >= 0)
                #expect(lr.rect.height >= 0)
                totalArea += Double(lr.rect.width * lr.rect.height)
            }
            let expectedArea = Double(size.width * size.height)
            #expect(abs(totalArea - expectedArea) < 1.0)
        }
    }

    @Test("DiskTree builds Overview, preserves sums, and resolves friendly simulator labels")
    func diskTreeIntegrity() {
        let home = "/Users/dev"
        let entries: [DiskEntry] = [
            DiskEntry(parentIndex: -1, name: "", sizeBytes: 1_000_000_000, fileCount: 100, errorCount: 0),
            DiskEntry(parentIndex: 0, name: "Applications", sizeBytes: 300_000_000, fileCount: 30, errorCount: 0),
            DiskEntry(parentIndex: 0, name: "Users", sizeBytes: 700_000_000, fileCount: 70, errorCount: 0),
            DiskEntry(parentIndex: 2, name: "dev", sizeBytes: 700_000_000, fileCount: 70, errorCount: 0),
            DiskEntry(parentIndex: 3, name: "Library", sizeBytes: 500_000_000, fileCount: 50, errorCount: 0),
            DiskEntry(parentIndex: 4, name: "Developer", sizeBytes: 500_000_000, fileCount: 50, errorCount: 0),
            DiskEntry(parentIndex: 5, name: "CoreSimulator", sizeBytes: 500_000_000, fileCount: 50, errorCount: 0),
            DiskEntry(parentIndex: 6, name: "SIM-UUID-1", sizeBytes: 400_000_000, fileCount: 40, errorCount: 0),
            DiskEntry(parentIndex: 3, name: "big.dmg", sizeBytes: 150_000_000, fileCount: -1, errorCount: 0),
        ]
        let snap = DiskSnapshot(
            rootPath: "/",
            homePath: home,
            minSizeBytes: 4_000_000,
            volume: VolumeMetrics(totalBytes: 2_000_000_000, availableBytes: 1_000_000_000, usedBytes: 1_000_000_000),
            simulatorLabels: ["SIM-UUID-1": "iPhone 17 · iOS 27.2"],
            entries: entries
        )

        let tree = DiskTree(snapshot: snap)
        #expect(tree.overview.sizeBytes == tree.root.sizeBytes)
        #expect(tree.largestFiles.children.first?.name == "big.dmg")

        // CoreSimulator should be surfaced directly in Overview with friendly name
        let simNode = tree.byPath["~/Library/Developer/CoreSimulator"]
        #expect(simNode?.displayName == "iOS Simulators")
        // Simulator child should carry friendly label + "Smaller items" remainder (100 MB)
        let simDevice = simNode?.children.first(where: { $0.name == "SIM-UUID-1" })
        #expect(simDevice?.displayName == "iPhone 17 · iOS 27.2")
        let simChildSum = simNode?.children.reduce(Int64(0)) { $0 + $1.sizeBytes }
        #expect(simChildSum == 500_000_000)

        // Search matches friendly label
        let hits = tree.search(query: "iPhone 17")
        #expect(hits.contains(where: { $0.name == "SIM-UUID-1" }))
    }

    @Test("C DiskScanner counts allocated bytes and deduplicates hard links")
    func scannerTempDirAndHardLinks() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("macdirstat-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fileA = tmp.appendingPathComponent("a.bin")
        let fileB = tmp.appendingPathComponent("b-hardlink.bin")
        let payload = Data(repeating: 0x42, count: 512 * 1024) // 512 KB
        try payload.write(to: fileA)
        try FileManager.default.linkItem(at: fileA, to: fileB)

        let scanner = DiskScanner()
        let snapshot = try await scanner.scan(rootPath: tmp.path, minSizeBytes: 100_000) { _ in }
        let tree = DiskTree(snapshot: snapshot)

        // Only 1 file should be counted (hard link deduplicated)
        #expect(tree.root.fileCount == 1)
        #expect(tree.root.sizeBytes >= 500_000)
        #expect(tree.root.sizeBytes < 900_000)
    }

    @Test("Byte formatting uses clean macOS decimal units")
    func byteFormatting() {
        #expect(ByteFormat.string(1_500_000_000) == "1.5 GB")
        #expect(ByteFormat.string(333_000_000_000) == "333 GB")
        #expect(ByteFormat.compactMenuBar(48_200_000_000) == "48.2 GB")
        #expect(ByteFormat.compactMenuBar(310_000_000_000) == "310 GB")
    }

    @Test("StorageCategory classifies developer paths accurately")
    func storageCategoryClassification() {
        func makeNode(_ shortPath: String, name: String) -> DiskNode {
            DiskNode(id: shortPath, name: name, displayName: name, fullPath: shortPath, shortPath: shortPath, sizeBytes: 100, fileCount: 1, errorCount: 0, isDirectory: true)
        }
        #expect(StorageCategory.classify(node: makeNode("~/Library/Developer/CoreSimulator", name: "CoreSimulator")) == .simulatorsAndEmulators)
        #expect(StorageCategory.classify(node: makeNode("~/.t3/worktrees/app/node_modules", name: "node_modules")) == .cachesAndBuilds)
        #expect(StorageCategory.classify(node: makeNode("~/Library/Containers/com.docker.docker", name: "com.docker.docker")) == .databasesAndImages)
        #expect(StorageCategory.classify(node: makeNode("~/.Trash", name: ".Trash")) == .trashAndTemp)
        #expect(StorageCategory.classify(node: makeNode("/Applications", name: "Applications")) == .appsAndSystem)
    }

    @Test("Treemap graph coloring prevents adjacent real tiles from sharing a hue")
    func treemapNoAdjacentColorCollisions() {
        let children = (0..<18).map { i in
            DiskNode(
                id: "node-\(i)",
                name: "Folder \(i)",
                displayName: "Folder \(i)",
                fullPath: "/Folder \(i)",
                shortPath: "/Folder \(i)",
                sizeBytes: Int64((20 - i) * 10_000_000),
                fileCount: 10,
                errorCount: 0,
                isDirectory: true,
                paletteIndex: 0 // deliberately force every node to prefer the SAME hue!
            )
        }
        let tiles = SquarifiedTreemap.layout(children: children, in: CGRect(x: 0, y: 0, width: 900, height: 420), includeSubTiles: false)
        #expect(tiles.count == 18)

        for i in 0..<tiles.count {
            for j in (i + 1)..<tiles.count {
                let inter = tiles[i].rect.insetBy(dx: -2, dy: -2).intersection(tiles[j].rect.insetBy(dx: -2, dy: -2))
                if !inter.isNull && (inter.width > 4 || inter.height > 4) {
                    #expect(tiles[i].colorIndex != tiles[j].colorIndex)
                }
            }
        }
    }
}
