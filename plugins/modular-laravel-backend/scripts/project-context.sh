#!/usr/bin/env bash
# SessionStart: team rules for every project, plus a fact sheet for modular Laravel apps.
set -uo pipefail
source "$(dirname "$0")/lib.sh"

cat >/dev/null  # consume stdin

rules="Team rules (modular-laravel-backend plugin, enforced by hooks):
- Never read or modify .env* files (.env.example is fine). If a value is needed, add the key to .env.example and tell the developer what to set.
- Never git commit or push. Draft the commit message / PR description and let the developer run it.
- Ask before adding any dependency (composer require, npm/yarn/pnpm add, editing composer.json/package.json).
- Automation: when a request looks repeatable (same multi-step workflow again, \"always/every time/whenever/never ...\", a correction of a convention, a check that should run automatically), end your reply with one short suggestion of a skill, hook, subagent or CLAUDE.md note, following the suggest-automation skill. Suggest only; build it only after the developer says yes. At most once per topic per session."

if ! is_modular_laravel; then
  if [[ -f "$PROJECT_DIR/artisan" || -z "$(ls -A "$PROJECT_DIR" 2>/dev/null | grep -v '^\.')" ]]; then
    rules="${rules}
- This is not (yet) a modular Laravel app. To set one up, use the project-init skill."
  fi
  jq -n --arg c "$rules" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
  exit 0
fi
cd "$PROJECT_DIR" || exit 0

enabled="$(jq -r 'to_entries | map(select(.value == true) | .key) | join(", ")' modules_statuses.json 2>/dev/null)"
panels="$(ls -d modules/*/Filament/*/ 2>/dev/null | xargs -n1 basename 2>/dev/null | grep -vE '^(Resources|Tables|Traits|Form|Exports|Auth)$' | sort -u | paste -sd, - | sed 's/,/, /g')"

if grep -q '"pestphp/pest"' composer.json 2>/dev/null; then runner="Pest"; else runner="PHPUnit"; fi
if has_modules_suite; then suite="yes (modules/*/Tests)"; else suite="no — tests in modules/*/Tests are not run"; fi
if sail_running; then sail="running (use ./vendor/bin/sail artisan)"; else sail="not running (host php artisan)"; fi
laravel="$(jq -r '.require["laravel/framework"] // "?"' composer.json 2>/dev/null)"
filament="$(jq -r '.require["filament/filament"] // empty' composer.json 2>/dev/null)"

ctx="${rules}

modular Laravel project.
- Laravel ${laravel}${filament:+, Filament ${filament}}; code lives in modules/ (nwidart). Enabled modules: ${enabled:-none}.
- Filament panel folders: ${panels:-none found}.
- Tests: ${runner}; Modules testsuite: ${suite}.
- Sail: ${sail}.
- Conventions: declare(strict_types=1); V1 subfolders; columns via {Entity}Fields enum (->attribute(), ::table(), ::model()); en + nl translations in Lang/V1.
- PRs target develop; conventional commit prefixes."

jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
