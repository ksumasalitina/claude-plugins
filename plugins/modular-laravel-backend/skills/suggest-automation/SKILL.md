---
name: suggest-automation
description: Decide whether a request should become a reusable skill, hook, subagent or agent-instructions note (AGENTS.md / CLAUDE.md), suggest it in one line, and build it when the developer agrees. Use when a workflow repeats, the developer says "always/every time/whenever/never/from now on", corrects a convention, or asks "can the agent do this automatically".
---

# Suggest a skill or hook

The team rules ask the agent to watch for automation opportunities. This skill decides **what** to suggest and **how** to build it once the developer says yes.

## 1. Spot the signal
Suggest only when at least one is true:
- The same multi-step workflow was requested before in this session, or the developer says they do it often.
- Rule language: "always", "every time", "whenever", "never", "from now on", "don't forget to".
- The developer corrected a convention the agent got wrong (naming, folder, translation, test style).
- A check that a person currently runs by hand, which could run deterministically (lint, format, regenerate, notify, block).

Do not suggest for one-off tasks, plain questions, or things an existing skill, hook or agent of this plugin already covers (check `skills/`, `agents/`, `scripts/` and `hooks/hooks.json` first). If something existing covers it but has a gap, suggest extending it instead.

## 2. Pick the right kind
| The developer wants... | Build a | Why |
|---|---|---|
| Something that must happen every time, without the agent choosing to (format, block, notify, run a check after an edit or at the end of a turn) | **Hook** (`PreToolUse`, `PostToolUse`, `Stop`, `SessionStart`, `UserPromptSubmit`, `Notification`) | Hooks run deterministically; instructions can be forgotten |
| A procedure or body of know-how the agent follows on demand (scaffold X, audit Y, prepare Z) | **Skill** (`SKILL.md`) | Loaded only when relevant; can be invoked as `/name` |
| A heavy, self-contained job whose details shouldn't fill the main conversation (review, exploration, test writing) | **Subagent** (`agents/*.md`) | Own context and model; returns a summary |
| A static fact about one repo (a command, a gotcha, a business rule) | **Line in AGENTS.md** (or CLAUDE.md, whichever holds the repo's instructions) | Cheapest; always in context |

Not every agent has every kind: Windsurf and Cline have no subagents (use a skill), and some agents can't ask or can't keep working after a hook (see the plugin README's agent notes). If the team uses such agents, say what the suggestion does there.

## 3. Pick the scope
- **Team-wide, all modular Laravel repos** → this plugin (`claude-plugins/plugins/modular-laravel-backend/`). It reaches every agent the team uses. Bump `version` in all plugin manifests (`.claude-plugin/`, `.cursor-plugin/`, `.codex-plugin/`, `.antigravity-plugin/`) and update the README.
- **One repo only** → that repo's own folders for the agent(s) the team uses:

  | Agent | Skills | Subagents | Hooks |
  |---|---|---|---|
  | Claude Code (also read by Grok) | `.claude/skills/` | `.claude/agents/` | `.claude/settings.json` + `.claude/hooks/` |
  | Codex, Antigravity, others | `.agents/skills/` | — | `.codex/hooks.json` / `.agents/hooks.json` |
  | Cursor | `.cursor/skills/` | `.cursor/agents/` | `.cursor/hooks.json` |
  | Copilot | `.github/skills/` | `.github/agents/` | `.github/hooks/*.json` |
  | Windsurf / Cline / OpenCode | `.windsurf/skills/` / `.cline/skills/` / `.opencode/skills/` | — / — / `.opencode/agents/` | `.windsurf/hooks.json` / `.clinerules/hooks/` / `.opencode/plugins/` |

  When the team mixes agents, prefer `.agents/skills/` (read by most) and an AGENTS.md line. A repo hook script that reminds the agent to use a repo skill (e.g. a `*-reminder.sh` hook + matching skill) is the model.
- **Just this developer** → their user-level folder (`~/.claude/`, `~/.codex/`, …). Mention it, but team-wide or repo is usually better.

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
The `description` decides when the agent picks the skill automatically, so list the trigger phrases there.

### Hook
**Plugin hook** (all agents): a script in `scripts/` built on `agent.sh`, so one script reads every agent's payload and answers in its format. Follow the existing scripts: `set -uo pipefail`, exit early when it does not apply, keep it fast.

```bash
#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/agent.sh"

read_hook_input "$@"                       # sets $INPUT (Claude Code shape), $AGENT, $PROJECT_DIR
[[ "$(hook_event)" == "PostToolUse" ]] || exit 0
while IFS= read -r file; do                # every file the call touched
  [[ "$file" == */Entities/* ]] || continue
  # ... do the work ...
  emit_context PostToolUse "Note for the agent"
done < <(hook_files)
exit 0
```
Answers: `emit_context` informs the agent (SessionStart, PostToolUse); `emit_deny` / `emit_ask` in PreToolUse block or confirm (agents that can't ask get a deny); `emit_stop_block` at Stop keeps the agent working (where the agent allows it). Read fields with `hook_tool`, `hook_field command`, `hook_files`.

Register it in every hooks file of the plugin, with a matcher and a timeout: `hooks/hooks.json` (Claude Code, Grok, Copilot: `${CLAUDE_PLUGIN_ROOT}/scripts/...`), `hooks/cursor-hooks.json` (`--agent cursor`), `hooks/codex-hooks.json` (`--agent codex`) and `hooks.json` (Antigravity, `--agent antigravity`); add it to `scripts/install.sh` too for Windsurf, Cline and OpenCode. Add sample payloads to `tests/cases.jsonl` and run `bash tests/run.sh`.

**Repo hook** (one agent): a script in the agent's hook folder (table above), registered in its config. For Claude Code: under `"hooks"` in `.claude/settings.json`, path `${CLAUDE_PROJECT_DIR}/.claude/hooks/...`, answering with `hookSpecificOutput` (`additionalContext`, `permissionDecision: deny|ask`) or exit 2 with a stderr message at Stop.

Test it before finishing: pipe a sample payload, as in the README's "Testing the hook scripts".

### Subagent
`agents/<name>.md` with frontmatter `name`, `description` (when to use), `tools` (least needed; reviewers are read-only), `model` (haiku for lookups, sonnet for writing, opus for review). Copy the shape of `laravel-reviewer.md`. Claude Code, Grok, Copilot and Cursor read it from the plugin; `install.sh` converts it for Antigravity and OpenCode, and turns the reviewers into the `review-changes` skill for Windsurf, Cline and other agents.

## 6. Finish
List the files created, how to trigger it, and how to test it. If it went into the plugin, remind the developer that teammates get it after the plugin updates (`/plugin marketplace update modular-laravel` in Claude Code; re-run `install.sh` for installer-based agents). Don't commit.
