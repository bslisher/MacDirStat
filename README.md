# MacDirStat

A native macOS disk space visualizer and menu bar monitor, inspired by WinDirStat.

[![Platform: macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue.svg)](#install)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Live Site](https://img.shields.io/badge/Landing%20Page-bslisher.github.io%2FMacDirStat-orange.svg)](https://bslisher.github.io/MacDirStat/)

Built to answer why a 1 TB MacBook suddenly has 12 GB free. Usually it's old Xcode simulators, `node_modules` sitting in forgotten git worktrees, or a 24 GB Logic sound library.

---

## Features

- **APFS block scanner** (`CDiskScanner`): Uses `fts_open` with `FTS_XDEV` and `st_blocks * 512` so sparse files (like `Docker.raw`) report allocated disk space, hard links are deduplicated, and mounted volumes don't inflate totals.
- **SwiftUI `Canvas` treemap**: Graph-colored tiles with hover inspection, click selection, double-click navigation, nested sub-tiles, Dark/Light/High Contrast support, and context menu actions (Reveal in Finder, Copy Path, Move to Trash).
- **Menu bar gauge**: Shows remaining space in your menu bar, switches to amber below your threshold, and includes jump links to your largest folders.
- **Readable developer paths**: Maps `CoreSimulator` UUIDs to device names (`iPhone 17 · iOS 27.2`) and puts Simulators, Docker, Xcode, Android Emulators, git worktrees, Caches, and Trash in Quick Jumps.
- **Saved scan snapshots**: Persists your last scan to `~/Library/Application Support/MacDirStat/last-scan.json` so the window opens immediately.
- **Optional cleanup script**: If you have `~/.local/bin/dev-disk-cleanup` supporting `--dry-run` and `--apply`, press `⌘⇧K` to preview and run it in a native sheet.

---

## Install

Requires macOS 15+ and Xcode Command Line Tools (`swift`).

```bash
git clone https://github.com/bslisher/MacDirStat.git
cd MacDirStat
./install.sh
```

`install.sh` runs `swift test`, compiles a release binary, generates the macOS app icon, signs the bundle, installs `/Applications/MacDirStat.app`, and launches it.

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘O` | Scan any folder or external drive |
| `⌘R` | Rescan current location |
| `⌘.` | Stop scan |
| `⌘F` | Filter folders or files |
| `⌘1` / `⌘2` / `⌘3` | Overview / All Folders / Largest Files |
| `⌘⇧M` | Cycle color mode (Folders / Categories / Heat Map) |
| `⌘[` | Back |
| `⌘↑` | Enclosing folder |
| `⌘Y` | Quick Look selected item |
| `⌘⇧R` | Reveal selected item in Finder |
| `⌘⇧C` | Copy path |
| `⌘⌫` | Move selected item to Trash (with confirmation) |
| `⌘⇧K` | Open Developer Disk Cleanup sheet |
| `⌘,` | Settings |

---

## License

MIT. See [LICENSE](LICENSE).
