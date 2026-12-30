import MacDirStatCore
import SwiftUI

@main
struct MacDirStatApp: App {
    @State private var state = AppState()

    var body: some Scene {
        Window("Macintosh HD", id: "main") {
            MainWindowView()
                .environment(state)
                .frame(minWidth: 880, minHeight: 580)
        }
        .defaultSize(width: 1140, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan Folder…") {
                    state.chooseFolderToScan()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(state.isScanning)
            }

            CommandMenu("Scan") {
                Button("Scan Folder…") {
                    state.chooseFolderToScan()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(state.isScanning)

                Divider()

                Button(state.isScanning ? "Stop Scan" : "Rescan Current Location") {
                    if state.isScanning {
                        state.cancelScan()
                    } else {
                        state.startScan()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Stop Scan") {
                    state.cancelScan()
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!state.isScanning)

                Divider()

                Button("Clean Up…") {
                    state.showingCleanupSheet = true
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }

            CommandMenu("Navigate") {
                Button("Overview") {
                    state.sidebarSelection = .overview
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("All Folders") {
                    state.sidebarSelection = .allFolders
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Largest Files") {
                    state.sidebarSelection = .largestFiles
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("Cycle Color Mode") {
                    state.cycleColorMode()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Divider()

                Button("Back") {
                    state.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!state.canGoBack)

                Button("Enclosing Folder") {
                    state.goUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(!state.canGoUp)

                Divider()

                Button("Quick Look") {
                    if let node = state.selectedNode ?? state.currentNode {
                        state.quickLook(node)
                    }
                }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(!(state.selectedNode?.hasRealDiskPath ?? state.currentNode?.hasRealDiskPath ?? false))

                Button("Reveal in Finder") {
                    if let node = state.selectedNode ?? state.currentNode {
                        state.revealInFinder(node)
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!(state.selectedNode?.hasRealDiskPath ?? state.currentNode?.hasRealDiskPath ?? false))

                Button("Copy Path") {
                    if let node = state.selectedNode ?? state.currentNode {
                        state.copyPath(node)
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!(state.selectedNode?.hasRealDiskPath ?? state.currentNode?.hasRealDiskPath ?? false))

                Divider()

                Button("Move to Trash…") {
                    if let node = state.selectedNode {
                        state.confirmMoveToTrash(node)
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!(state.selectedNode?.hasRealDiskPath ?? false))
            }
        }

        MenuBarExtra {
            MenuBarPopoverView()
                .environment(state)
        } label: {
            MenuBarLabelView()
                .environment(state)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}
