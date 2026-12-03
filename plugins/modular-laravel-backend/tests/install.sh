#!/usr/bin/env bash
# Tests scripts/install.sh on a scratch project: install for every agent, re-run (no changes), the installed
# hooks answer as each agent expects, the OpenCode plugin (if node is installed), and an uninstall that
# leaves the project's own files as they were. Usage: bash tests/install.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
I="$PLUGIN/scripts/install.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unset CLAUDE_PROJECT_DIR
export MODULAR_LARAVEL_NOTIFY=0
pass=0; failed=0
ok()   { pass=$((pass + 1)); }
fail() { failed=$((failed + 1)); echo "FAIL $*"; }
check() { # $1 = name, rest = command that must succeed
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then ok; else fail "$name"; fi
}

# A project with the user's own files the installer must keep.
P="$tmp/proj"
mkdir -p "$P/.windsurf" "$P/.agents/skills/pr-ready" "$P/.clinerules/hooks"
git -C "$P" init -q
echo x >"$P/changed.txt"
printf '{\n  "hooks": {\n    "pre_run_command": [{"command": "echo mine"}]\n  }\n}\n' >"$P/.windsurf/hooks.json"
printf '# My agents file\n\nBe nice.\n' >"$P/AGENTS.md"
printf 'vendor/\n' >"$P/.gitignore"
printf 'my own pr-ready\n' >"$P/.agents/skills/pr-ready/SKILL.md"
printf '#!/bin/sh\necho mine\n' >"$P/.clinerules/hooks/TaskStart"
cp -R "$P" "$tmp/orig"

check "install" bash "$I" "$P" --agent all,codex
cp -R "$P" "$tmp/after1"
check "re-run" bash "$I" "$P" --agent all,codex
check "re-run changes nothing" diff -r "$tmp/after1" "$P"

check "user's Windsurf hook kept" jq -e '.hooks.pre_run_command[0].command == "echo mine"' "$P/.windsurf/hooks.json"
check "user's Cline hook kept" grep -q "echo mine" "$P/.clinerules/hooks/TaskStart"
check "user's skill kept" grep -q "my own pr-ready" "$P/.agents/skills/pr-ready/SKILL.md"
check "one AGENTS.md block" test "$(grep -c 'modular-laravel:start' "$P/AGENTS.md")" = 1
check "gitignored" grep -qxF ".modular-laravel/" "$P/.gitignore"

# Windsurf: block = exit 2.
cmd="$(jq -r '.hooks.pre_run_command[1].command' "$P/.windsurf/hooks.json")"
(cd "$P" && echo '{"agent_action_name":"pre_run_command","tool_info":{"command_line":"git push"}}' | sh -c "$cmd" >/dev/null 2>&1)
[[ $? == 2 ]] && ok || fail "windsurf blocks git push"
(cd "$P" && echo '{"agent_action_name":"pre_run_command","tool_info":{"command_line":"ls"}}' | sh -c "$cmd" >/dev/null 2>&1) && ok || fail "windsurf allows ls"

# Cline: {"cancel":true}, from any working directory.
out="$(cd / && echo '{"hookName":"PreToolUse","preToolUse":{"toolName":"read_file","parameters":{"path":".env"}}}' | "$P/.clinerules/hooks/PreToolUse")"
check "cline cancels .env read" jq -e '.cancel == true' <<<"$out"
out="$(cd / && echo '{"hookName":"PreToolUse","preToolUse":{"toolName":"execute_command","parameters":{"command":"ls"}}}' | "$P/.clinerules/hooks/PreToolUse")"
check "cline allows ls" test -z "$out"

# Codex fallback: Claude-shaped deny, found from a subfolder.
mkdir -p "$P/sub"
cmd="$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$P/.codex/hooks.json")"
out="$(cd "$P/sub" && echo '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}' | sh -c "$cmd")"
check "codex hook denies from a subfolder" jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out"
rmdir "$P/sub"

# Antigravity: a plugin copy in .agents/plugins with its own subagent frontmatter; hooks run from its root.
A="$P/.agents/plugins/modular-laravel-backend"
check "antigravity manifest" jq -e '.name == "modular-laravel-backend"' "$A/.antigravity-plugin/plugin.json"
check "antigravity agent model" grep -qx "model: pro" "$A/agents/laravel-reviewer.md"
check "antigravity agent tools" grep -qx "tools: \[read_file, run_command\]" "$A/agents/api-reviewer.md"
check "antigravity agent has no Claude model" bash -c '! grep -rqE "^model: (opus|sonnet|haiku)" "$1/agents"' _ "$A"
cmd="$(jq -r '."modular-laravel-backend".PreToolUse[0].hooks[0].command' "$A/hooks.json")"
out="$(cd "$A" && jq -nc --arg p "$P" '{hookEventName: "PreToolUse", workspacePaths: [$p], toolCall: {name: "run_command", args: {CommandLine: "git push"}}}' | sh -c "$cmd")"
check "antigravity hook denies" jq -e '.decision == "deny"' <<<"$out"

# OpenCode subagents and the review skill for agents without subagents.
check "opencode reviewer can't edit" grep -qx "  edit: deny" "$P/.opencode/agents/laravel-reviewer.md"
check "opencode test-writer can edit" grep -qx "  edit: allow" "$P/.opencode/agents/test-writer.md"
for d in .windsurf/skills .cline/skills .agents/skills; do
  check "review skill in $d" test -f "$P/$d/review-changes/references/migration-reviewer.md"
done

# OpenCode plugin under node (OpenCode itself runs Bun; the plugin only uses node: built-ins).
if command -v node >/dev/null 2>&1; then
  cat >"$tmp/oc.mjs" <<'JS'
const [file, dir] = process.argv.slice(2);
const plugin = (await import(file)).default;
const prompts = [];
const h = await plugin.server({ directory: dir, worktree: dir, client: { session: { prompt: async (x) => prompts.push(x) } } });
const run = async (tool, args) => {
  try { await h['tool.execute.before']({ tool, sessionID: 's' }, { args }); return 'allowed'; } catch { return 'blocked'; }
};
const r = [await run('bash', { command: 'git push' }), await run('bash', { command: 'ls' })];
process.env.MODULAR_LARAVEL_TEST_CMD = 'exit 1';
process.env.MODULAR_LARAVEL_LINT = '0';
await h.event({ event: { type: 'session.idle', properties: { sessionID: 's1' } } });
await h.event({ event: { type: 'session.idle', properties: { sessionID: 's1' } } });
console.log(JSON.stringify({ push: r[0], ls: r[1], prompts: prompts.length, fn: typeof (await plugin({ directory: dir }))['tool.execute.before'] }));
JS
  out="$(node "$tmp/oc.mjs" "$P/.opencode/plugins/modular-laravel.js" "$P")"
  check "opencode plugin blocks, allows, follows up once" jq -e '. == {push: "blocked", ls: "allowed", prompts: 1, fn: "function"}' <<<"$out"
else
  echo "skip: node not installed, OpenCode plugin not tested"
fi

# JSON with comments is refused and left alone.
mkdir -p "$tmp/jsonc/.windsurf"
printf '{\n  // mine\n  "hooks": {}\n}\n' >"$tmp/jsonc/.windsurf/hooks.json"
if bash "$I" "$tmp/jsonc" --agent windsurf >/dev/null 2>&1; then fail "jsonc refused"; else ok; fi
check "jsonc untouched" grep -q "// mine" "$tmp/jsonc/.windsurf/hooks.json"

# Uninstall: back to the original (Windsurf's hooks.json may be reformatted, same JSON).
check "uninstall" bash "$I" "$P" --uninstall
check "uninstall restores files" diff -r -x hooks.json "$tmp/orig" "$P"
check "uninstall restores windsurf hooks" diff <(jq -S . "$tmp/orig/.windsurf/hooks.json") <(jq -S . "$P/.windsurf/hooks.json")

echo "$pass passed, $failed failed"
[[ $failed -eq 0 ]]
