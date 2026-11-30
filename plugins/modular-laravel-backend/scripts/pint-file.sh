#!/usr/bin/env bash
# PostToolUse (Edit|Write|MultiEdit): format the edited PHP file with the project's pint.json.
set -uo pipefail
source "$(dirname "$0")/lib.sh"

input="$(cat)"
is_modular_laravel || exit 0

file="$(jq -r '.tool_input.file_path // empty' <<<"$input")"
[[ "$file" == *.php ]] || exit 0
[[ -f "$file" ]] || exit 0
case "$file" in
  */vendor/*|*/bootstrap/cache/*|*/storage/*|*.blade.php) exit 0 ;;
esac

pint="$(pint_cmd)"
[[ -n "$pint" ]] || exit 0

rel="$(rel_path "$file")"
before="$(shasum "$file" | cut -d' ' -f1)"
out="$(cd "$PROJECT_DIR" && $pint "$rel" 2>&1)"
status=$?

if [[ $status -ne 0 ]]; then
  jq -n --arg msg "pint failed on $rel (exit $status):
$(tail -n 20 <<<"$out")" \
    '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $msg}}'
  exit 0
fi

if [[ "$(shasum "$file" | cut -d' ' -f1)" != "$before" ]]; then
  jq -n --arg msg "pint reformatted $rel. Re-read the file before editing it again." \
    '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $msg}}'
fi
exit 0
