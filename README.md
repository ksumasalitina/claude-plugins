# Modular Laravel backend plugins for Claude Code

A Claude Code plugin marketplace for modular Laravel backends ([nwidart/laravel-modules](https://github.com/nWidart/laravel-modules), Filament, Pest/PHPUnit). Currently one plugin: **`modular-laravel-backend`**.

## Install
In Claude Code:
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
Requirements: `jq` and `bash`. The Laravel hooks expect a modular app (`artisan` + `modules_statuses.json`) and use Sail when its containers are running, host `php` otherwise.

**Before you install:** hooks run shell scripts on your machine with your permissions. Read `plugins/modular-laravel-backend/hooks/hooks.json` and `scripts/` first, as you would with any dependency.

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
- `project-init`: turn an empty or plain Laravel repo into a modular Laravel app: nwidart modules + merge plugin, Base/Support modules, Sentry, Debugbar, Pint, Pest + `Modules` suite, Larastan, `.claude/settings.json`. Asks before each dependency and copies team files from a reference repo you point it to.
- `suggest-automation`: how Claude decides to suggest a skill, hook, subagent or CLAUDE.md note when a request looks repeatable, and how to build it in the plugin or the repo once you say yes.
- `new-module`: scaffold a module from the team Template.
- `module-entity`: add an entity or columns with the `{Entity}Fields` enum, migration, relations and factory.
- `filament-resource`: add a Filament resource, page or widget in the right panel folder.
- `module-translations`: add en and nl strings together, and audit missing keys.
- `module-tests`: add the `Modules` testsuite and write module tests.
- `project-claude-md`: write or refresh a repo's CLAUDE.md, kept short and specific to the repo.
- `new-endpoint`: the team pattern for an API endpoint: route, FormRequest validation, controller on `BaseAPIController`, API Resource, the `ApiResponse` envelope and error format, auth/policy, en+nl messages, a Pest feature test and API docs (Scramble docblocks or the repo's docs).
- `db-migration`: safe migrations: backward-compatible expand/contract steps, a real `down()`, and an up/down/up run on a `*_migration_copy` of the local DB before touching the real one.
- `pr-ready`: pre-PR checklist plus commit and PR drafts. It never commits.

### Subagents
- `laravel-reviewer` (opus): checks the diff for bugs and team conventions.
- `api-reviewer` (opus): checks the diff for breaking API changes, N+1 queries and missing auth/authorization or data exposure.
- `migration-reviewer` (sonnet): checks migration safety and consistency with the Fields enums.
- `test-writer` (sonnet): writes and runs module tests in Pest or PHPUnit.
- `module-explorer` (haiku): a quick read-only map of a module.

### Local development of the plugin
Point the marketplace at your clone instead of GitHub: `/plugin marketplace add /path/to/claude-plugins`, then `/plugin install modular-laravel-backend@modular-laravel`. After changing it, bump `version` in `plugins/modular-laravel-backend/.claude-plugin/plugin.json`.

## Project-specific hooks
Keep hooks that only make sense for one repo inside that repo's `.claude/` (scripts in `.claude/hooks/`, registered in `.claude/settings.json`). A good pattern: a small jq-based PostToolUse hook that adds `additionalContext` pointing Claude to a project skill, e.g. "you changed a GraphQL schema, update the examples with the `graphiql-examples` skill".

## Testing the hook scripts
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
