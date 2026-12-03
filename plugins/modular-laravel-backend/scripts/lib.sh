#!/usr/bin/env bash
# Shared helpers for modular-laravel-backend hook scripts. Source, don't execute.

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"  # agent.sh refines this from the hook payload

# The team rules (rules/team-rules.md without its frontmatter and comment header).
team_rules() {
  awk 'NR == 1 && /^---$/ { fm = 1; next } fm && /^---$/ { fm = 0; next } fm { next }
       /^<!--/ { c = 1 } c { if (/-->$/) c = 0; next } { print }' \
    "$(dirname "${BASH_SOURCE[0]}")/../rules/team-rules.md"
}

# True when the current project is a modular Laravel app.
is_modular_laravel() {
  [[ -f "$PROJECT_DIR/artisan" && -f "$PROJECT_DIR/modules_statuses.json" ]]
}

# True when this project's Sail / compose containers are running.
sail_running() {
  [[ -x "$PROJECT_DIR/vendor/bin/sail" ]] || return 1
  command -v docker >/dev/null 2>&1 || return 1
  [[ -n "$(cd "$PROJECT_DIR" && docker compose ps -q --status running 2>/dev/null)" ]]
}

# Prints the command prefix used to run artisan: "./vendor/bin/sail artisan" or "php artisan".
artisan_cmd() {
  if sail_running; then echo "./vendor/bin/sail artisan"; else echo "php artisan"; fi
}

# Prints the command used to run pint. Pint is pure PHP, so prefer the host when php exists.
pint_cmd() {
  if command -v php >/dev/null 2>&1 && [[ -f "$PROJECT_DIR/vendor/bin/pint" ]]; then
    echo "./vendor/bin/pint"
  elif sail_running; then
    echo "./vendor/bin/sail pint"
  fi
}

# Path relative to the project dir (sail needs relative paths).
rel_path() {
  local p="$1"
  echo "${p#"$PROJECT_DIR"/}"
}

has_modules_suite() {
  [[ -f "$PROJECT_DIR/phpunit.xml" ]] && grep -q '<testsuite name="Modules"' "$PROJECT_DIR/phpunit.xml"
}

# Prints the command used to run plain PHP (host php, else sail php).
php_cmd() {
  if command -v php >/dev/null 2>&1; then echo "php"
  elif sail_running; then echo "./vendor/bin/sail php"
  fi
}
