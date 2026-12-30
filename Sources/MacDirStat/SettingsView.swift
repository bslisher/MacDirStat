import AppKit
import MacDirStatCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label("General", systemImage: "gear")
                }

            CleanupSettingsTab()
                .tabItem {
                    Label("Cleanup", systemImage: "sparkles")
                }
        }
        .frame(width: 480, height: 300)
    }
}

private struct GeneralSettingsTab: View {
    @AppStorage("macdirstat.showTextInMenuBar") private var showTextInMenuBar: Bool = true
    @AppStorage("macdirstat.lowSpaceThresholdGB") private var lowSpaceThresholdGB: Double = 50
    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Menu Bar") {
                Toggle("Show free space beside icon", isOn: $showTextInMenuBar)
                HStack {
                    Text("Low space warning below")
                    Spacer()
                    Stepper(
                        "\(Int(lowSpaceThresholdGB)) GB",
                        value: $lowSpaceThresholdGB,
                        in: 10...250,
                        step: 10
                    )
                    .monospacedDigit()
                }
            }

            Section("Startup") {
                Toggle("Launch MacDirStat at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = (SMAppService.mainApp.status == .enabled)
                        }
                    }
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct CleanupSettingsTab: View {
    var body: some View {
        Form {
            Section("Automated Cleanup") {
                LabeledContent("Cleanup script") {
                    Text(CleanupRunner.isAvailable ? "Installed (~/.local/bin/dev-disk-cleanup)" : "Not installed")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Daily schedule") {
                    Text(CleanupRunner.launchAgentStatus())
                        .foregroundStyle(.secondary)
                }
                if FileManager.default.fileExists(atPath: CleanupRunner.logURL.path) {
                    Button("Open Cleanup Log") {
                        NSWorkspace.shared.open(CleanupRunner.logURL)
                    }
                }
            }

            Section("Scan Cache") {
                LabeledContent("Snapshot file") {
                    Text("~/Library/Application Support/MacDirStat/last-scan.json")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
