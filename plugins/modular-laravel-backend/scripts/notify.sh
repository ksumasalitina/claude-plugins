#!/usr/bin/env bash
# Stop + Notification: desktop notification when Claude finishes a turn or needs input.
# Opt out with MODULAR_LARAVEL_NOTIFY=0 in the shell that launches claude.
set -uo pipefail

input="$(cat)"
[[ "${MODULAR_LARAVEL_NOTIFY:-1}" == "0" ]] && exit 0

event="$(jq -r '.hook_event_name // empty' <<<"$input")"
project="$(basename "${CLAUDE_PROJECT_DIR:-$(pwd)}")"

case "$event" in
  Stop)
    title="Claude finished"
    msg="Task done in ${project}."
    sound="Glass"
    ;;
  Notification)
    title="Claude needs your input"
    msg="$(jq -r '.message // "Waiting for you"' <<<"$input") (${project})"
    sound="Ping"
    ;;
  *) exit 0 ;;
esac

send() {
  if command -v terminal-notifier >/dev/null 2>&1; then
    terminal-notifier -title "$title" -message "$msg" -sound "$sound" -group "claude-$project" >/dev/null 2>&1
  elif command -v osascript >/dev/null 2>&1; then
    # Pass text as argv so quotes in the message can't break the AppleScript.
    osascript -e 'on run argv' \
      -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name (item 3 of argv)' \
      -e 'end run' "$title" "$msg" "$sound" >/dev/null 2>&1
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send "$title" "$msg" >/dev/null 2>&1
  fi
}

# Don't hold up Claude while the notification is delivered.
send &
disown 2>/dev/null || true
exit 0
