#!/usr/bin/env bash
# Stop: before the agent may say "done", lint and test what changed. On failure keep the agent working so it
# fixes it (where the agent allows that; see emit_stop_block in agent.sh).
#   Lint  (changed PHP files): php -l, pint --test, phpstan/larastan if configured.
#   Tests: php artisan test for the touched modules/*/Tests (whole Modules suite if files outside
#          modules/ changed).
# Per-repo overrides (e.g. "env" in .claude/settings.json), these also work outside Laravel repos:
#   MODULAR_LARAVEL_LINT_CMD / MODULAR_LARAVEL_TEST_CMD   replace the default lint / test command
#   MODULAR_LARAVEL_LINT=0 / MODULAR_LARAVEL_TESTS=0 / MODULAR_LARAVEL_PHPSTAN=0   switch a step off
set -uo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/agent.sh"

read_hook_input "$@"
hook_event_is Stop || exit 0

# Never loop: if we already blocked once this turn, let the agent stop.
[[ "$(jq -r '.stop_hook_active' <<<"$INPUT")" == "true" ]] && exit 0

custom="${MODULAR_LARAVEL_LINT_CMD:-}${MODULAR_LARAVEL_TEST_CMD:-}"
is_modular_laravel || [[ -n "$custom" ]] || exit 0

cd "$PROJECT_DIR" || exit 0
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

changed="$( { git diff --name-only HEAD 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null; } | sort -u)"
[[ -n "$changed" ]] || exit 0

php_files=()
while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  case "$f" in vendor/*|bootstrap/cache/*|storage/*|*.blade.php) continue ;; esac
  php_files+=("$f")
done < <(grep -E '\.php$' <<<"$changed")

failures=""
fail() { failures="${failures}
### $1
$(tail -n 40 <<<"$2")
"; }

run_step() { # $1 = label, rest = command
  local label="$1"; shift
  local out
  out="$("$@" 2>&1)" || fail "$label failed ($*)" "$out"
}

# Like run_step, but an empty test run (PHPUnit "No tests executed!", Pest "No tests found.",
# missing test directory) is not a failure: there is simply nothing to run yet.
run_tests() {
  local label="$1"; shift
  local out
  out="$("$@" 2>&1)" && return 0
  grep -qiE 'No tests (executed|found)|Test (directory|file) .* not found' <<<"$out" \
    && ! grep -qiE '(^|[^a-z])(failures?|errors?):|FAILED|Tests:.*failed' <<<"$out" && return 0
  fail "$label failed ($*)" "$out"
}

# True when any of the given directories contains at least one test file.
has_test_files() {
  local d
  for d in "$@"; do
    [[ -d "$d" ]] || continue
    [[ -n "$(find "$d" -type f -name '*Test.php' -print -quit 2>/dev/null)" ]] && return 0
  done
  return 1
}

# ---- Lint ----
if [[ "${MODULAR_LARAVEL_LINT:-1}" != "0" ]]; then
  if [[ -n "${MODULAR_LARAVEL_LINT_CMD:-}" ]]; then
    run_step "Lint" bash -c "$MODULAR_LARAVEL_LINT_CMD"
  elif is_modular_laravel && [[ ${#php_files[@]} -gt 0 ]]; then
    php="$(php_cmd)"
    if [[ -n "$php" ]]; then
      syntax=""
      for f in "${php_files[@]}"; do
        # shellcheck disable=SC2086
        o="$($php -l "$f" 2>&1)" || syntax="${syntax}${o}
"
      done
      [[ -n "$syntax" ]] && fail "PHP syntax errors" "$syntax"
    fi
    pint="$(pint_cmd)"
    if [[ -n "$pint" ]]; then
      # shellcheck disable=SC2086
      run_step "Pint (code style)" $pint --test "${php_files[@]}"
    fi
    if [[ "${MODULAR_LARAVEL_PHPSTAN:-1}" != "0" && -f vendor/bin/phpstan && -n "$php" ]] \
       && ls phpstan.neon phpstan.neon.dist phpstan.dist.neon >/dev/null 2>&1; then
      # shellcheck disable=SC2086
      run_step "PHPStan / Larastan" $php -d memory_limit=2G vendor/bin/phpstan analyse --no-progress --error-format=raw -- "${php_files[@]}"
    fi
  fi
fi

# ---- Tests ----
if [[ "${MODULAR_LARAVEL_TESTS:-1}" != "0" ]]; then
  if [[ -n "${MODULAR_LARAVEL_TEST_CMD:-}" ]]; then
    run_tests "Tests" bash -c "$MODULAR_LARAVEL_TEST_CMD"
  elif is_modular_laravel && [[ ${#php_files[@]} -gt 0 ]]; then
    if ! has_modules_suite; then
      echo "modular-laravel-backend: phpunit.xml has no 'Modules' testsuite, module tests skipped (use the module-tests skill to add it)." >&2
    else
      php_changed="$(printf '%s\n' "${php_files[@]}")"
      dirs=()
      while IFS= read -r m; do
        # Only modules that actually have tests; an empty Tests/ dir makes the runner exit non-zero.
        has_test_files "modules/$m/Tests" && dirs+=("modules/$m/Tests")
      done < <(grep -oE '^modules/[^/]+' <<<"$php_changed" | cut -d/ -f2 | sort -u)

      target=""
      if grep -qvE '^modules/' <<<"$php_changed"; then
        # config, routes, app/ changed -> whole suite, if there is anything in it
        has_test_files modules/*/Tests && target="--testsuite=Modules"
      elif [[ ${#dirs[@]} -gt 0 ]]; then
        target="${dirs[*]}"
      fi
      if [[ -n "$target" ]]; then
        artisan="$(artisan_cmd)"
        # shellcheck disable=SC2086
        run_tests "Module tests" $artisan test $target
      fi
    fi
  fi
fi

if [[ -n "$failures" ]]; then
  emit_stop_block "Lint/tests failed on the files changed in this repo. Fix them before saying you're done:
$failures"
fi
exit 0
