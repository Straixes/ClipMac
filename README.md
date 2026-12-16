# ClipMac

**ClipMac** is a small, lightweight, native macOS app that brings useful extra features together in a **single menu bar icon** — everything in one place, with no external dependencies and **0% CPU when idle**.

> *Developed with **Gemini** (Google DeepMind) for macOS 14+ (Apple Silicon & Intel).*

---

## Features

Every module can be turned on or off individually in the Hub settings (`⚙︎`).

### In the Hub (click the menu bar icon)
1. **Clipboard History (`⌘ + ⇧ + V`)**
   - Saves text (with RTF/HTML formatting, or paste as plain text with `⇧ + Enter`), images (cached thumbnails), and files.
   - Pin items into custom folders, Quick Look preview (`Space`), quick edit (`⌘E`), and handy text actions (JSON format/minify, whitespace cleanup, URL & `#HEX` / `rgb` color detection).
   - Automatically ignores password managers and cleans up unpinned history after 14 days.
2. **Minimal System Monitor** (`Mach` / `IOKit`, 0% CPU when closed)
   - Live CPU, RAM, SSD, battery, and network speed (`↓ / ↑`), with an option to show compact stats right in the menu bar.
3. **One-Click Internet Speed Test** (built-in Apple `networkQuality`)
   - Measures download (`↓`), upload (`↑`), and ping (`ms`) in one click — fast (~8 s) or full mode, sequential or simultaneous, with 1-click copy.
4. **Keep Awake** (`IOKit`, 0% CPU)
   - Keep your Mac awake for `15 min`, `30 min`, `1 h`, `2 h`, or `Indefinitely`, with a display-awake toggle and `⌥ + Click` shortcut on the menu bar icon.
5. **Offline Focus Background Sounds** (`AVAudioEngine`, 0 MB audio files)
   - Real-time stereo synthesis: **Soft Rain**, **Brown Noise**, **Pink Noise**, and **Ocean Waves**, with volume slider, smooth fade-in/out, and optional auto-stop timer (`15m / 30m / 1h`).
6. **Window Snapping** (`Carbon` + `AXUIElement`)
   - `⌃ + ⌥ + ← / → / ↑ / ↓`: Left / Right / Top / Bottom halves
   - `⌃ + ⌥ + Enter`: Maximize • `⌃ + ⌥ + C`: Center
   - `⌃ + ⌥ + U / I / J / K`: Screen quarters • `⌃ + ⌥ + ⌫`: Restore previous position
   - Screen thirds and configurable window gap (`0 / 6 / 12 px`) in the Hub.
7. **Quick Image Converter & Compressor** (`ImageIO`)
   - Drag and drop (into the Hub or directly onto the menu bar icon), pick files, or convert from clipboard to `JPEG`, `PNG`, `HEIC`, or `WebP`, with optional resizing and `GPS / EXIF` metadata removal.

### In the Background (clean Hub, always ready)
8. **Windows-Style Finder Shortcuts** (`⌘X` / `⌘V` & `⌫`)
   - **Cut & Paste files (`⌘X` then `⌘V`)**: uses native Finder move (`⌘C` → `⌘⌥V`, supports `⌘Z` Undo, press `Esc` to cancel cut).
   - **Delete to Trash (`⌫` / `⌦`)**: moves selected files to Trash (native `⌘⌫`, supports `⌘Z` Undo).
   - Automatically stays out of the way when renaming files, typing in search, *Go to Folder*, or dialogs.
9. **Instant Area Screenshot & Auto-Copy (`⌘ + ⇧ + S`)** (`ScreenCaptureKit` + `Vision`)
   - Freezes the screen instantly (multi-monitor Retina support), lets you drag a live selection box with pixel dimensions (`Space` to move the box, `⇧` for a square), and **automatically copies** the image to your clipboard on release (no Desktop clutter).
   - Hold **`⌥`** when releasing to extract and copy **text via offline OCR** instead of an image.

---

## Install (macOS 14+)

Requires Xcode Command Line Tools (`xcode-select --install`).

```zsh
git clone https://github.com/Straixes/ClipMac.git
cd ClipMac
zsh install.sh
```

The script compiles ClipMac locally for your Mac (`arm64` or `x86_64`), builds the app icon, installs `~/Applications/ClipMac.app`, and sets it up to start automatically at login via `LaunchAgent`.

### macOS Permissions
Depending on which features you use, macOS will ask you to allow ClipMac once in **System Settings → Privacy & Security**:
- **Accessibility**: needed for Window Snapping (`⌃⌥`) and Finder shortcuts (`⌘X`/`⌘V` & `⌫`).
- **Screen Recording**: needed only for area screenshots (`⌘ + ⇧ + S`).

---

## Update & Uninstall

Update after a `git pull`:
```zsh
zsh install.sh
```

Uninstall cleanly:
```zsh
zsh uninstall.sh
```

---

## Contributing & License

Forks, ideas, and Pull Requests are welcome!  
Released under the **[MIT License](LICENSE)** — feel free to use, modify, and share the code however you like.
