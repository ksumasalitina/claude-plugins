# Modular Laravel backend plugin for coding agents

A plugin marketplace for modular Laravel backends ([nwidart/laravel-modules](https://github.com/nWidart/laravel-modules), Filament, Pest/PHPUnit). One plugin, **`modular-laravel-backend`**: skills, team guardrails, a database guard, pint, a lint/test check at the end of each turn, desktop notifications and reviewer subagents. It works in Claude Code, Grok CLI, GitHub Copilot, Cursor, Codex CLI, Antigravity CLI (which replaced Gemini CLI), Windsurf, Cline, OpenCode, and, with skills and rules only, any other agent.

## Agent support
One set of hook scripts serves every agent: `scripts/agent.sh` reads each agent's hook payload and answers in its format.

| Agent | Install | Skills | Subagents | Blocks (`.env`, commit/push, remote DB, …) | "Ask first" (dependencies, destructive migrations) | Team rules + project facts at start | Keeps working until lint/tests pass | pint after edit |
|---|---|---|---|---|---|---|---|---|
| Claude Code | plugin | ✅ | ✅ | ✅ | ✅ asks | ✅ | ✅ | ✅ |
| Grok CLI | plugin (reads the Claude plugin) | ✅ | ✅ | ✅ | ✅ asks | ✅ | ✅ | ✅ |
| GitHub Copilot CLI | plugin (reads the Claude plugin) | ✅ | ✅ | ✅ | ✅ asks | ✅ | ❌ reports only | ✅ |
| Cursor | plugin (`.cursor-plugin`) | ✅ | ✅ | ✅ | shell/MCP ask; edits blocked | ✅ + always-on rule | ✅ | ✅ |
| Codex CLI | plugin (`.codex-plugin`), approve hooks with `/hooks` | ✅ | ❌ | ✅ | blocked with "ask the developer" | ✅ | ✅ | ✅ |
| Antigravity CLI | installer | ✅ | ✅ (converted) | ✅ | ✅ asks | ✅ + always-on rule | ✅ | ✅ (no note to the agent) |
| Windsurf | installer | ✅ | `review-changes` skill | ✅ | blocked | rules file only | ❌ reports only | ✅ |
| Cline (macOS, Linux) | installer | ✅ | `review-changes` skill | ✅ | blocked | ✅ + rules file | ❌ reports only | ✅ |
| OpenCode | installer | ✅ | ✅ (converted) | ✅ (not inside its subagents) | blocked | `AGENTS.md` | ✅ (one follow-up prompt) | ✅ |
| Other | installer (`other`) | `.agents/skills` | `review-changes` skill | ❌ | ❌ | `AGENTS.md` | ❌ | ❌ |

Claude Code is the original target. The others were built from each agent's public docs and tested with sample payloads (`tests/`). Codex was also installed with its own CLI, which loaded the plugin's skills. None has been run end to end in a real project yet; payload field names the docs don't give are guesses. "Blocked" means the call is refused with a message telling the developer what to approve.

## Install

### Claude Code
```
/plugin marketplace add ksumasalitina/claude-plugins
/plugin install modular-laravel-backend@modular-laravel
```
Update later with `/plugin marketplace update modular-laravel`.

To enable it for everyone who works on a project, commit this in the project's `.claude/settings.json` (merge it with the existing file if there is one):
```json
{
  "extraKnownMarketplaces": {
    "modular-laravel": {
      "source": { "source": "github", "repo": "ksumasalitina/claude-plugins" }
    }
  },
  "enabledPlugins": {
    "modular-laravel-backend@modular-laravel": true
  }
}
```

### Agents with plugins
- **Grok CLI**: `grok plugin marketplace add ksumasalitina/claude-plugins`, then `grok plugin install modular-laravel-backend --trust`. Run `/hooks-trust` once in each project. Check with `grok inspect`.
- **GitHub Copilot CLI**: `copilot plugin marketplace add ksumasalitina/claude-plugins`, then `/plugin install modular-laravel-backend@modular-laravel`.
- **Codex CLI**: `codex plugin marketplace add ksumasalitina/claude-plugins`, then `codex plugin add modular-laravel-backend@modular-laravel`. Codex runs no plugin hooks until you approve them: start `codex` in the project and run `/hooks`; approve again after each plugin update. If the plugin's hooks don't run for you, use the installer's `--agent codex` instead (and don't approve both). Uses `.agents/plugins/marketplace.json`, `.codex-plugin/plugin.json` and `hooks/codex-hooks.json`.
- **Cursor** (its docs now call it Grok Build): add this repository as a team marketplace in Cursor's plugin settings and install `modular-laravel-backend`. Uses `.cursor-plugin/marketplace.json`, `.cursor-plugin/plugin.json`, `hooks/cursor-hooks.json` and `rules/team-rules.md` as an always-on rule.

### Agents without plugins (installer)
Antigravity CLI, Windsurf, Cline, OpenCode and other agents get the plugin through a script that writes it into each project. From a clone of this repository:
```bash
bash plugins/modular-laravel-backend/scripts/install.sh /path/to/project                          # all of them
bash plugins/modular-laravel-backend/scripts/install.sh /path/to/project --agent antigravity,cline  # or only some: antigravity, windsurf, cline, opencode, other, codex
bash plugins/modular-laravel-backend/scripts/install.sh /path/to/project --uninstall
```
It copies the hook scripts to `.modular-laravel/` (gitignored; `--shared` to commit them), and per agent:

| Agent | Hooks | Skills | Subagents | Team rules |
|---|---|---|---|---|
| Antigravity | the plugin, built into `.agents/plugins/modular-laravel-backend/` (own `hooks.json`) | in the plugin | in the plugin, converted to Antigravity's frontmatter | in the plugin (always-on rule) |
| Windsurf | `.windsurf/hooks.json` (merged) | `.windsurf/skills/` | `review-changes` skill | `.windsurf/rules/modular-laravel.md` |
| Cline | `.clinerules/hooks/{PreToolUse,PostToolUse,TaskStart,TaskComplete}` | `.cline/skills/` | `review-changes` skill | `.clinerules/modular-laravel.md` |
| OpenCode | `.opencode/plugins/modular-laravel.js` | `.opencode/skills/` | `.opencode/agents/` (converted) | `AGENTS.md` block |
| Other (`other`) | none | `.agents/skills/` | `review-changes` skill | `AGENTS.md` block |
| Codex (`codex`, fallback) | `.codex/hooks.json` (merged) | `.agents/skills/` | `review-changes` skill | `AGENTS.md` block |

Re-run it after updating the plugin. It keeps your own entries and files: a hook file, rule, subagent or skill folder of the same name that it didn't write is skipped (`--force` replaces skills). Uninstall removes only what it wrote. A JSON config with comments is refused, not rewritten. For Antigravity, don't also run `agy plugin install` on the plugin source: its `agents/` folder holds Claude Code's subagent format.

Requirements: `jq` and `bash`. The Laravel hooks expect a modular app (`artisan` + `modules_statuses.json`) and use Sail when its containers are running, host `php` otherwise.

**Before you install:** hooks run shell scripts on your machine with your permissions. Read `plugins/modular-laravel-backend/scripts/` and the hooks files (`hooks/*.json`, `hooks.json`) first, as you would with any dependency.

## What you get

### Hooks (automatic)
| Event | Script | What it does |
|---|---|---|
| SessionStart | `project-context.sh` | In every project: states the team rules (`rules/team-rules.md`) and asks the agent to suggest skills/hooks for repeatable requests. In modular Laravel repos it also lists the enabled modules, Filament panels, test runner, whether the `Modules` suite exists, and whether Sail is up. In empty or plain Laravel repos it points to `project-init`. |
| PreToolUse | `guard.sh` | **Team rules.** Denies reading/editing `.env*` (except `.env.example`) and `auth.json`, including through the shell (`cat`, `sed`, `cp`, `>`, `source`, …). Denies `git commit` / `git push`. Asks before new dependencies (`composer require`, `npm i <pkg>`, `yarn/pnpm/bun add`, edits to `composer.json` / `package.json`) and before `migrate:fresh/reset/rollback`, `db:wipe`. Denies edits to `vendor/`, `bootstrap/cache/` and lock files. |
| PostToolUse (Edit/Write) | `pint-file.sh` | Runs `vendor/bin/pint` on the edited PHP file with the project's `pint.json`. |
| PreToolUse (Bash, DB MCP tools) | `db-guard.sh` | **Database guard.** Denies `DROP …` / `TRUNCATE` / `Schema::drop*` / `->truncate()` / `FLUSHALL` sent to a database (mysql/psql/sqlite3/redis-cli, `artisan tinker`/`db`, `sail mysql`, MCP SQL tools such as PhpStorm `execute_sql_query`). Denies any connection that isn't the local dev DB: non-local `-h`/`--host`/`DB_HOST=`, DB URLs (`mysql://`, `jdbc:`), DB clients over `ssh`/cloud CLIs, `--env=production`/`APP_ENV=production|staging`. Local = localhost, 127.0.0.1 and the Sail service names; add more with `MODULAR_LARAVEL_DB_ALLOWED_HOSTS="host1 host2"`. Scratch databases named `*_migration_copy` may be dropped (used by `db-migration`). |
| Stop | `quality-gate.sh` | **Lint and tests before "done".** If PHP changed (git diff + untracked): `php -l`, `pint --test` and PHPStan/Larastan (when `phpstan.neon` exists) on the changed files, then `php artisan test` for the touched `modules/*/Tests` (whole `Modules` suite if files outside `modules/` changed). On any failure the agent is held once and must fix it (agents that can't be held get the report; see the support table). Per repo, set `MODULAR_LARAVEL_TEST_CMD` / `MODULAR_LARAVEL_LINT_CMD` (for Claude Code in `.claude/settings.json` → `env`; for other agents in the environment the agent starts in) to use your own commands, which also works outside Laravel repos, or `MODULAR_LARAVEL_LINT=0`, `MODULAR_LARAVEL_TESTS=0`, `MODULAR_LARAVEL_PHPSTAN=0` to turn a step off. |
| Stop, Notification | `notify.sh` | Desktop notification when the agent finishes a turn ("Claude finished", "Cursor finished", …) or is waiting for you (permission prompt, idle input). Uses `terminal-notifier` if installed, else `osascript` (macOS) or `notify-send` (Linux). Turn off with `MODULAR_LARAVEL_NOTIFY=0`. |

The guard, notifications and the rules part of SessionStart work in every repo. The other hooks do nothing in repos without `artisan` + `modules_statuses.json`. They use Sail when its containers are running, host `php` otherwise. They require `jq`.

**macOS notifications:** with `osascript`, notifications appear under "Script Editor". Allow it once in System Settings → Notifications, or `brew install terminal-notifier` for nicer ones. A turn whose module tests fail notifies "finished" and then again when the agent has fixed them.

### Skills (picked automatically, or by name: `/modular-laravel-backend:<name>` in Claude Code)
- `project-init`: turn an empty or plain Laravel repo into a modular Laravel app: nwidart modules + merge plugin, Base/Support modules, Sentry, Debugbar, Pint, Pest + `Modules` suite, Larastan, and the agent setup (`.claude/settings.json`, `AGENTS.md`). Asks before each dependency and copies team files from a reference repo you point it to.
- `suggest-automation`: how the agent decides to suggest a skill, hook, subagent or `AGENTS.md`/`CLAUDE.md` note when a request looks repeatable, and how to build it in the plugin (for every agent) or the repo once you say yes.
- `new-module`: scaffold a module from the team Template.
- `module-entity`: add an entity or columns with the `{Entity}Fields` enum, migration, relations and factory.
- `filament-resource`: add a Filament resource, page or widget in the right panel folder.
- `module-translations`: add en and nl strings together, and audit missing keys.
- `module-tests`: add the `Modules` testsuite and write module tests.
- `project-claude-md`: write or refresh a repo's agent instructions, kept short and specific to the repo: `AGENTS.md`, with a `CLAUDE.md` that imports it.
- `new-endpoint`: the team pattern for an API endpoint: route, FormRequest validation, controller on `BaseAPIController`, API Resource, the `ApiResponse` envelope and error format, auth/policy, en+nl messages, a Pest feature test and API docs (Scramble docblocks or the repo's docs).
- `db-migration`: safe migrations: backward-compatible expand/contract steps, a real `down()`, and an up/down/up run on a `*_migration_copy` of the local DB before touching the real one.
- `pr-ready`: pre-PR checklist plus commit and PR drafts. It never commits.
- `review-changes` (installer only, for agents without subagents): the three reviewers' checklists as one skill.

### Subagents
In Claude Code, Grok, Copilot and Cursor from the plugin; converted for Antigravity and OpenCode by the installer (models map to Antigravity's `pro`/`flash`/`inherit`). Codex has none; Windsurf, Cline and other agents get the reviewers as the `review-changes` skill.
- `laravel-reviewer` (opus): checks the diff for bugs and team conventions.
- `api-reviewer` (opus): checks the diff for breaking API changes, N+1 queries and missing auth/authorization or data exposure.
- `migration-reviewer` (sonnet): checks migration safety and consistency with the Fields enums.
- `test-writer` (sonnet): writes and runs module tests in Pest or PHPUnit.
- `module-explorer` (haiku): a quick read-only map of a module.

### Local development of the plugin
Point the marketplace at your clone instead of GitHub: `/plugin marketplace add /path/to/claude-plugins`, then `/plugin install modular-laravel-backend@modular-laravel`. After changing it, bump `version` in `plugins/modular-laravel-backend/.claude-plugin/plugin.json`, `.cursor-plugin/plugin.json`, `.codex-plugin/plugin.json` and `.antigravity-plugin/plugin.json` (keep them equal). Hook commands live in four files, one per format: `hooks/hooks.json` (Claude Code, Grok, Copilot), `hooks/cursor-hooks.json`, `hooks/codex-hooks.json` and `hooks.json` (Antigravity); add a new hook to each, and to `scripts/install.sh` for Windsurf, Cline and OpenCode. The team rules text is `rules/team-rules.md` (one file for every agent). Run both test scripts below before publishing.

## Project-specific hooks
Keep hooks that only make sense for one repo inside that repo's own agent folder (for Claude Code: scripts in `.claude/hooks/`, registered in `.claude/settings.json`; the `suggest-automation` skill lists the folders of the other agents). A good pattern: a small jq-based PostToolUse hook that adds `additionalContext` pointing the agent to a project skill, e.g. "you changed a GraphQL schema, update the examples with the `graphiql-examples` skill".

## Testing the hook scripts
`bash plugins/modular-laravel-backend/tests/run.sh` runs every hook script on sample payloads from each agent (`tests/cases.jsonl`) and checks the answers. `bash plugins/modular-laravel-backend/tests/install.sh` installs into a scratch project for every agent, checks the installed hooks, and checks that uninstall restores the project. Single payloads by hand:
```bash
cd plugins/modular-laravel-backend/scripts
echo '{"tool_name":"Read","tool_input":{"file_path":"/x/.env"}}' | bash guard.sh                       # deny
echo '{"tool_name":"Bash","tool_input":{"command":"php artisan migrate:fresh"}}' | bash guard.sh     # ask
echo '{"tool_name":"Bash","tool_input":{"command":"mysql -h db.prod.example.com app"}}' | bash db-guard.sh  # deny
echo '{"tool_name":"Bash","tool_input":{"command":"sail mysql -e \"TRUNCATE orders\""}}' | bash db-guard.sh   # deny
echo '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR=/path/to/your-laravel-app bash quality-gate.sh          # no-op
echo '{}' | CLAUDE_PROJECT_DIR=/path/to/your-laravel-app bash quality-gate.sh                                  # lint + tests on current changes
echo '{}' | CLAUDE_PROJECT_DIR=/path/to/your-laravel-app bash project-context.sh                              # fact sheet
```
