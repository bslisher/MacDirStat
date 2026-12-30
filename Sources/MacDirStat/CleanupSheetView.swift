import MacDirStatCore
import SwiftUI

struct CleanupSheetView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var isRunning = false
    @State private var hasApplied = false
    @State private var outputText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Developer Disk Cleanup")
                        .font(.headline)
                    Text("Preview and remove settled git worktrees and idle Xcode simulators.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !CleanupRunner.isAvailable {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Cleanup script not installed", systemImage: "info.circle")
                            .font(.subheadline.weight(.semibold))
                        Text("MacDirStat looks for an executable cleanup script at ~/.local/bin/dev-disk-cleanup supporting --dry-run and --apply.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            } else {
                GroupBox {
                    ScrollView {
                        if isRunning && outputText.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Checking eligible worktrees and simulators…")
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                        } else {
                            Text(outputText.isEmpty ? "No output." : outputText)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                        }
                    }
                    .frame(minHeight: 200, maxHeight: 300)
                }
            }

            HStack {
                if isRunning {
                    ProgressView()
                        .controlSize(.small)
                    Text(hasApplied ? "Running cleanup…" : "Previewing…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                if CleanupRunner.isAvailable {
                    Button("Refresh Preview") {
                        runCleanup(apply: false)
                    }
                    .disabled(isRunning)

                    Button("Run Cleanup") {
                        runCleanup(apply: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunning)
                }
            }
        }
        .padding(20)
        .frame(width: 580)
        .task {
            if CleanupRunner.isAvailable {
                runCleanup(apply: false)
            }
        }
    }

    private func runCleanup(apply: Bool) {
        isRunning = true
        hasApplied = apply
        outputText = ""
        Task {
            let result = await CleanupRunner.run(apply: apply)
            outputText = result.output
            isRunning = false
            if apply {
                state.refreshVolume()
            }
        }
    }
}
