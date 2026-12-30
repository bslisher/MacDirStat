import Foundation

/// Resolves developer-friendly labels for well-known macOS paths and CoreSimulator device UUIDs.
public struct FriendlyLabeler: Sendable {
    public let homePath: String
    public let simulatorLabels: [String: String]

    public init(homePath: String, simulatorLabels: [String: String] = [:]) {
        self.homePath = homePath
        self.simulatorLabels = simulatorLabels
    }

    public static let wellKnownNames: [String: String] = [
        "~/Library/Developer/CoreSimulator": "iOS Simulators",
        "~/Library/Developer/Xcode": "Xcode",
        "~/Library/Containers/com.docker.docker": "Docker",
        "~/Library/Application Support": "Application Support",
        "~/Library/Caches": "User Caches",
        "~/Library/Mobile Documents": "iCloud Drive",
        "~/Library/CloudStorage": "Cloud Storage",
        "~/Library/Android": "Android SDK",
        "~/Library/Messages": "Messages",
        "~/Library/Mail": "Mail",
        "~/.t3/worktrees": "T3 Worktrees",
        "~/.t3/scratch": "T3 Scratch",
        "~/.t3/userdata": "T3 User Data",
        "~/.android": "Android Emulators",
        "~/.claude": "Claude Code",
        "~/.copilot": "GitHub Copilot",
        "~/.codex": "Codex",
        "~/.gradle": "Gradle",
        "~/.Trash": "Trash",
        "/Applications": "Applications",
        "/Library": "Shared Library",
        "/opt": "Homebrew & /opt",
        "/private": "System /private",
        "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime": "iOS Runtimes",
        "/System/Library/AssetsV2/com_apple_MobileAsset_watchOSSimulatorRuntime": "watchOS Runtimes",
        "/System/Library/AssetsV2/com_apple_MobileAsset_tvOSSimulatorRuntime": "tvOS Runtimes",
        "/System/Library/AssetsV2/com_apple_MobileAsset_xrOSSimulatorRuntime": "visionOS Runtimes"
    ]

    public func shortPath(for fullPath: String) -> String {
        if fullPath.isEmpty { return "/" }
        if fullPath == homePath { return "~" }
        if fullPath.hasPrefix(homePath + "/") {
            return "~" + fullPath.dropFirst(homePath.count)
        }
        return fullPath
    }

    public func displayName(for fullPath: String, fallbackName: String) -> String {
        let sp = shortPath(for: fullPath)
        if let mapped = Self.wellKnownNames[sp] {
            return mapped
        }
        if let simLabel = simulatorLabels[fallbackName] {
            return simLabel
        }
        return fallbackName
    }

    /// Reads local CoreSimulator `device.plist` files to map device UUIDs to readable names.
    public static func discoverSimulatorLabels(homePath: String = FileManager.default.homeDirectoryForCurrentUser.path) -> [String: String] {
        let devicesDir = URL(fileURLWithPath: homePath)
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices", isDirectory: true)
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: devicesDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }

        var result: [String: String] = [:]
        for dir in children {
            let plistURL = dir.appendingPathComponent("device.plist")
            guard let data = try? Data(contentsOf: plistURL),
                  data.count < 2_000_000,
                  let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let name = dict["name"] as? String, !name.isEmpty
            else { continue }

            if let rawRuntime = dict["runtime"] as? String,
               let tail = rawRuntime.split(separator: ".").last {
                let parts = tail.split(separator: "-")
                let formattedRuntime: String
                if parts.count >= 3 {
                    formattedRuntime = "\(parts[0]) \(parts[1]).\(parts[2])"
                } else {
                    formattedRuntime = String(tail)
                }
                result[dir.lastPathComponent] = "\(name) · \(formattedRuntime)"
            } else {
                result[dir.lastPathComponent] = name
            }
        }
        return result
    }
}
