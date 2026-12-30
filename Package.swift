// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacDirStat",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "MacDirStatCore", targets: ["MacDirStatCore"]),
        .executable(name: "MacDirStat", targets: ["MacDirStat"])
    ],
    targets: [
        .target(
            name: "CDiskScanner",
            path: "Sources/CDiskScanner",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-O2"])
            ]
        ),
        .target(
            name: "MacDirStatCore",
            dependencies: ["CDiskScanner"],
            path: "Sources/MacDirStatCore"
        ),
        .executableTarget(
            name: "MacDirStat",
            dependencies: ["MacDirStatCore"],
            path: "Sources/MacDirStat",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MacDirStatTests",
            dependencies: ["MacDirStatCore"],
            path: "Tests/MacDirStatTests"
        )
    ]
)
