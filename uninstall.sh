#!/bin/zsh
set -euo pipefail

USER_UID=$(id -u)
PLIST_PATH="$HOME/Library/LaunchAgents/com.langq.clipmac.plist"
APP_DIR="$HOME/Applications/ClipMac.app"

echo "🛑 Arrêt du service ClipMac..."
launchctl bootout "gui/$USER_UID/com.langq.clipmac" 2>/dev/null || true
pkill -x ClipMac 2>/dev/null || true

rm -f "$PLIST_PATH"
rm -rf "$APP_DIR"

echo "✅ ClipMac a été désinstallé (les données sauvegardées restent dans ~/Library/Application Support/ClipMac si besoin)."
