#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/../dist/macos"
app="$out/LazyDeck.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
icon_src="$PWD/../assets/icon/lazydeck-icon-b-1024.png"

cargo build --locked --release --target-dir target -p lazydeck-daemon
mkdir -p "$bin" "$res"
install -m 755 target/release/lazydeck-daemon "$bin/"
swiftc -O -target "$(uname -m)-apple-macosx13.0" crates/lazydeck-transport/swift/awdl_bridge.swift -o target/release/lazydeck-awdl-bridge
install -m 755 target/release/lazydeck-awdl-bridge "$bin/"
swiftc -O -target "$(uname -m)-apple-macosx13.0" scripts/ControlCenterView.swift scripts/Tray.swift -o "$bin/LazyDeck"

if [ -f "$icon_src" ]; then
    tmp_iconset="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$tmp_iconset"
    for sz in 16 32 128 256 512; do
        sips -z "$sz" "$sz" "$icon_src" --out "$tmp_iconset/icon_${sz}x${sz}.png" >/dev/null
        sz2=$((sz * 2))
        sips -z "$sz2" "$sz2" "$icon_src" --out "$tmp_iconset/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$tmp_iconset" -o "$res/AppIcon.icns"
    rm -rf "$(dirname "$tmp_iconset")"
fi

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LazyDeck</string>
<key>CFBundleIdentifier</key><string>com.kral.lazydeck.tray</string>
<key>CFBundleName</key><string>LazyDeck</string>
<key>CFBundleDisplayName</key><string>LazyDeck</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>用于通过蓝牙连接附近的 iPhone 发送遥控指令。</string>
<key>NSLocalNetworkUsageDescription</key><string>用于通过局域网或 AWDL 近场直连附近的 iPhone。</string>
<key>NSBonjourServices</key><array><string>_lazydeck._tcp</string></array>
</dict></plist>
PLIST
SIGN_ID="${LAZYDECK_CODESIGN_ID:-}"
if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $2; exit}' || true)"
fi
SIGN_ID="${SIGN_ID:--}"
echo "Signing LazyDeck.app with identity: $SIGN_ID"
for target in "$bin"/lazydeck-{daemon,awdl-bridge} "$app"; do
    codesign --force --sign "$SIGN_ID" "$target"
done
codesign --verify --deep --strict "$app"
echo "$app"
