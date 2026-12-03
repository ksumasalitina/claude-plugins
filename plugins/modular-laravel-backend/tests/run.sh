#!/usr/bin/env bash
# Runs the hook scripts on the payloads in tests/cases.jsonl and checks their answers.
# Each line: {"name", "script", "args": [..], "env": {..}, "input": {...}, "exit": N, "expect": "<jq filter on stdout, must be true>",
#             "stderr": "<substring of stderr>"}. Omit "expect" to require empty stdout.
# Usage: bash tests/run.sh [name-substring]
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
scripts="$here/../scripts"
filter="${1:-}"
pass=0; failed=0

# A scratch project so the scripts don't look at this repo (and Laravel-only hooks stay quiet).
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export CLAUDE_PROJECT_DIR="$tmp" MODULAR_LARAVEL_NOTIFY=0
# A git repo with one changed file, for the Stop quality gate.
git -C "$tmp" init -q && echo x >"$tmp/changed.txt"

while IFS= read -r line; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  name="$(jq -r '.name' <<<"$line")"
  [[ -n "$filter" && "$name" != *"$filter"* ]] && continue
  script="$(jq -r '.script' <<<"$line")"
  args=()
  while IFS= read -r a; do args+=("$a"); done < <(jq -r '.args // [] | .[]' <<<"$line")
  want_exit="$(jq -r '.exit // 0' <<<"$line")"
  expect="$(jq -r '.expect // empty' <<<"$line")"
  want_err="$(jq -r '.stderr // empty' <<<"$line")"

  envs=()
  while IFS= read -r e; do envs+=("$e"); done < <(jq -r '.env // {} | to_entries[] | "\(.key)=\(.value)"' <<<"$line")
  out="$(jq -c '.input' <<<"$line" | env ${envs[@]+"${envs[@]}"} bash "$scripts/$script" ${args[@]+"${args[@]}"} 2>"$tmp/stderr")"
  code=$?
  err="$(cat "$tmp/stderr")"

  problem=""
  [[ "$code" == "$want_exit" ]] || problem="exit $code, want $want_exit"
  if [[ -z "$problem" ]]; then
    if [[ -n "$expect" ]]; then
      jq -e "$expect" >/dev/null 2>&1 <<<"$out" || problem="stdout doesn't match: $expect"
    elif [[ -n "$out" ]]; then
      problem="unexpected stdout"
    fi
  fi
  [[ -z "$problem" && -n "$want_err" && "$err" != *"$want_err"* ]] && problem="stderr lacks: $want_err"

  if [[ -z "$problem" ]]; then
    pass=$((pass + 1))
  else
    failed=$((failed + 1))
    printf 'FAIL %s: %s\n  stdout: %s\n  stderr: %s\n' "$name" "$problem" "$out" "$err"
  fi
done <"$here/cases.jsonl"

echo "$pass passed, $failed failed"
[[ $failed -eq 0 ]]
