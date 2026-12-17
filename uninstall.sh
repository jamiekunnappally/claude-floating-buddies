#!/bin/bash
# Removes the app, the hook script, the login item, and only these hooks from ~/.claude/settings.json.
set -euo pipefail
export PATH="/usr/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

SETTINGS="$HOME/.claude/settings.json"
AGENT="$HOME/Library/LaunchAgents/local.claudewaiting.plist"

launchctl bootout "gui/$(id -u)/local.claudewaiting" 2>/dev/null || true
rm -f "$AGENT"
pkill -x ClaudeWaiting 2>/dev/null || true
rm -rf "$HOME/Applications/ClaudeWaiting.app" "$HOME/.claude/waiting"
rm -f "$HOME/.claude/menubar/waiting-hook.sh"
rmdir "$HOME/.claude/menubar" 2>/dev/null || true

if [ -f "$SETTINGS" ] && command -v jq >/dev/null; then
  cp "$SETTINGS" "$SETTINGS.bak-$(date +%Y%m%d-%H%M%S)"
  jq '
    def ours: (.hooks // []) | any(.command | tostring | contains("waiting-hook.sh"));
    if .hooks then
      .hooks |= (with_entries(.value |= map(select(ours | not))) | with_entries(select(.value | length > 0)))
      | if .hooks == {} then del(.hooks) else . end
    else . end
  ' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
fi

echo "Removed. A backup of your settings was saved next to $SETTINGS."
