#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Applications/ClipMac.app"
PLIST_PATH="$HOME/Library/LaunchAgents/com.langq.clipmac.plist"
USER_UID=$(id -u)
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macosx14.0"

echo "🔨 Building ClipMac (all-in-one suite — $ARCH)..."
swiftc -O -swift-version 5 \
    -module-cache-path /tmp/swift-module-cache \
    -target "$TARGET" \
    -framework AppKit -framework SwiftUI -framework Carbon \
    -framework UniformTypeIdentifiers -framework IOKit \
    -framework ApplicationServices -framework ImageIO \
    -framework ScreenCaptureKit -framework Vision \
    -framework AVFoundation \
    "$PROJECT_DIR/Sources/ClipMac/Models.swift" \
    "$PROJECT_DIR/Sources/ClipMac/TextTransforms.swift" \
    "$PROJECT_DIR/Sources/ClipMac/LaunchAgentManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/HotKeyManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/ClipboardMonitor.swift" \
    "$PROJECT_DIR/Sources/ClipMac/KeepAwakeManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/SystemMonitorManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/WindowSnapManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/FinderCutManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/ScreenCaptureManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/AmbientSoundManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/SpeedTestManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/ImageConverterManager.swift" \
    "$PROJECT_DIR/Sources/ClipMac/SuiteSettingsStore.swift" \
    "$PROJECT_DIR/Sources/ClipMac/FloatingPanel.swift" \
    "$PROJECT_DIR/Sources/ClipMac/HubPanelController.swift" \
    "$PROJECT_DIR/Sources/ClipMac/HubView.swift" \
    "$PROJECT_DIR/Sources/ClipMac/OverlaysView.swift" \
    "$PROJECT_DIR/Sources/ClipMac/HistoryView.swift" \
    "$PROJECT_DIR/Sources/ClipMac/AppDelegate.swift" \
    "$PROJECT_DIR/Sources/ClipMac/main.swift" \
    -o /tmp/ClipMac

echo "🎨 Generating app icon..."
swift -module-cache-path /tmp/swift-module-cache \
    -target "$TARGET" \
    "$PROJECT_DIR/scripts/generate_icon.swift" \
    "$PROJECT_DIR/Resources/AppIcon.icns"

echo "📦 Installing $APP_DIR..."
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp /tmp/ClipMac "$APP_DIR/Contents/MacOS/ClipMac"
chmod +x "$APP_DIR/Contents/MacOS/ClipMac"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
codesign --force --deep --identifier com.langq.clipmac --sign - "$APP_DIR"
rm -f /tmp/ClipMac

# Reset old ad-hoc TCC signature (CDHash) so macOS accepts the newly compiled binary
tccutil reset Accessibility com.langq.clipmac 2>/dev/null || true
tccutil reset ScreenCapture com.langq.clipmac 2>/dev/null || true

echo "🚀 Setting up LaunchAgent (start at login)..."
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>Label</key>
    <string>com.langq.clipmac</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP_DIR/Contents/MacOS/ClipMac</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
EOF

pkill -x ClipMac 2>/dev/null || true
launchctl bootout "gui/$USER_UID/com.langq.clipmac" 2>/dev/null || true
launchctl bootstrap "gui/$USER_UID" "$PLIST_PATH" 2>/dev/null || launchctl kickstart -k "gui/$USER_UID/com.langq.clipmac"

echo "✅ ClipMac is installed and running (Click menu bar = Hub • ⌘ + ⇧ + V = Clipboard)!"
