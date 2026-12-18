# Claude Floating Agents

Small floating bubbles on your Mac that show what each Claude Code session is doing, so you don't have to keep the Claude window open.

![Floating agents](docs/preview.png)

Each session gets a small pixel mascot in its own color. The color stays the same for as long as the session exists.

| Mascot | Meaning |
| --- | --- |
| Raises and waves its hand | The session needs you, for example to answer a question |
| Raises its hand, with Allow and Deny buttons | The session wants permission to use a tool |
| Types at a keyboard, with a thought bubble | Claude is working |
| Rests, with a green check in a speech bubble | Claude is done and waiting for your next message |

Bubbles stay small. Hover over one to see the folder name and the full message.

You can answer permission requests from the bubble. You don't have to switch back to Claude.

There is also a menu bar icon that counts the sessions that need you.

Not made by or affiliated with Anthropic.

## Requirements

- macOS 13 or later (tested on macOS 27)
- Claude Code, in the desktop app or the terminal
- Xcode command line tools, for `swiftc` (`xcode-select --install`)
- `jq`, which is built into macOS 15 and later (`brew install jq` on older versions)

## Install

```bash
git clone https://github.com/jamiekunnappally/claude-floating-agents.git
cd claude-floating-agents
./install.sh
```

The installer:

- builds the app to `~/Applications/ClaudeWaiting.app`
- copies the hook script to `~/.claude/menubar/waiting-hook.sh`
- adds hooks to `~/.claude/settings.json` without changing your other settings or hooks, and saves a backup first
- starts the app at login. To skip that, run `./install.sh --no-login`.

The hooks apply to Claude Code sessions you start after installing.

## Uninstall

```bash
./uninstall.sh
```

This removes the app, the hook script, the login item, and only this project's hooks from your settings.

## Using it

- Hover over a bubble to see the folder name and the full message.
- Click a bubble to open that session in the Claude app. For terminal sessions, it brings Claude to the front.
- Drag a bubble to move it. It stays where you put it, even after a restart. New bubbles still stack in the bottom-right corner.
- Right-click a bubble to change its color or put it back in the corner.
- Click **×** to dismiss a bubble. It shows when you hover.
- Click **Allow** or **Deny** to answer a permission request. The buttons show when you hover.
- Use the menu bar icon to see all sessions, clear them, put all bubbles back in the corner, or turn off the bubbles or the working bubbles.

## How it works

Claude Code runs the hook script at these points:

| Hook | What it records |
| --- | --- |
| `UserPromptSubmit`, `PostToolUse` | Working |
| `PermissionRequest` | Needs permission, then waits for Allow or Deny |
| `Notification` | Needs you |
| `Stop` | Done |
| `SessionEnd` | Removes the session |

The script writes one small JSON file per session to `~/.claude/waiting/`. The app checks that folder every second.

When you click Allow or Deny, the app writes your answer to a file. The waiting hook reads it and passes it back to Claude Code. If you don't click within 60 seconds, the request goes to the normal prompt in Claude. To change the wait, edit `WAIT_SECS` in `~/.claude/menubar/waiting-hook.sh`.

## Privacy

Everything stays on your Mac. The app makes no network requests.

The state files hold the folder name, Claude's notification text, tool names, and a short summary of what a tool asks to do (a Bash command or its description, or a file name). Your prompts are never saved. Files older than 12 hours are deleted.

## Limitations

- While a permission bubble is waiting, the prompt in Claude may not show until you click or the 60 seconds run out.
- You can't type replies, answer Claude's questions, or approve plans from a bubble. Claude Code has no supported way for an outside app to do that. These bubbles raise a hand but have no buttons.
- New bubbles appear on your main display. You can drag them to another display.

## Troubleshooting

- **No bubbles:** start a new Claude Code session. Hooks only load when a session starts.
- **App not running:** `open ~/Applications/ClaudeWaiting.app`
- **Check the hooks are installed:** `jq '.hooks' ~/.claude/settings.json`
- **See what the hooks are recording:** `ls ~/.claude/waiting/`

## License

MIT
