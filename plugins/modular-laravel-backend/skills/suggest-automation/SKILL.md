---
name: suggest-automation
description: Decide whether a request should become a reusable skill, hook, subagent or CLAUDE.md note, suggest it in one line, and build it when the developer agrees. Use when a workflow repeats, the developer says "always/every time/whenever/never/from now on", corrects a convention, or asks "can Claude do this automatically".
---

# Suggest a skill or hook

The SessionStart hook asks Claude to watch for automation opportunities. This skill decides **what** to suggest and **how** to build it once the developer says yes.

## 1. Spot the signal
Suggest only when at least one is true:
- The same multi-step workflow was requested before in this session, or the developer says they do it often.
- Rule language: "always", "every time", "whenever", "never", "from now on", "don't forget to".
- The developer corrected a convention Claude got wrong (naming, folder, translation, test style).
- A check that a person currently runs by hand, which could run deterministically (lint, format, regenerate, notify, block).

Do not suggest for one-off tasks, plain questions, or things an existing skill, hook or agent of this plugin already covers (check `skills/`, `agents/`, `hooks/hooks.json` first). If something existing covers it but has a gap, suggest extending it instead.

## 2. Pick the right kind
| The developer wants... | Build a | Why |
|---|---|---|
| Something that must happen every time, without Claude choosing to (format, block, notify, run a check after an edit or at the end of a turn) | **Hook** (`PreToolUse`, `PostToolUse`, `Stop`, `SessionStart`, `UserPromptSubmit`, `Notification`) | Hooks run deterministically; instructions can be forgotten |
| A procedure or body of know-how Claude follows on demand (scaffold X, audit Y, prepare Z) | **Skill** (`SKILL.md`) | Loaded only when relevant; can be invoked as `/name` |
| A heavy, self-contained job whose details shouldn't fill the main conversation (review, exploration, test writing) | **Subagent** (`agents/*.md`) | Own context and model; returns a summary |
| A static fact about one repo (a command, a gotcha, a business rule) | **CLAUDE.md line** | Cheapest; always in context |

## 3. Pick the scope
- **Team-wide, all modular Laravel repos** → this plugin (`claude-plugins/plugins/modular-laravel-backend/`). Bump `version` in `.claude-plugin/plugin.json` and update the README.
- **One repo only** → that repo's `.claude/skills/<name>/SKILL.md`, `.claude/agents/`, or hooks in `.claude/settings.json` with scripts in `.claude/hooks/`. A repo hook script that reminds Claude to use a repo skill (e.g. a `*-reminder.sh` hook + matching skill) is the model.
- **Just this developer** → `~/.claude/` (user level). Mention it, but team-wide or repo is usually better.

## 4. Suggest in one line
Put it at the end of the reply, after the actual work, e.g.:

> 💡 This is the third Filament export this week. Want a `filament-export` skill in this repo's `.claude/skills/` so it's one command next time?

> 💡 You've asked me to run `php artisan ide-helper:models` after every model change. A PostToolUse hook on `Entities/**` could do that automatically. Add it to the plugin?

One suggestion, one sentence of why, a yes/no question. Never build it unasked, and don't repeat a declined suggestion.

## 5. Build it (after "yes")

### Skill
```
<scope>/skills/<kebab-name>/SKILL.md
```
```markdown
---
name: <kebab-name>
description: <What it does>. Use when <concrete triggers, words the developer uses>.
---

# <Title>

## 1. Study the project first
<what to read before acting: a neighbour module, config files>

## 2. Steps
<numbered, concrete, with paths and commands; reference {Entity}Fields, V1 folders, en+nl Lang>

## 3. Verify
<commands that prove it worked>

## 4. Finish
<what to report; which skill to suggest next>
```
The `description` decides when Claude picks the skill automatically, so list the trigger phrases there.

### Hook
Script in `scripts/` (plugin) or `.claude/hooks/` (repo). Follow the existing scripts: `set -uo pipefail`, read stdin JSON with `jq`, exit early when it does not apply, keep it fast.

```bash
#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"   # plugin scripts only
input="$(cat)"
file="$(jq -r '.tool_input.file_path // empty' <<<"$input")"
[[ "$file" == */Entities/* ]] || exit 0
# ... do the work ...
jq -n --arg m "Note for Claude" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
```
Outputs: `additionalContext` to inform Claude; `permissionDecision: deny|ask` in PreToolUse to block or confirm; exit 2 with a stderr message in Stop/PostToolUse to make Claude keep working.

Register it in `hooks/hooks.json` (plugin, path `${CLAUDE_PLUGIN_ROOT}/scripts/...`) or under `"hooks"` in `.claude/settings.json` (repo, path `${CLAUDE_PROJECT_DIR}/.claude/hooks/...`), with a `matcher` and a `timeout`.

Test it before finishing: pipe a sample payload, as in the README's "Testing the hook scripts".

### Subagent
`agents/<name>.md` with frontmatter `name`, `description` (when to use), `tools` (least needed; reviewers are read-only), `model` (haiku for lookups, sonnet for writing, opus for review). Copy the shape of `laravel-reviewer.md`.

## 6. Finish
List the files created, how to trigger it, and how to test it. If it went into the plugin, remind the developer that teammates get it after the plugin updates (`/plugin marketplace update modular-laravel`). Don't commit.
