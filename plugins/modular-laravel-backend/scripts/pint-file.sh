#!/usr/bin/env bash
# PostToolUse (Edit|Write|MultiEdit): format the edited PHP file with the project's pint.json.
set -uo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/agent.sh"

read_hook_input "$@"
hook_event_is PostToolUse || exit 0
case "$(hook_tool)" in Edit|Write|MultiEdit) ;; *) exit 0 ;; esac
is_modular_laravel || exit 0

pint="$(pint_cmd)"
[[ -n "$pint" ]] || exit 0

notes=""
while IFS= read -r file; do
  [[ "$file" == *.php ]] || continue
  [[ -f "$file" ]] || continue
  case "$file" in
    */vendor/*|*/bootstrap/cache/*|*/storage/*|*.blade.php) continue ;;
  esac

  rel="$(rel_path "$file")"
  before="$(shasum "$file" | cut -d' ' -f1)"
  out="$(cd "$PROJECT_DIR" && $pint "$rel" 2>&1)"
  status=$?

  if [[ $status -ne 0 ]]; then
    notes="${notes}pint failed on $rel (exit $status):
$(tail -n 20 <<<"$out")
"
  elif [[ "$(shasum "$file" | cut -d' ' -f1)" != "$before" ]]; then
    notes="${notes}pint reformatted $rel. Re-read the file before editing it again.
"
  fi
done < <(hook_files)

[[ -n "$notes" ]] && emit_context PostToolUse "${notes%$'\n'}"
exit 0
