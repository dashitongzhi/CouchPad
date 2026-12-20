<div align="center">
  <img src="assets/icon/couchpad-icon-b-1024.png" width="96" height="96" alt="CouchPad Icon" style="border-radius: 22px;" />
  <h1>CouchPad</h1>
  <p><strong>The Last Patch for ADE</strong></p>
  <p>Zero-relay, ultra-low-latency mobile-to-MacBook remote control console — turn your iPhone into a MacBook Force Touch trackpad with a customizable 4×3 shortcut deck.</p>
  <p>
    <a href="README.md">简体中文</a> · <strong>English</strong>
  </p>
  <p>
    <code>iOS (Flutter + Swift Native)</code> ·
    <code>macOS (Rust Daemon + Menu Bar App)</code> ·
    <code>USB / AWDL / LAN / BLE</code> ·
    <code>Zero Cloud Relay</code>
  </p>
</div>

---

## Interface Preview

Switch instantly between **Space Black** and **Classic Silver** MacBook Pro hardware finishes — rendered with pure optical luminance layering (zero fake grain), concave scissor-switch keycaps, and a concentric CNC-chamfered Force Touch glass trackpad:

<p align="center">
  <img src="assets/icon/couchpad-mac-realism.png" width="760" alt="CouchPad Space Black & Classic Silver UI Preview" />
</p>

---

## Key Features

### 1. Customizable 4×3 Shortcut Deck + Core Mac Utility Row + Direct Text Input
- **Tetris-like 4×3 Bento Canvas (up to 12 cells)**: Tap the edit button or long-press any keycap to enter inline edit mode — freely drag to move/swap and resize tiles from `1×1` up to `4×3` with strict zero-overlap collision detection.
- **Dedicated Mac Core Utility Row**: Always-accessible `esc`, `tab ⇥`, `space`, `delete ⌫`, `return ⏎`, and an **inverted-T arrow cluster** right under your thumb.
- **Direct Text & Clipboard Send**: Tap the top-bar keyboard button to type arbitrary-length CJK/code/emoji directly at your Mac cursor (losslessly chunked over `CGEvent`) or paste your iPhone clipboard in one tap.
- **Draggable Split Handle**: Drag the center bar to adjust the keyboard-to-trackpad height ratio (`30%–72%`), double-tap to reset, automatically persisted.
- **Declarative Hot-Reload (AI Agent Friendly)**: All shortcuts are driven by `desktop/config.yaml` on your Mac and synced live to your iPhone within **250ms** — no app rebuild required.

### 2. Full macOS Multi-Touch Trackpad + Drag Lock + Graded Haptics
- **One-Handed Palm Rejection**: Ignores accidental left/right/bottom grip touches and enforces a 120ms simultaneous chord window for 2-finger right-click.
- **Dual-Mode Mouse Dragging**: Hold with **1 finger for 0.38s** or **double-tap and hold** to lock left-button dragging (tactile pulse + industrial orange rim + "Drag Lock" HUD pill) for moving windows, selecting text, or dragging files.
- **All 13 macOS Trackpad Gestures**:

| Gesture | macOS Action |
| --- | --- |
| 1-finger slide / tap / double-tap | Move cursor / Left click / Double click |
| **1-finger hold (0.38s)** or **double-tap + hold** | **Left-button drag (move windows / select text)** |
| 2-finger simultaneous tap | Right click |
| 2-finger slide | Smooth inertial 2-axis scrolling (natural scroll toggle) |
| 2-finger pinch / spread | Zoom out / Zoom in (`⌘-` / `⌘+`) |
| 3-finger tap | Look Up (`⌃⌘D`) |
| 3-finger swipe up / down | Mission Control / App Exposé |
| 3-finger swipe left / right | Switch Spaces |
| 4-finger spread / pinch | Show Desktop / Spotlight |

### 3. Dual-Mode Smart Voice Input
- **Mac Microphone Mode**: Live-enumerates all audio input devices connected to your Mac via **CoreAudio** (built-in mic, wireless receivers, virtual audio devices) so you can switch inputs right from your phone; automatically detects your active macOS IME via Carbon TIS and triggers the matching dictation shortcut (Doubao/ABC → `Fn`, WeType → `Left Ctrl`, Chatterfly → `Left Option`, Apple Pinyin → `F5`).
- **iPhone Microphone Mode**: Uses native iOS `SFSpeechRecognizer` for live speech-to-text streaming directly into your Mac's active cursor — ideal from across the room.

### 4. Direct connections and recovery

- Auto prefers USB, then nearby discovery on iPhone, then LAN. A replacement connection must complete pairing before taking over. Reconnect runs after disconnects or missed heartbeats. Tap the device name to retry, switch, or forget a computer.
- The AWDL label identifies Apple Network.framework discovery with `includePeerToPeer`. The system can also route over Wi-Fi. The displayed latency is measured round-trip time.
- iPhone uses usbmuxd. For Android, authorize USB debugging and run `desktop/scripts/android-usb.sh` or `adb reverse tcp:19421 tcp:19420`.
- BLE is optional. Enable it in the tray or pass `--ble`, then select automatic Bluetooth fallback or Bluetooth only on the phone. Use trusted environments. Challenge-response authentication does not encrypt the session.
- [Build the desktop tray](desktop/scripts/README.md) to display the pairing QR code and manage startup at login. Older releases may lack these features.

---

## Download & Quick Start

> **Note**: CouchPad requires installing **both the desktop daemon and a mobile client** (macOS or a source build on Windows, plus iOS or Android on your phone). You can either download the prebuilt packages below or build from source.

### Option 1: Download Prebuilt Packages (Recommended)

Grab the latest installers from [GitHub Releases](https://github.com/dashitongzhi/CouchPad/releases/latest):

| Platform | Package | Notes |
| --- | --- | --- |
| **macOS (Desktop, required)** | `CouchPad-macOS-arm64.dmg` | Drag `CouchPad.app` to Applications; right-click → Open on first launch, grant **Accessibility** permission, and scan the pairing QR code |
| **Android (Mobile)** | `CouchPad-Android.apk` | Install directly; for USB direct mode, run `desktop/scripts/android-usb.sh` after plugging in |
| **iOS (Mobile)** | `CouchPad-iOS.ipa` | Sideload & sign with your Apple ID via AltStore / SideStore / Sideloadly (or build via Xcode below) |

### Option 2: Build from Source

#### 1. Build & Run the Desktop Daemon (macOS)

Prerequisites: [Rust toolchain](https://rustup.rs/), Xcode Command Line Tools (`swiftc`).

```bash
cd desktop

# Compile the macOS AWDL P2P bridge
swiftc -O crates/couchpad-transport/swift/awdl_bridge.swift -o target/release/couchpad-awdl-bridge

# Build and start the Rust daemon
cargo build --release --bin couchpad-daemon
./target/release/couchpad-daemon
```

On first launch, `couchpad-daemon` will automatically:
1. Generate `desktop/config.yaml` with a random 64-char pre-shared token (gitignored);
2. Check macOS Accessibility permission (**System Settings → Privacy & Security → Accessibility**);
3. Render a pairing QR code in your terminal for one-tap mobile pairing.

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

Edit `desktop/config.yaml` and save — changes hot-reload and push to your phone within **250ms**. Supports `open_url`, `hotkey`, `shell` (executed strictly locally by action ID; shell commands are never transmitted to the phone), and `media` actions. Validate config syntax anytime with:

```bash
cd desktop && ./target/release/couchpad-daemon --validate
```

Using an AI Coding Agent (Claude Code, Codex, Antigravity, etc.)? Point it to [AGENTS.md](AGENTS.md) to add, edit, or organize shortcuts for your workflow. Full architecture & protocol details live in [docs/DESIGN.md](docs/DESIGN.md).

---

## Project Structure

```text
CouchPad/
├── desktop/                     # Rust desktop daemon workspace
│   ├── crates/
│   │   ├── couchpad-protocol/   # Binary+JSON hybrid wire protocol & HMAC-SHA256 auth
│   │   ├── couchpad-input/      # macOS CGEvent / CoreAudio / Carbon TIS & Windows input
│   │   ├── couchpad-transport/  # LAN + mDNS / usbmuxd / Swift AWDL Bridge
│   │   └── couchpad-daemon/     # Main daemon, config.yaml hot-reload & session manager
│   ├── scripts/android-usb.sh   # Android adb reverse helper
│   └── config.example.yaml      # Example shortcut configuration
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
- **Windows 10/11 Desktop**: Turnkey single-binary installer, audio input device switching, and unified tray UX;
- **Android Client**: Native streaming speech recognition, zero-script automatic USB forwarding, and signed release builds.

---

## License

This project is licensed under the [MIT License](LICENSE).
