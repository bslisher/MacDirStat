# MacDirStat

**A native macOS WinDirStat-style disk space visualizer & menu bar monitor — built for developers whose SSDs are mysteriously 99% full.**

[![Platform: macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue.svg)](#install)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Live Site](https://img.shields.io/badge/Landing%20Page-bslisher.github.io%2FMacDirStat-orange.svg)](https://bslisher.github.io/MacDirStat/)

> *"Wait, why do I only have 12 GB left on a 1 TB MacBook?"*
> Spoiler: It's 47 forgotten Xcode simulators, 68 GB of `node_modules` in old git worktrees, and a 24 GB Logic Sound Library you didn't know you owned.

---

## Features

- **Fast C-powered APFS block scanner** (`CDiskScanner`): Uses `fts_open` with `FTS_XDEV` and `st_blocks * 512` so sparse files (like `Docker.raw`) show real on-disk footprint, hard links are deduplicated, and external drives/mounted runtimes never inflate your totals.
- **Native SwiftUI `Canvas` squarified treemap**: Smooth hover inspection, click-to-select, double-click drill-down, subtle nested sub-tiles, full Light Mode / Dark Mode / Increase Contrast support, and right-click context menus (**Reveal in Finder**, **Copy Path**, **Move to Trash…**).
- **Menu bar free-space monitor**: Quietly shows remaining space right in your menu bar (switching to an amber warning icon if free space drops below your configurable threshold) with instant jump links to your biggest folders.
- **Developer-aware labels**: Automatically translates opaque `CoreSimulator` UUID folders into readable device names (`iPhone 17 · iOS 27.2`) and surfaces high-churn dev folders (Simulators, Docker, Xcode, Android Emulators, git worktrees, Caches, Trash) in Quick Jumps.
- **Instant relaunch**: Persists your last scan snapshot in `~/Library/Application Support/MacDirStat/last-scan.json` so the window opens immediately with zero wait.
- **Optional cleanup runner integration**: If you have a `~/.local/bin/dev-disk-cleanup` script supporting `--dry-run` and `--apply`, MacDirStat gives you a native preview-and-run sheet (`⌘⇧K`).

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

MIT — see [LICENSE](LICENSE).
