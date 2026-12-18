#!/bin/bash
# Removes the app, the hook script, the login item, and only these hooks from ~/.claude/settings.json.
set -euo pipefail
export PATH="/usr/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

SETTINGS="$HOME/.claude/settings.json"
# Removes both the current app (ClaudeBuddies) and the one earlier versions installed (ClaudeWaiting).
for name in claudebuddies claudewaiting; do
  launchctl bootout "gui/$(id -u)/local.$name" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/local.$name.plist"
done
pkill -x ClaudeBuddies 2>/dev/null || true
pkill -x ClaudeWaiting 2>/dev/null || true
rm -rf "$HOME/Applications/ClaudeBuddies.app" "$HOME/Applications/ClaudeWaiting.app" "$HOME/.claude/waiting"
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
