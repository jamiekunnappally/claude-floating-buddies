#!/bin/bash
# Records what each Claude Code session is doing, for the menu bar badge and floating buddies.
# Usage (from hooks): waiting-hook.sh notify|permission|question|stop|working|clear   (hook JSON on stdin)
# State: one JSON file per session in ~/.claude/waiting/<session_id>.json
# History: one line per change in ~/.claude/waiting/history.jsonl, for the dashboard (the app keeps 7 days).
# Stored: folder name, Claude's notification text, tool names, and a short summary of what a tool asks
# permission for (Bash description/command or file name). Your prompts are never stored.

export PATH="/usr/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
dir="$HOME/.claude/waiting"
mkdir -p "$dir"
input=$(cat)
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -z "$sid" ] && exit 0
file="$dir/$sid.json"
now=$(date +%s)

history="$dir/history.jsonl"
prev_kind=""; since=$now; prev_state_since=$now
if [ -f "$file" ]; then
  prev_kind=$(jq -r '.kind // empty' "$file" 2>/dev/null)
  since=$(jq -r '.since // .ts // empty' "$file" 2>/dev/null); [ -z "$since" ] && since=$now
  prev_state_since=$(jq -r '.state_since // .ts // empty' "$file" 2>/dev/null); [ -z "$prev_state_since" ] && prev_state_since=$now
fi

write() { # $1 kind, $2 message; optional env REQ (request id) and DETAIL
  # host_session: the Claude desktop app's id for this session, so a click can open it.
  # state_since: when the session entered this state (unchanged while the state stays the same).
  local state_since=$now
  [ "$1" = "$prev_kind" ] && state_since=$prev_state_since
  printf '%s' "$input" | jq -c --arg kind "$1" --arg msg "$2" --argjson ts "$now" --argjson since "$since" \
    --argjson state_since "$state_since" \
    --arg req "${REQ:-}" --arg detail "${DETAIL:-}" --arg host "${CLAUDE_CODE_HOST_SESSION_ID:-}" --arg app "$term_app" \
    --argjson questions "${QJSON:-null}" \
    '{session_id, cwd: (.cwd // ""), kind: $kind, message: $msg, ts: $ts, since: $since, state_since: $state_since}
     + (if $host != "" then {host_session: $host} else {} end)
     + (if $app != "" then {term_app: $app} else {} end)
     + (if $req != "" then {request: $req} else {} end)
     + (if $detail != "" then {detail: $detail} else {} end)
     + (if $questions != null then {questions: $questions} else {} end)' > "$file.tmp" && mv "$file.tmp" "$file"
  jq -c '{ts, session_id, cwd, kind, message} + (if .host_session then {host_session} else {} end)
         + (if .term_app then {term_app} else {} end)
         + (if .detail then {detail} else {} end)' "$file" >> "$history"
}

# Terminal sessions: which app they run in (Terminal, iTerm, VS Code, ...), so a click can bring it to the front.
term_app=""
if [ -z "${CLAUDE_CODE_HOST_SESSION_ID:-}" ]; then
  term_app="${__CFBundleIdentifier:-}"
  if [ -z "$term_app" ]; then
    case "${TERM_PROGRAM:-}" in
      Apple_Terminal) term_app=com.apple.Terminal ;;
      iTerm.app) term_app=com.googlecode.iterm2 ;;
      vscode) term_app=com.microsoft.VSCode ;;
      ghostty) term_app=com.mitchellh.ghostty ;;
      WezTerm) term_app=com.github.wez.wezterm ;;
      WarpTerminal) term_app=dev.warp.Warp-Stable ;;
    esac
  fi
fi

WAIT_SECS=${BUBBLE_WAIT_SECS:-60}   # how long a permission bubble waits for Allow/Deny before falling back to the app's prompt

case "$1" in
  notify)
    ntype=$(printf '%s' "$input" | jq -r '.notification_type // empty')
    # The idle reminder after Claude finishes shouldn't turn a "done" bubble into a raised hand.
    [ "$ntype" = "idle_prompt" ] && [ "$prev_kind" = "done" ] && exit 0
    msg=$(printf '%s' "$input" | jq -r '.message // "Needs your input"')
    # Claude Code reports questions and plan approval as "permission to use <tool>". Say what they are.
    case "$msg" in
      *AskUserQuestion*) msg="Claude is asking you a question" ;;
      *ExitPlanMode*) msg="Claude has a plan for you to review" ;;
    esac
    write input "$msg" ;;
  permission)
    tool=$(printf '%s' "$input" | jq -r '.tool_name // "a tool"')
    # Questions and plans need your answer in Claude, so never offer Allow/Deny for them.
    case "$tool" in
      AskUserQuestion) write input "Claude is asking you a question"; exit 0 ;;
      ExitPlanMode) write input "Claude has a plan for you to review"; exit 0 ;;
    esac
    # Short summary of what the tool wants to do: Bash description/command, or the file name.
    DETAIL=$(printf '%s' "$input" | jq -r '.tool_input // {} |
      if .description then .description
      elif .command then .command
      elif .file_path then (.file_path | split("/") | last)
      elif .url then .url
      else "" end | tostring | .[0:140]')
    REQ="$now-$$"
    answer="$dir/$sid.answer"
    rm -f "$answer"
    REQ=$REQ DETAIL=$DETAIL write permission "Wants to use $tool"

    # Wait for a click in the floating agent. The app writes {"request": ..., "decision": "allow"|"deny"}.
    for _ in $(seq 1 $((WAIT_SECS * 2))); do
      sleep 0.5
      [ -f "$answer" ] || continue
      got=$(jq -r --arg r "$REQ" 'select(.request == $r) | .decision' "$answer" 2>/dev/null)
      [ -z "$got" ] && continue
      rm -f "$answer"
      now=$(date +%s)
      if [ "$got" = "allow" ]; then
        write working "Allowed $tool from the bubble"
        echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
      else
        write working "Denied $tool from the bubble"
        echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user denied this from the floating agent."}}}'
      fi
      exit 0
    done
    # No click: hand back to the normal prompt in the Claude app.
    now=$(date +%s)
    write input "Waiting for you in the Claude app ($tool)" ;;
  question)
    # PreToolUse for AskUserQuestion and ExitPlanMode: offer the choices in the bubble, and answer for you if you click one.
    # With no click in time, print nothing, so Claude asks you in the app as usual.
    tool=$(printf '%s' "$input" | jq -r '.tool_name // empty')
    REQ="$now-$$"
    answer="$dir/$sid.answer"
    rm -f "$answer"
    if [ "$tool" = "AskUserQuestion" ]; then
      # Buttons only for single-choice questions. Questions where you can pick several go to the app.
      ok=$(printf '%s' "$input" | jq '(.tool_input.questions // []) | length > 0 and all(.multiSelect != true)')
      [ "$ok" = "true" ] || exit 0
      QJSON=$(printf '%s' "$input" | jq -c '[.tool_input.questions[] | {question, header: (.header // ""), options: [.options[].label]}]')
      first=$(printf '%s' "$input" | jq -r '.tool_input.questions[0].question | .[0:300]')
      REQ=$REQ QJSON=$QJSON write question "$first"
    elif [ "$tool" = "ExitPlanMode" ]; then
      REQ=$REQ write plan "Claude has a plan for you to review"
    else
      exit 0
    fi

    # Wait for a click. The app writes {"request": ..., "decision": "answer"|"approve"|"keep"|"app", "answers": {...}}.
    for _ in $(seq 1 $((WAIT_SECS * 2))); do
      sleep 0.5
      [ -f "$answer" ] || continue
      got=$(jq -r --arg r "$REQ" 'select(.request == $r) | .decision' "$answer" 2>/dev/null)
      [ -z "$got" ] && continue
      now=$(date +%s)
      case "$got" in
        answer)
          # Only answers that match the options Claude offered.
          answers=$(jq -c '.answers // {}' "$answer")
          rm -f "$answer"
          valid=$(printf '%s' "$input" | jq --argjson a "$answers" '
            [.tool_input.questions[] | . as $q | ($a[$q.question] // null) as $v | $v != null and ([$q.options[].label] | index($v)) != null] | all')
          [ "$valid" = "true" ] || { write input "Waiting for you in the Claude app"; exit 0; }
          write working "Answered from the bubble"
          printf '%s' "$input" | jq -c --argjson a "$answers" \
            '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", updatedInput: (.tool_input + {answers: $a})}}' ;;
        approve)
          rm -f "$answer"
          write working "Plan approved from the bubble"
          printf '%s' "$input" | jq -c '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", updatedInput: .tool_input}}' ;;
        keep)
          rm -f "$answer"
          write working "Kept planning, from the bubble"
          echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"The user chose to keep planning. Ask them what they would like to change."}}' ;;
        *)
          rm -f "$answer"   # "app": answer in Claude instead
          write input "Waiting for you in the Claude app" ;;
      esac
      exit 0
    done
    # No click: Claude asks in the app as usual.
    now=$(date +%s)
    write input "Waiting for you in the Claude app"
    exit 0 ;;
  stop)
    write done "Finished, waiting for you" ;;
  working)
    tool=$(printf '%s' "$input" | jq -r '.tool_name // empty')
    if [ -n "$tool" ]; then write working "Working… (last: $tool)"; else write working "Working…"; fi ;;
  clear)
    printf '%s' "$input" | jq -c --argjson ts "$now" --arg host "${CLAUDE_CODE_HOST_SESSION_ID:-}" \
      '{ts: $ts, session_id, cwd: (.cwd // ""), kind: "ended", message: "Session ended"}
       + (if $host != "" then {host_session: $host} else {} end)' >> "$history"
    rm -f "$file" "$dir/$sid.answer" ;;
esac
exit 0
