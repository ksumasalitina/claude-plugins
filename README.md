# Modular Laravel backend plugins for Claude Code

Team marketplace for our modular Laravel backends. Currently one plugin: **`modular-laravel-backend`**, for the modular Laravel apps (borgplaats, dotcms, dotFinance, hestiva-v3, lailaps, tanaruz-new, customized-structure-app).

## What you get

### Hooks (automatic)
| Event | Script | What it does |
|---|---|---|
| SessionStart | `project-context.sh` | In every project: states the team rules and asks Claude to suggest skills/hooks for repeatable requests. In modular Laravel repos it also lists the enabled modules, Filament panels, test runner, whether the `Modules` suite exists, and whether Sail is up. In empty or plain Laravel repos it points to `project-init`. |
| PreToolUse | `guard.sh` | **Team rules.** Denies reading/editing `.env*` (except `.env.example`) and `auth.json`, including through the shell (`cat`, `sed`, `cp`, `>`, `source`, …). Denies `git commit` / `git push`. Asks before new dependencies (`composer require`, `npm i <pkg>`, `yarn/pnpm/bun add`, edits to `composer.json` / `package.json`) and before `migrate:fresh/reset/rollback`, `db:wipe`. Denies edits to `vendor/`, `bootstrap/cache/` and lock files. |
| PostToolUse (Edit/Write) | `pint-file.sh` | Runs `vendor/bin/pint` on the edited PHP file with the project's `pint.json`. |
| PreToolUse (Bash, DB MCP tools) | `db-guard.sh` | **Database guard.** Denies `DROP …` / `TRUNCATE` / `Schema::drop*` / `->truncate()` / `FLUSHALL` sent to a database (mysql/psql/sqlite3/redis-cli, `artisan tinker`/`db`, `sail mysql`, MCP SQL tools such as PhpStorm `execute_sql_query`). Denies any connection that isn't the local dev DB: non-local `-h`/`--host`/`DB_HOST=`, DB URLs (`mysql://`, `jdbc:`), DB clients over `ssh`/cloud CLIs, `--env=production`/`APP_ENV=production|staging`. Local = localhost, 127.0.0.1 and the Sail service names; add more with `MODULAR_LARAVEL_DB_ALLOWED_HOSTS="host1 host2"`. Scratch databases named `*_migration_copy` may be dropped (used by `db-migration`). |
| Stop | `quality-gate.sh` | **Lint and tests before "done".** If PHP changed (git diff + untracked): `php -l`, `pint --test` and PHPStan/Larastan (when `phpstan.neon` exists) on the changed files, then `php artisan test` for the touched `modules/*/Tests` (whole `Modules` suite if files outside `modules/` changed). On any failure Claude is blocked once and must fix it. Per repo, set `MODULAR_LARAVEL_TEST_CMD` / `MODULAR_LARAVEL_LINT_CMD` (in `.claude/settings.json` → `env`) to use your own commands, which also works outside Laravel repos, or `MODULAR_LARAVEL_LINT=0`, `MODULAR_LARAVEL_TESTS=0`, `MODULAR_LARAVEL_PHPSTAN=0` to turn a step off. |
| Stop, Notification | `notify.sh` | Desktop notification when Claude finishes a turn ("Claude finished") or is waiting for you (permission prompt, idle input). Uses `terminal-notifier` if installed, else `osascript` (macOS) or `notify-send` (Linux). Turn off with `MODULAR_LARAVEL_NOTIFY=0`. |

The guard, notifications and the rules part of SessionStart work in every repo. The other hooks do nothing in repos without `artisan` + `modules_statuses.json`. They use Sail when its containers are running, host `php` otherwise. They require `jq`.

**macOS notifications:** with `osascript`, notifications appear under "Script Editor". Allow it once in System Settings → Notifications, or `brew install terminal-notifier` for nicer ones. A turn whose module tests fail notifies "finished" and then again when Claude has fixed them.

### Skills (`/modular-laravel-backend:<name>` or picked automatically)
- `project-init`: turn an empty or plain Laravel repo into a modular Laravel app: nwidart modules + merge plugin, Base/Support modules, Sentry, Debugbar, Pint, Pest + `Modules` suite, Larastan, `.claude/settings.json`. Asks before each dependency and copies team files from a reference repo (lailaps by default).
- `suggest-automation`: how Claude decides to suggest a skill, hook, subagent or CLAUDE.md note when a request looks repeatable, and how to build it in the plugin or the repo once you say yes.
- `new-module`: scaffold a module from the team Template.
- `module-entity`: add an entity or columns with the `{Entity}Fields` enum, migration, relations and factory.
- `filament-resource`: add a Filament resource, page or widget in the right panel folder.
- `module-translations`: add en and nl strings together, and audit missing keys.
- `module-tests`: add the `Modules` testsuite and write module tests.
- `project-claude-md`: write or refresh a repo's CLAUDE.md, modelled on dotFinance.
- `new-endpoint`: the team pattern for an API endpoint: route, FormRequest validation, controller on `BaseAPIController`, API Resource, the `ApiResponse` envelope and error format, auth/policy, en+nl messages, a Pest feature test and API docs (Scramble docblocks or the repo's docs).
- `db-migration`: safe migrations: backward-compatible expand/contract steps, a real `down()`, and an up/down/up run on a `*_migration_copy` of the local DB before touching the real one.
- `pr-ready`: pre-PR checklist plus commit and PR drafts. It never commits.

### Subagents
- `laravel-reviewer` (opus): checks the diff for bugs and team conventions.
- `api-reviewer` (opus): checks the diff for breaking API changes, N+1 queries and missing auth/authorization or data exposure.
- `migration-reviewer` (sonnet): checks migration safety and consistency with the Fields enums.
- `test-writer` (sonnet): writes and runs module tests in Pest or PHPUnit.
- `module-explorer` (haiku): a quick read-only map of a module.

## Enable in a project
Commit this as `.claude/settings.json` in the project. Merge it with the existing file if there is one, as in hestiva-v3.

```json
{
  "extraKnownMarketplaces": {
    "modular-laravel": {
      "source": { "source": "github", "repo": "dotswan/claude-plugins" }
    }
  },
  "enabledPlugins": {
    "modular-laravel-backend@modular-laravel": true
  },
  "permissions": {
    "allow": [
      "Bash(./vendor/bin/sail artisan *)",
      "Bash(php artisan *)",
      "Bash(./vendor/bin/pint *)",
      "Bash(vendor/bin/pint *)",
      "Bash(php -l *)",
      "Bash(composer dump-autoload *)",
      "Bash(composer show *)"
    ],
    "deny": [
      "Read(./.env)",
      "Read(./.env.*)"
    ]
  }
}
```
Destructive artisan commands still prompt, because the guard hook returns `ask` for them even though `php artisan *` is allowed. The plugin's team rules (no `.env`, no commit/push, ask before dependencies) apply on top of these permissions.

### Access (private repo)
`dotswan/claude-plugins` is a **private** GitHub repo. Only people with read access to it can install the plugin:
- Installing and `/plugin marketplace update modular-laravel` use your normal git credentials. If `git clone https://github.com/dotswan/claude-plugins` works in your terminal (via `gh auth login`, the macOS keychain or a credential helper), Claude Code works too. If you use SSH keys only, use `"source": { "source": "git", "url": "git@github.com:dotswan/claude-plugins.git" }` as the marketplace source instead.
- Background auto-updates at startup can't prompt for credentials. To get them, export a token with read access to the repo in your shell profile: `export GITHUB_TOKEN=…`. Keep it in your shell profile, never in a repo or `.claude/settings.json`.
- Without access, `.claude/settings.json` in a project only shows a marketplace error. Everything else in Claude Code still works.

To try it before the repo is on GitHub, point the marketplace at a local path:
`"source": { "source": "directory", "path": "/Users/<you>/Work/DotSwan/claude-plugins" }`, or run `/plugin marketplace add ~/Work/DotSwan/claude-plugins` and then `/plugin install modular-laravel-backend@modular-laravel`.

## Project-specific hooks
Keep hooks that only make sense for one repo inside that repo's `.claude/`. hestiva-v3's `graphiql-examples-reminder.sh` and its `graphiql-examples` skill are the model: a jq-based PostToolUse hook that adds `additionalContext` pointing to a project skill.

## Testing the hook scripts
```bash
cd plugins/modular-laravel-backend/scripts
echo '{"tool_name":"Read","tool_input":{"file_path":"/x/.env"}}' | bash guard.sh                       # deny
echo '{"tool_name":"Bash","tool_input":{"command":"php artisan migrate:fresh"}}' | bash guard.sh     # ask
echo '{"tool_name":"Bash","tool_input":{"command":"mysql -h db.prod.example.com app"}}' | bash db-guard.sh  # deny
echo '{"tool_name":"Bash","tool_input":{"command":"sail mysql -e \"TRUNCATE orders\""}}' | bash db-guard.sh   # deny
echo '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR=/path/to/lailaps bash quality-gate.sh          # no-op
echo '{}' | CLAUDE_PROJECT_DIR=/path/to/lailaps bash quality-gate.sh                                  # lint + tests on current changes
echo '{}' | CLAUDE_PROJECT_DIR=/path/to/lailaps bash project-context.sh                              # fact sheet
```
