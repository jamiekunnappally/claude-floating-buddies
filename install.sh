#!/bin/bash
# Builds the app, installs the hook script, and adds the hooks to ~/.claude/settings.json.
# Usage: ./install.sh [--no-login]   (--no-login: don't start the app at login)
set -euo pipefail
export PATH="/usr/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

REPO="$(cd "$(dirname "$0")" && pwd)"
HOOK_DIR="$HOME/.claude/menubar"
HOOK="$HOOK_DIR/waiting-hook.sh"
APP="$HOME/Applications/ClaudeBuddies.app"
SETTINGS="$HOME/.claude/settings.json"
AGENT="$HOME/Library/LaunchAgents/local.claudebuddies.plist"
LOGIN=1
[ "${1:-}" = "--no-login" ] && LOGIN=0

command -v swiftc >/dev/null || { echo "swiftc not found. Install the Xcode command line tools: xcode-select --install"; exit 1; }
command -v jq >/dev/null || { echo "jq not found. Install it with: brew install jq"; exit 1; }

echo "Installing hook script to $HOOK"
mkdir -p "$HOOK_DIR"
cp "$REPO/hooks/waiting-hook.sh" "$HOOK"
chmod +x "$HOOK"

# Earlier versions installed the app as ClaudeWaiting. Remove it, and keep its settings (colors, positions, office).
OLD_APP="$HOME/Applications/ClaudeWaiting.app"
OLD_AGENT="$HOME/Library/LaunchAgents/local.claudewaiting.plist"
if [ -d "$OLD_APP" ] || [ -f "$OLD_AGENT" ]; then
  echo "Replacing the old ClaudeWaiting app"
  launchctl bootout "gui/$(id -u)/local.claudewaiting" 2>/dev/null || true
  pkill -x ClaudeWaiting 2>/dev/null || true
  sleep 1
  if defaults read local.claudewaiting >/dev/null 2>&1 && ! defaults read local.claudebuddies >/dev/null 2>&1; then
    defaults export local.claudewaiting - | defaults import local.claudebuddies -
  fi
  rm -rf "$OLD_APP"
  rm -f "$OLD_AGENT"
fi

echo "Building $APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/ClaudeBuddies" "$REPO"/src/*.swift
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ClaudeBuddies</string>
<key>CFBundleIdentifier</key><string>local.claudebuddies</string>
<key>CFBundleExecutable</key><string>ClaudeBuddies</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
EOF

echo "Adding hooks to $SETTINGS"
mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
jq empty "$SETTINGS" || { echo "$SETTINGS is not valid JSON. Fix it and run again."; exit 1; }
cp "$SETTINGS" "$SETTINGS.bak-$(date +%Y%m%d-%H%M%S)"
# Removes any earlier copy of these hooks, keeps everything else, then adds ours.
jq --arg h "$HOOK" '
  def ours: (.hooks // []) | any(.command | tostring | contains("waiting-hook.sh"));
  def add(ev; arg; t): .hooks[ev] = ((.hooks[ev] // []) | map(select(ours | not)))
      + [{hooks: [{type: "command", command: "\($h) \(arg)", timeout: t}]}];
  def addm(ev; m; arg; t): .hooks[ev] = ((.hooks[ev] // []) | map(select(ours | not)))
      + [{matcher: m, hooks: [{type: "command", command: "\($h) \(arg)", timeout: t}]}];
  .hooks = (.hooks // {})
  | add("Notification"; "notify"; 5)
  | add("PermissionRequest"; "permission"; 75)
  | add("Stop"; "stop"; 5)
  | add("UserPromptSubmit"; "working"; 5)
  | add("PostToolUse"; "working"; 5)
  | add("SessionEnd"; "clear"; 5)
  | addm("PreToolUse"; "AskUserQuestion|ExitPlanMode"; "question"; 75)
' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"

pkill -x ClaudeBuddies 2>/dev/null || true
sleep 1

if [ "$LOGIN" = 1 ]; then
  echo "Starting at login via $AGENT"
  mkdir -p "$(dirname "$AGENT")"
  cat > "$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.claudebuddies</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$APP</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
EOF
  launchctl bootout "gui/$(id -u)/local.claudebuddies" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$AGENT"
else
  open "$APP"
fi

echo
echo "Done. Hooks apply to Claude Code sessions started from now on."
