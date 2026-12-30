import Foundation

public struct CleanupResult: Sendable {
    public let exitCode: Int32
    public let output: String
    public let ranAt: Date

    public init(exitCode: Int32, output: String, ranAt: Date = Date()) {
        self.exitCode = exitCode
        self.output = output
        self.ranAt = ranAt
    }

    public var succeeded: Bool { exitCode == 0 }
}

/// Optional integration with `~/.local/bin/dev-disk-cleanup` (if installed on the Mac).
public enum CleanupRunner {
    public static var scriptURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/dev-disk-cleanup")
    }

    public static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/dev-disk-cleanup.log")
    }

    public static var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: scriptURL.path)
    }

    public static func launchAgentStatus() -> String {
        let agentsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: agentsDir.path) else {
            return "Not configured"
        }
        if let match = files.first(where: { $0.contains("dev-disk-cleanup") && $0.hasSuffix(".plist") }) {
            return "Active (\(match))"
        }
        return "Not configured"
    }

    public static func run(apply: Bool, extraArgs: [String] = []) async -> CleanupResult {
        guard isAvailable else {
            return CleanupResult(
                exitCode: 127,
                output: "Cleanup script not found at \(scriptURL.path)."
            )
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                proc.arguments = [scriptURL.path, apply ? "--apply" : "--dry-run"] + extraArgs

                var env = ProcessInfo.processInfo.environment
                let basePath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = env["PATH"].map { "\($0):\(basePath)" } ?? basePath
                proc.environment = env

                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe

                do {
                    try proc.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    continuation.resume(returning: CleanupResult(exitCode: proc.terminationStatus, output: text))
                } catch {
                    continuation.resume(returning: CleanupResult(exitCode: 1, output: "Failed to run cleanup: \(error.localizedDescription)"))
                }
            }
        }
    }
}
