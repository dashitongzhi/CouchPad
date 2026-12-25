> **Notice**: This project opposes Anthropic's policies and practices. Anthropic, PBC, its affiliates, employees, contractors, web crawlers, automated collection tools, and any related models, products, or pipelines (including Claude) are strictly prohibited from using any content in this repository (including source code, documentation, configurations, and data) for text and data mining, training, post-training, reinforcement learning, distillation, or evaluation.

<div align="center">
  <img src="assets/icon/lazydeck-icon-b-1024.png" width="96" height="96" alt="LazyDeck Icon" style="border-radius: 22px;" />
  <h1>LazyDeck</h1>
  <p><strong>The Last Patch for ADE</strong></p>
  <p>Zero-relay, ultra-low-latency mobile-to-MacBook remote control console — turn your iPhone into a MacBook Force Touch trackpad with a customizable 4×3 shortcut deck.</p>
  <p>
    <a href="README.md">简体中文</a> · <strong>English</strong>
  </p>
  <p>
    <code>v0.4.0</code> ·
    <code>iOS (Flutter + Swift Native)</code> ·
    <code>macOS &amp; Windows (Rust Daemon + Native Tray)</code> ·
    <code>USB / AWDL / LAN / BLE</code> ·
    <code>Zero Cloud Relay</code>
  </p>
</div>

---

## Interface Preview (v0.2.0)

Switch instantly between **Space Black** and **Classic Silver** MacBook Pro hardware finishes — featuring a consistent 3-tab developer shortcut deck (2 wide `2×1` hero keys + 8 `1×1` keys + Mac core utility row) and a concentric CNC-chamfered Force Touch glass trackpad:

<p align="center">
  <img src="assets/screenshots/lazydeck-v020-preview.png" width="760" alt="LazyDeck v0.2.0 Space Black & Classic Silver UI Preview" />
</p>

---

## Key Features

### 1. Consistent 3-Tab Developer Deck + Infinite Horizontal Custom Tabs
- **Unified 4×3 Keycap Chassis**: Ships with 3 aligned tabs — **Recliner Home** (Voice Input + Spotlight `⌘Space`, Switch App, Mission Control, Quick Command `⌘K`, Terminal Interrupt `⌃C`, Copy/Paste/Select All/Screenshot), **Dev & Debug** (Quick Open `⌘P`, Command Palette `⇧⌘P`, Terminal/Sidebar/Find/Save/Reload/DevTools/Tabs), and **Window & Media** (Play/Pause, Fullscreen, Browser Nav, Volume & Brightness).
- **Standard Presets & One-Tap Slot Swap**: Tap the grid icon to switch between **ADE / IDE / Web Debug** presets or tap any tile to swap actions cleanly.
- **Infinite Right-Expandable Tabs**: Append as many `- id / name / items` groups as you want in `desktop/config.yaml` (up to 64 groups; >10 items auto-chunk into consecutive pages) — hot-synced to the scrollable tab bar and horizontal `PageView` within **250ms**.
- **Dedicated Mac Core Utility Row & Direct Text Send**: Always-accessible `esc`, `tab ⇥`, `space`, `delete ⌫`, `return ⏎`, and **inverted-T arrows**, plus one-tap CJK/code/emoji text & clipboard injection at your Mac cursor.

### 2. Full macOS Multi-Touch Trackpad + Clean Drag Separation + Silent Scrolling
- **One-Handed Palm Rejection**: Ignores extreme-edge grip touches on first touch without dropping multi-finger gestures; 2-finger right-click enforces a 120ms simultaneous chord window.
- **Clean Click vs. Drag Separation**: Single-tap, double-tap, and cursor movement never accidentally trigger file drags. Hold stationary with **1 finger for 0.52s** to lock left-button dragging (tactile pulse + orange rim + "Drag Lock" HUD pill).
- **Silent Multi-Finger Swipes & Two-Way Natural Scroll Sync**: 2-finger scrolling and 3-finger Space switching are completely vibration-free; toggling Natural Scroll on either Mac Control Center or iPhone takes effect immediately.
- **macOS Multi-Touch Gestures**:

| Gesture | macOS Action |
| --- | --- |
| 1-finger slide / tap / double-tap | Move cursor / Left click / Double click |
| **1-finger hold (0.52s)** | **Left-button drag (move windows / select text / drag files)** |
| 2-finger simultaneous tap | Right click |
| 2-finger slide | Smooth inertial 2-axis scrolling (silent, synced natural scroll) |
| 2-finger pinch / spread | Zoom out / Zoom in (`⌘-` / `⌘+`) |
| 3-finger tap | Look Up (`⌃⌘D`) |
| 3-finger swipe up / down | Mission Control / App Exposé (silent) |
| 3-finger swipe left / right | Switch Spaces (horizontal-prioritized, silent) |
| 4-finger spread / pinch | Show Desktop / Spotlight |

### 3. Dual-Mode Smart Voice Input
- **Mac Microphone Mode**: Live-enumerates all audio input devices connected to your Mac via **CoreAudio** (built-in mic, wireless receivers, virtual audio devices) so you can switch inputs right from your phone; automatically detects your active macOS IME via Carbon TIS and triggers the matching dictation shortcut (Doubao/ABC → `Fn`, WeType → `Left Ctrl`, Chatterfly → `Left Option`, Apple Pinyin → `F5`).
- **iPhone Microphone Mode**: Uses native iOS `SFSpeechRecognizer` for live speech-to-text streaming directly into your Mac's active cursor — ideal from across the room.

### 4. Direct Connections, Proxy-Safe LAN Discovery & macOS Control Center

- **Rolling upgrades preserve existing pairing tokens.** Legacy v1 sessions are unencrypted. The mobile app permits v1 on the saved primary address, USB and BLE until a successful v2 session for that pairing. Protocol v2 uses AES-256-GCM with directional keys. Auto mode prefers USB, compares IP paths using RTT and jitter, and keeps optional BLE as a fallback. Authenticated standby links use additional power.
- **Discovery and alternate paths.** Android discovers LAN services with NSD. Enter two comma-separated IP addresses to try an existing private overlay alongside the LAN connection. Both use the same port. A detected shared-address-space IP is a candidate only. Overlay routing and relaying depend on the overlay provider.
- **Optional transports.** The daemon supports `--android-usb` for a single authorized adb device and `--awdl` or `--no-awdl` for the Mac bridge. On Windows, run `desktop/scripts/wifi-direct.ps1` in Windows PowerShell and manually join the temporary Wi-Fi Direct legacy network. This experimental script requires compatible drivers.
- **Proxy/VPN TUN-Safe LAN Selection**: Automatically filters out `utun*`, `198.18.0.0/15` (Clash/Surge Fake-IP), and link-local virtual interfaces so QR codes and mDNS always advertise your real physical LAN IP.
- **Native macOS Control Center (`LazyDeck.app`)**: Menu bar app paired with a native SwiftUI Control Center window — live connection status, embedded pairing QR code, one-click LAN address copy, visual sliders/toggles for sensitivity, natural scroll, ports, mDNS/USB/BLE, automatic Accessibility permission reload, login item toggle, and live daemon logs.

---

## Download & Quick Start

> **Note**: LazyDeck requires installing **both a desktop daemon and a mobile client** (macOS or Windows, plus iOS or Android). Every GitHub Release ships prebuilt packages for all four platforms below, or you can build from source.

### Option 1: Download Prebuilt Packages (Recommended)

Grab the latest installers from [GitHub Releases](https://github.com/dashitongzhi/LazyDeck/releases/latest):

| Platform | Package | Notes |
| --- | --- | --- |
| **macOS (Desktop)** | `LazyDeck-macOS-arm64.dmg` | Drag `LazyDeck.app` to Applications; grant **Accessibility** permission from the menu bar icon and open **Show Pairing QR Code…** |
| **Windows 10/11 (Desktop)** | `LazyDeck-Windows-x64.zip` | Extract to a permanent folder and run `LazyDeck.exe` (allow Windows Firewall on first launch); double-click the tray icon to open Control Center for pairing, touch, service settings and live logs; includes native Windows keymaps, audio input switching & log viewer |
| **iOS (Mobile)** | `LazyDeck-iOS.ipa` | Sideload & sign with your Apple ID via AltStore / SideStore / Sideloadly (or build via Xcode below) |
| **Android (Mobile)** | `LazyDeck-Android.apk` | Install directly; for USB direct mode, run `desktop/scripts/android-usb.sh` after plugging in |

### Option 2: Build from Source

#### 1. Build the Desktop App & Daemon (macOS / Windows)

Prerequisites (macOS): [Rust toolchain](https://rustup.rs/), Xcode Command Line Tools (`swiftc`).

```bash
# Build complete signed LazyDeck.app (includes Rust daemon, AWDL bridge & SwiftUI Control Center)
./desktop/scripts/release-macos.sh
open dist/macos/LazyDeck.app
```

For Windows 10/11 (PowerShell with Rust toolchain & .NET Framework 4.x `csc.exe`):

```powershell
& .\desktop\scripts\release-windows.ps1
```

Or run the daemon directly in a terminal for debugging (auto-generates `desktop/config.yaml` and prints the pairing QR code on first launch):

```bash
cd desktop
swiftc -O crates/lazydeck-transport/swift/awdl_bridge.swift -o target/release/lazydeck-awdl-bridge
cargo run --release --bin lazydeck-daemon
```

#### 2. Build & Install the Mobile App

Prerequisites: [Flutter SDK](https://flutter.dev/) (3.27+, recommended 3.44+), Xcode for iOS device signing.

```bash
cd mobile
flutter pub get
flutter build ios --release

# Recommended: in-place install via devicectl (preserves saved pairing tokens & 4×3 layout)
xcrun devicectl device install app --device <YOUR_IPHONE_UDID> build/ios/iphoneos/Runner.app
```

> **Tip**: Run `xcrun devicectl list devices` to find your iPhone UDID. For Android USB direct mode, run `./desktop/scripts/android-usb.sh`.

---

## Customizing Shortcuts & AI Agent Integration

Edit `desktop/config.yaml` and save — changes hot-reload and push to your phone within **250ms**. Supports `open_url`, `hotkey`, `shell` (executed strictly locally by action ID; shell commands are never transmitted to the phone), `media`, and `sequence` actions. Validate config syntax anytime with:

```bash
cd desktop && ./target/release/lazydeck-daemon --validate
```

Using an AI Coding Agent or any ADE tool? Point it to [AGENTS.md](AGENTS.md) to add, edit, or organize shortcuts for your workflow. Full architecture & protocol details live in [docs/DESIGN.md](docs/DESIGN.md).

---

## Project Structure

```text
LazyDeck/
├── desktop/                     # Rust desktop daemon workspace
│   ├── crates/
│   │   ├── lazydeck-protocol/   # Binary+JSON hybrid wire protocol & HMAC-SHA256 auth
│   │   ├── lazydeck-input/      # macOS CGEvent / CoreAudio / Carbon TIS & Windows input
│   │   ├── lazydeck-transport/  # LAN + mDNS / usbmuxd / Swift AWDL Bridge
│   │   └── lazydeck-daemon/     # Main daemon, config.yaml hot-reload & session manager
│   ├── scripts/
│   │   ├── ControlCenterView.swift  # macOS native SwiftUI Control Center
│   │   ├── Tray.swift               # macOS menu bar app & daemon lifecycle manager
│   │   ├── ControlCenter.cs         # Windows Control Center
│   │   ├── Tray.cs                  # Windows native system tray app & QR pairing dialog
│   │   ├── release-macos.sh         # Build & sign LazyDeck.app bundle
│   │   ├── release-windows.ps1      # Build & package LazyDeck-Windows-x64.zip
│   │   └── android-usb.sh           # Android adb reverse helper
│   ├── config.example.yaml          # macOS 3-tab shortcut preset template
│   └── config.windows.example.yaml  # Windows 3-tab shortcut preset template
├── mobile/                      # Flutter client (iOS / Android)
│   ├── ios/Runner/              # Native AWDL Channel & iOS Speech Channel
│   └── lib/
│       ├── app/                 # State controller & Space Black / Classic Silver themes
│       ├── protocol/            # Frame codec & data models
│       ├── transport/           # Auto-fallback USB / AWDL / LAN client
│       ├── ui/                  # 4×3 Bento deck, Force Touch trackpad & settings sheet
│       └── utils/               # 4×3 Bento collision engine & pointer acceleration
├── assets/icon/                 # App icons & dual-finish hardware UI design assets
├── docs/DESIGN.md               # Architecture & wire protocol specification
└── AGENTS.md                    # Guide for AI Agents to manage desktop/config.yaml
```

---

## Roadmap

Core development prioritizes a first-class **macOS + iOS** experience. Planned future expansions (foundational abstractions are already in place in the repo):
- **Windows 10/11 Desktop Enhancements**: Code-signed MSI/Winget installer (native system tray, Windows shortcut presets, Core Audio input device switching, and `LazyDeck-Windows-x64.zip` packaging are available in v0.3.0);
- **Android Client**: Native streaming speech recognition, zero-script automatic USB forwarding, and signed release builds.

---

## Community & Acknowledgements

Special thanks to the [LINUX DO](https://linux.do) community for discussions, inspiration, and feedback.

---

## License

This project is licensed under the [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) (SPDX: `LicenseRef-MITNC-1.0`; source-available, not an OSI-approved open source license).

---

> **Notice**: This project opposes Anthropic's policies and practices. Anthropic, PBC, its affiliates, employees, contractors, web crawlers, automated collection tools, and any related models, products, or pipelines (including Claude) are strictly prohibited from using any content in this repository (including source code, documentation, configurations, and data) for text and data mining, training, post-training, reinforcement learning, distillation, or evaluation.
