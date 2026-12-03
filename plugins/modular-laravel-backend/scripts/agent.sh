#!/usr/bin/env bash
# Agent adapter for the hook scripts. Source, don't execute.
#
# Every hook script calls `read_hook_input "$@"` first. It reads the agent's hook JSON from stdin
# and turns it into one canonical, Claude Code-shaped object in $INPUT:
#   { agent, hook_event_name: SessionStart|PreToolUse|PostToolUse|Stop|Notification|<other>,
#     tool_name: Read|Edit|Write|Bash|mcp__<server>__<tool>|<other>,
#     tool_input: { file_path, command, ... }, files: [paths], stop_hook_active, message, cwd }
# The emit_* functions answer in the agent's own format. Rules in the scripts stay agent-neutral.
#
# The agent comes from `--agent <id>` (set in each agent's hook config). Without it the payload is
# sniffed: Grok and Copilot run the Claude plugin's hooks/hooks.json as is, with no flag.
# Ids: claude grok copilot codex cursor gemini antigravity windsurf cline opencode.

AGENT=""
INPUT="{}"
HOOK_ANSWERED=""

# Antigravity treats a plugin hook that prints no JSON as a failed run: answer {} when nothing else was said.
trap '[[ "$AGENT" == "antigravity" && -z "$HOOK_ANSWERED" ]] && echo "{}"' EXIT

detect_agent() { # $1 = raw json
  jq -r '
    if has("toolCall") or has("workspacePaths") or has("conversationId") then "antigravity"
    elif has("hookEventName") or has("promptId") or has("workspaceRoot") then "grok"
    elif has("toolArgs") or has("toolName") or (.tool_name? // "" | test("^(bash|powershell|view|create|edit|str_replace_editor)$")) then "copilot"
    elif (.hook_event_name? // "" | test("^(BeforeTool|AfterTool|AfterAgent|BeforeAgent)$")) then "gemini"
    elif has("cursor_version") or has("conversation_id") then "cursor"
    elif has("turn_id") then "codex"
    elif has("agent_action_name") or has("tool_info") then "windsurf"
    elif has("hookName") or has("taskId") then "cline"
    else "claude" end' <<<"$1" 2>/dev/null || echo claude
}

read_hook_input() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --agent) AGENT="${2:-}"; shift 2 ;;
      --agent=*) AGENT="${1#--agent=}"; shift ;;
      *) shift ;;
    esac
  done
  local raw
  raw="$(cat)"
  [[ -n "$raw" ]] || raw="{}"
  jq -e 'type == "object"' >/dev/null 2>&1 <<<"$raw" || raw="{}"
  [[ -n "$AGENT" ]] || AGENT="$(detect_agent "$raw")"
  INPUT="$(jq -c --arg agent "$AGENT" -f "$(dirname "${BASH_SOURCE[0]}")/normalize.jq" <<<"$raw" 2>/dev/null)" \
    || INPUT="$(jq -nc --arg agent "$AGENT" '{agent: $agent}')"
  # Agents that don't set CLAUDE_PROJECT_DIR: take the project from the payload.
  if [[ -z "${CLAUDE_PROJECT_DIR:-}" ]]; then
    local dir
    dir="${CURSOR_PROJECT_DIR:-${GEMINI_PROJECT_DIR:-}}"
    [[ -n "$dir" ]] || dir="$(jq -r '.cwd // empty' <<<"$INPUT")"
    # Codex runs hooks in the session folder, which may be below the project root.
    [[ -n "$dir" && -d "$dir" ]] && dir="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || echo "$dir")"
    [[ -n "$dir" ]] || dir="$(git rev-parse --show-toplevel 2>/dev/null)"
    [[ -n "$dir" ]] || dir="$(pwd)"
    PROJECT_DIR="$dir"
  fi
}

# Field accessors on the canonical input.
hook_event() { jq -r '.hook_event_name // empty' <<<"$INPUT"; }
# True when the event is $1, or the payload names none (a hand-made test payload: the script's own event).
hook_event_is() { local e; e="$(hook_event)"; [[ -z "$e" || "$e" == "$1" ]]; }
hook_tool()  { jq -r '.tool_name // empty' <<<"$INPUT"; }
hook_field() { jq -r --arg k "$1" '.tool_input[$k] // empty | if type == "string" then . else tojson end' <<<"$INPUT"; }
# Every file the tool call touches, one per line (an apply_patch names several).
hook_files() { jq -r '(.files // []) + [.tool_input.file_path // empty] | unique | .[]' <<<"$INPUT"; }

agent_label() {
  case "$AGENT" in
    claude) echo "Claude" ;; grok) echo "Grok" ;; copilot) echo "Copilot" ;; codex) echo "Codex" ;;
    cursor) echo "Cursor" ;; gemini) echo "Gemini" ;; windsurf) echo "Windsurf" ;; cline) echo "Cline" ;;
    opencode) echo "OpenCode" ;; antigravity) echo "Antigravity" ;; *) echo "The agent" ;;
  esac
}

# ---- Answers ----

# Block a tool call. Ends the script.
emit_deny() { # $1 = reason
  HOOK_ANSWERED=1
  case "$AGENT" in
    gemini|antigravity) jq -nc --arg r "$1" '{decision: "deny", reason: $r}' ;;
    cursor)   jq -nc --arg r "$1" '{permission: "deny", user_message: $r, agent_message: $r}' ;;
    copilot)  jq -nc --arg r "$1" '{permissionDecision: "deny", permissionDecisionReason: $r}' ;;
    cline)    jq -nc --arg r "$1" '{cancel: true, errorMessage: $r}' ;;
    windsurf|opencode) echo "$1" >&2; exit 2 ;;
    # Claude, Grok, Codex (Codex accepts exactly these three fields).
    *) jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}' ;;
  esac
  exit 0
}

# Ask the developer to approve a tool call. Agents that can't ask get a deny that says so.
emit_ask() { # $1 = reason
  case "$AGENT" in
    claude|grok) jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}' ;;
    antigravity) HOOK_ANSWERED=1; jq -nc --arg r "$1" '{decision: "ask", reason: $r}' ;;
    # Cursor enforces ask only for shell and MCP calls; for edits it would let the call through.
    cursor)
      case "$(hook_tool)" in
        Bash|mcp__*) jq -nc --arg r "$1" '{permission: "ask", user_message: $r, agent_message: $r}' ;;
        *) emit_deny "Needs the developer's approval first. $1 Ask the developer; they can make the change or allow it." ;;
      esac ;;
    copilot) jq -nc --arg r "$1" '{permissionDecision: "ask", permissionDecisionReason: $r}' ;;
    *) emit_deny "Needs the developer's approval first. $1 Ask the developer; they can run it themselves or allow it." ;;
  esac
  exit 0
}

# Add text to the agent's context (SessionStart, PostToolUse). Agents with no channel for it get
# nothing (Windsurf: the rules file carries the team rules instead).
emit_context() { # $1 = hook event name, $2 = text
  case "$AGENT" in
    # Antigravity can add context at session start only (PostToolUse answers {}).
    antigravity)
      [[ "$1" == "SessionStart" ]] || return 0
      HOOK_ANSWERED=1; jq -nc --arg c "$2" '{injectSteps: [{systemMessage: {systemMessage: $c}}]}' ;;
    cursor) jq -nc --arg c "$2" '{additional_context: $c}' ;;
    cline)  jq -nc --arg c "$2" '{cancel: false, contextModification: $c}' ;;
    windsurf|opencode) [[ -n "${MODULAR_LARAVEL_VERBOSE:-}" ]] && echo "$2" >&2 ;;
    *) jq -nc --arg e "$1" --arg c "$2" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $c}}' ;;
  esac
  return 0
}

# Keep the agent working at the end of its turn (quality gate). Ends the script.
# Agents that can't be held (Windsurf, Cline, Copilot) get the report on stderr.
emit_stop_block() { # $1 = reason
  case "$AGENT" in
    antigravity) HOOK_ANSWERED=1; jq -nc --arg r "$1" '{decision: "continue", reason: $r}'; exit 0 ;;
    gemini) jq -nc --arg r "$1" '{decision: "deny", reason: $r}'; exit 0 ;;
    cursor) jq -nc --arg r "$1" '{followup_message: $r}'; exit 0 ;;
    cline)  jq -nc --arg r "$1" '{cancel: false, contextModification: $r}'; exit 0 ;;
    windsurf|copilot) echo "$1" >&2; exit 0 ;;
    *) echo "$1" >&2; exit 2 ;; # Claude, Grok, Codex, OpenCode plugin
  esac
}
