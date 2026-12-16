#!/bin/zsh
set -euo pipefail

USER_UID=$(id -u)
PLIST_PATH="$HOME/Library/LaunchAgents/com.langq.clipmac.plist"
APP_DIR="$HOME/Applications/ClipMac.app"

echo "🛑 Stopping ClipMac..."
launchctl bootout "gui/$USER_UID/com.langq.clipmac" 2>/dev/null || true
pkill -x ClipMac 2>/dev/null || true

rm -f "$PLIST_PATH"
rm -rf "$APP_DIR"

echo "✅ ClipMac has been uninstalled (saved clipboard data remains in ~/Library/Application Support/ClipMac if needed)."
