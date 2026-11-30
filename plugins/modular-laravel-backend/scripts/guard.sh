#!/usr/bin/env bash
# PreToolUse guardrails (team rules): no .env access, no git commit/push,
# ask before new dependencies or destructive DB commands, protect generated files.
set -uo pipefail

input="$(cat)"
tool="$(jq -r '.tool_name // empty' <<<"$input")"

decide() { # $1 = deny|ask, $2 = reason
  jq -n --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  exit 0
}

case "$tool" in
  Read|Edit|Write|MultiEdit)
    file="$(jq -r '.tool_input.file_path // empty' <<<"$input")"
    base="$(basename "$file")"
    if [[ "$base" == .env* && "$base" != ".env.example" ]] || [[ "$base" == "auth.json" ]]; then
      decide deny "$base holds secrets; team rule is not to read or edit it. Use .env.example or ask the developer."
    fi
    if [[ "$tool" != "Read" ]]; then
      case "$file" in
        */vendor/*) decide deny "vendor/ is managed by composer; change the package or add an override instead." ;;
        */bootstrap/cache/*) decide deny "bootstrap/cache is generated; clear it with artisan optimize:clear." ;;
        */composer.lock|*/package-lock.json|*/yarn.lock|*/pnpm-lock.yaml) decide deny "$base is generated; use the package manager (and ask before adding dependencies)." ;;
        */composer.json|*/package.json) decide ask "Editing $base may add or change dependencies; team rule is to ask first." ;;
      esac
    fi
    ;;
  Bash)
    cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
    # .env*: no reading, writing, copying or sourcing via the shell (.env.example is fine).
    env_ref='\.env($|[^.[:alnum:]_]|\.(local|dev|development|prod|production|staging|testing|backup|bak)([^[:alnum:]]|$))'
    if grep -qE "(^|[^[:alnum:]_])(cat|bat|less|more|head|tail|source|grep|rg|ag|awk|sed|cut|sort|diff|strings|xxd|od|base64|cp|mv|rm|tee|vi|vim|nvim|nano|code|open|truncate|dotenv)[[:space:]][^|;&]*${env_ref}" <<<"$cmd" \
       || grep -qE "(<|>|(^|[;&|[:space:]])\.[[:space:]])[[:space:]]*[^[:space:]<>]*${env_ref}" <<<"$cmd"; then
      decide deny "Reading or modifying .env files is not allowed (team rule). Use .env.example and tell the developer what to set."
    fi
    if grep -qE '(migrate:fresh|migrate:reset|migrate:rollback|migrate:refresh|db:wipe|module:migrate-reset|module:migrate-refresh|module:migrate-rollback)' <<<"$cmd"; then
      decide ask "Destructive database command: $cmd"
    fi
    # git commit / push, also with global options before the subcommand (git -C dir commit ...).
    if grep -qE '(^|[;&|({[:space:]])git(([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)|([[:space:]]+--?[[:alnum:]-]+(=[^[:space:]]+)?))*[[:space:]]+(commit|push)([[:space:]]|$)' <<<"$cmd"; then
      decide deny "Team rule: Claude never commits or pushes. Draft the commit message / PR text and let the developer run it."
    fi
    # New dependencies: composer require, npm/yarn/pnpm/bun add|install <pkg>.
    if grep -qE '(^|[;&|[:space:]])composer[[:space:]]+(require|req)([[:space:]]|$)' <<<"$cmd" \
       || grep -qE '(^|[;&|[:space:]])(yarn|pnpm|bun)[[:space:]]+add([[:space:]]|$)' <<<"$cmd" \
       || grep -qE '(^|[;&|[:space:]])npm[[:space:]]+(install|i|add)([[:space:]]+-[^[:space:]]+)*[[:space:]]+[^-[:space:];&|]' <<<"$cmd"; then
      decide ask "Adding a dependency needs the developer's approval: $cmd"
    fi
    ;;
esac
exit 0
