#!/bin/sh
# Uninstall the Focus Class Fetcher (KDE).
set -eu

SCRIPT_ID="focus-class-fetcher-kde"

systemctl --user disable --now focus-class-fetcher-kde.service 2>/dev/null || true
rm -f "$HOME/.config/systemd/user/focus-class-fetcher-kde.service"
systemctl --user daemon-reload 2>/dev/null || true

rm -f "$HOME/.local/bin/focus-class-fetcher-kde"
rm -rf "$HOME/.local/share/kwin/scripts/$SCRIPT_ID"

if command -v kwriteconfig6 >/dev/null 2>&1; then
    kwriteconfig6 --file kwinrc --group Plugins --key "${SCRIPT_ID}Enabled" false
fi
if command -v qdbus6 >/dev/null 2>&1; then
    qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
fi

printf "Focus Class Fetcher (KDE) uninstalled.\n"
