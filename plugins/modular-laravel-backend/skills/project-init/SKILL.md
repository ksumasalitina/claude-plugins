---
name: project-init
description: Set up a new or existing Laravel repo as a modular Laravel app — nwidart modules + composer merge plugin, modules/ with Base and Support modules, Sentry, Debugbar, Pint, Pest with the Modules testsuite, Larastan, and the team agent setup (.claude/settings.json, AGENTS.md). Use when the user asks to init/bootstrap/start a new project, or to bring an existing Laravel repo up to the team's modular structure.
---

# Initialise a modular Laravel project

Team rules apply throughout: never read or write `.env*` (put keys in `.env.example` and tell the developer), ask before each dependency, never commit.

## 0. Detect and plan (always first)
Check the working directory and classify it:
- **Empty** (or only dotfiles / README): fresh install needed.
- **Laravel, not modular**: `artisan` exists, no `modules_statuses.json`.
- **Partly set up**: some pieces present. Check `composer.json` `require`/`require-dev` for each package below, `config/modules.php`, `modules/Base`, `pint.json`, `phpunit.xml` `Modules` suite, `phpstan.neon`.

Ask for a **reference repo** to copy team files from (an existing modular Laravel project of the team). If it exists, mirror its `pint.json`, `modules/Base`, `modules/Support`, `phpstan.neon` rather than inventing them.

Show the developer a short plan: what is missing, the exact `composer require` lines, and the files you will create. Wait for a yes. Skip anything already present.

## 1. Fresh Laravel (only if empty)
```bash
composer create-project laravel/laravel .
```
Ask first (it downloads the framework). Then `php artisan about` to confirm. `create-project` writes `.env` itself; that's fine, but don't open it.

## 2. Core modular structure
```bash
composer require nwidart/laravel-modules wikimedia/composer-merge-plugin
php artisan vendor:publish --provider="Nwidart\Modules\LaravelModulesServiceProvider"
```
Then:
1. `composer.json`:
   ```json
   "extra": {
       "laravel": { "dont-discover": [] },
       "merge-plugin": { "include": ["modules/*/composer.json"] }
   },
   "config": { "allow-plugins": { "wikimedia/composer-merge-plugin": true } }
   ```
   Merge into existing keys, don't replace them.
2. `config/modules.php`: `'namespace' => 'Modules'`, `'paths' => ['modules' => base_path('modules'), ...]`, and the generator paths with `V1` subfolders matching the reference repo.
3. `modules_statuses.json` at the root: `{}` to start.
4. Create **Base** and **Support** modules by copying them from the reference repo (`modules/Base`: `BaseModel`, `Tests/BaseTestCase.php`, `Tests/CreatesApplication.php`; `modules/Support`: `Traits/V1/WithModelInfo`). Strip anything project-specific (tenancy, business models). Without a reference repo, create the minimum yourself and say so. Register both in `modules_statuses.json`.
5. `composer dump-autoload && php artisan module:list`.

New business modules come later via the `new-module` skill.

## 3. Monitoring and debugging
```bash
composer require sentry/sentry-laravel
composer require barryvdh/laravel-debugbar --dev
```
- Sentry: `php artisan vendor:publish --provider="Sentry\Laravel\ServiceProvider"`. **Do not** run `sentry:publish --dsn=...` (it writes `.env`). In `bootstrap/app.php` (Laravel 11+):
  ```php
  use Sentry\Laravel\Integration;
  ->withExceptions(function (Exceptions $exceptions): void {
      Integration::handles($exceptions);
  })
  ```
  Add `SENTRY_LARAVEL_DSN=` and `SENTRY_TRACES_SAMPLE_RATE=0.1` to `.env.example`.
- Debugbar: `php artisan vendor:publish --provider="Barryvdh\Debugbar\ServiceProvider"`; keep it off outside local: `'enabled' => env('DEBUGBAR_ENABLED', env('APP_DEBUG') && env('APP_ENV') === 'local')`. Add `DEBUGBAR_ENABLED=` to `.env.example`.

## 4. Quality and testing
```bash
composer require pestphp/pest pestphp/pest-plugin-laravel larastan/larastan --dev --with-all-dependencies
```
- **Pint**: `laravel/pint` ships with Laravel. Copy `pint.json` from the reference repo; otherwise:
  ```json
  { "preset": "laravel", "rules": { "declare_strict_types": true, "strict_comparison": true } }
  ```
  Then `./vendor/bin/pint` once over the repo.
- **Pest**: `./vendor/bin/pest --init`. Add the `Modules` testsuite to `phpunit.xml` and use the base test case as described in the `module-tests` skill (`<directory>modules/*/Tests</directory>`). Testing DB env vars go in `phpunit.xml`, not `.env`.
- **Larastan**: `phpstan.neon` (copy from reference, otherwise):
  ```neon
  includes:
      - vendor/larastan/larastan/extension.neon
  parameters:
      level: 5
      paths:
          - app
          - modules
      excludePaths:
          - modules/*/Tests/*
  ```
- Add composer scripts if the reference repo has them (`"lint": "pint --test"`, `"analyse": "phpstan analyse"`, `"test": "php artisan test"`).

## 5. Agent setup for the repo
- Claude Code: create `.claude/settings.json` from the plugin README (the `extraKnownMarketplaces` / `enabledPlugins` block), merged with any existing file.
- Other agents the team uses: tell the developer how to add the plugin (README, "Other agents"): Grok, Copilot, Codex and Cursor install it as a plugin; Antigravity, Windsurf, Cline and OpenCode need `scripts/install.sh <repo> --agent <id>` from a clone of the plugin repository. Ask before running the installer: it writes files into the repo.
- Run the `project-claude-md` skill to write `AGENTS.md` and a `CLAUDE.md` that imports it.

## 6. Verify
Run all of these and report pass/fail:
```bash
composer validate
php artisan about
php artisan module:list
./vendor/bin/pint --test
./vendor/bin/phpstan analyse --memory-limit=1G
php artisan test --testsuite=Modules
```
Use Sail (`./vendor/bin/sail ...`) if its containers are running.

## 7. Finish
Report:
- what was installed and created
- the env keys the developer must set in `.env` themselves (`SENTRY_LARAVEL_DSN`, ...)
- next steps: `new-module` for the first business module, `filament-resource` if an admin panel is needed (Filament is not installed by this skill; ask before adding it).

Don't commit; offer a commit message draft (`chore: initialise modular Laravel structure`).
