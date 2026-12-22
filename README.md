# Claude Floating Buddies

Small floating bubbles on your Mac that show what each Claude Code session is doing, so you don't have to keep the Claude window open.

![Floating buddies](docs/preview.png)

Each session gets a small pixel mascot in its own color. The color stays the same for as long as the session exists.

| Mascot | Meaning |
| --- | --- |
| Raises and waves its hand | The session needs you |
| Raises its hand, with Allow and Deny buttons | The session wants permission to use a tool |
| Raises its hand, with a button for each answer | Claude is asking you a question |
| Raises its hand, with Approve plan and Keep planning | Claude has a plan for you to review |
| Types at a keyboard, with a thought bubble | Claude is working |
| Rests, with a green check in a speech bubble | Claude is done and waiting for your next message |

Bubbles stay small and sit together in a little office building. Hover over one to see the folder name and the full message.

You can answer permission requests, answer Claude's questions, and approve plans from the bubble. You don't have to switch back to Claude.

There is also a menu bar icon that counts the sessions that need you, a dashboard of every session from the last day, and a button to start a new buddy.

Not made by or affiliated with Anthropic.

## Requirements

- macOS 13 or later (tested on macOS 27)
- Claude Code, in the desktop app or the terminal
- Xcode command line tools, for `swiftc` (`xcode-select --install`)
- `jq`, which is built into macOS 15 and later (`brew install jq` on older versions)

## Install

```bash
git clone https://github.com/jamiekunnappally/claude-floating-buddies.git
cd claude-floating-buddies
./install.sh
```

The installer:

- builds the app to `~/Applications/ClaudeBuddies.app`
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

- Hover over a bubble to see the folder name and the full message. Bubbles open toward the middle of the screen, so on the left side they open to the right.
- Click a bubble to open that session in the Claude app. For terminal sessions, it brings the terminal app the session runs in (Terminal, iTerm, VS Code and others) to the front. It can't pick the exact tab or window.
- Drag the office to move all the bubbles in it at once.
- While the office is open, drag either bottom corner, or a side wall, to make it wider. A ↔ shows when you hover over a corner. The bubbles inside stretch to fill it and show each buddy's name and message. Right-click the office and choose **Make the office narrow again** to undo.
- Drag a bubble out of the office to move it on its own. It stays where you put it, even after a restart. To put it back, drag it onto the office. The office lights up when it will go inside.
- Hover over the office door and it slides open. Click it to call every bubble back inside.
- Click the office roof to close the office. It shrinks to a small building that hides the bubbles inside, with a lit window in each bubble's color and a red badge counting the ones that need you. Click the roof again to open it.
- Right-click a bubble to rename it, change its color, or put it back in the office. A name shows with the folder name when you hover, and in the menu bar and dashboard. Like the color, it lasts as long as the session. Right-click the office to send it home, choose its home corner, rename it, or change the building. The name goes on the sign, up to 24 characters. Under **Building**, choose **House** (the default) or **Office tower**.
- New bubbles always start in the office.
- The office's home is the bottom-right corner of your main display. To change it, choose **Home corner** from the office's right-click menu or the menu bar, then pick any corner. **Send the office home** puts it back there after you've moved it.
- Click **×** to dismiss a bubble. It shows when you hover.
- Click **Allow** or **Deny** to answer a permission request. The buttons show when you hover.
- When Claude asks a question, hover over the bubble and click an answer. If Claude asks more than one, the next question shows after you answer.
- When Claude has a plan ready, click **Approve plan** to let Claude start, or **Keep planning** to tell Claude you want changes. To read the plan first, click the bubble. That sends the plan to Claude so you can review it there.
- Use the menu bar icon to see all sessions, clear them, put all buddies in the office, or turn off the bubbles or the working bubbles.

### Dashboard

Choose **Dashboard…** from the menu bar icon. It lists every session from the last 24 hours, with what it's doing and how long it has been in that state. Sessions that need you are at the top. Select a session to see its history. Double-click it, or click **Open Session**, to go to it.

### Start a new buddy

Click **New Buddy…** in the dashboard or the menu bar. Pick a folder, type the task, and click **Start**. A new session opens in the Claude app with your task filled in. Press send in Claude to start it.

The folder list shows the folders your sessions used this week. Choose **Choose a folder…** for any other.

## How it works

Claude Code runs the hook script at these points:

| Hook | What it records |
| --- | --- |
| `UserPromptSubmit`, `PostToolUse` | Working |
| `PermissionRequest` | Needs permission, then waits for Allow or Deny |
| `PreToolUse`, for questions and plans only | Question or plan, then waits for your answer |
| `Notification` | Needs you |
| `Stop` | Done |
| `SessionEnd` | Removes the session |

The script writes one small JSON file per session to `~/.claude/waiting/`. The app checks that folder every second. It also adds a line to `~/.claude/waiting/history.jsonl` each time a session changes, for the dashboard.

When you click Allow or Deny, the app writes your answer to a file. The waiting hook reads it and passes it back to Claude Code. Questions and plans work the same way. If you don't click within 60 seconds, the request goes to the normal prompt in Claude. To change the wait, edit `WAIT_SECS` in `~/.claude/menubar/waiting-hook.sh`.

## Privacy

Everything stays on your Mac. The app makes no network requests.

The state files hold the folder name, Claude's notification text, tool names, a short summary of what a tool asks to do (a Bash command or its description, or a file name), and the text and answer choices of any question Claude asks you. Your prompts are never saved. Session files older than 12 hours are deleted. History older than 7 days is deleted. The task you type in **New Buddy** goes only to the Claude app, and is not saved.

## Limitations

- While a permission, question, or plan bubble is waiting, the prompt in Claude may not show until you click or the 60 seconds run out.
- You can only pick one of Claude's answers. To type your own answer, or for questions where you can pick more than one answer, use Claude.
- You can't send Claude a new message from a bubble. That includes the suggested replies the Claude app shows at the end of a turn. Claude Code has no supported way for an outside app to do that.
- The office's home is on your main display. You can drag it, or any bubble, to another display.
- The dashboard can't stop a session or send it a message. Do that in Claude.
- New Buddy fills in the task, but you press send in Claude.

## Troubleshooting

- **No bubbles:** start a new Claude Code session. Hooks only load when a session starts.
- **App not running:** `open ~/Applications/ClaudeBuddies.app`
- **Check the hooks are installed:** `jq '.hooks' ~/.claude/settings.json`
- **See what the hooks are recording:** `ls ~/.claude/waiting/`

## License

MIT
