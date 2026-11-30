---
name: pr-ready
description: Pre-PR checklist for modular Laravel repos — pint check, module tests, migration and convention review, en/nl translations, and a conventional-commit message + PR description draft targeting develop. Use when the user says a change is done or asks to prepare a PR. Does not commit or push.
---

# Ready for PR

Run each step and record pass/fail. Do not commit, push or open the PR yourself; the developer does that.

1. **Scope**: `git status --short` and `git diff --stat develop...HEAD` (plus uncommitted changes). Summarise what changed per module.
2. **Style**: `./vendor/bin/pint --test` on changed PHP files (`git diff --name-only develop... -- '*.php'`). Fix with `./vendor/bin/pint <files>` if needed. CI uses the same `pint.json`.
3. **Syntax**: `php -l` on changed PHP files.
4. **Tests**: if `phpunit.xml` has the `Modules` suite, run tests for the touched modules, then `--testsuite=Modules`. If changed behaviour has no test, offer the `test-writer` agent.
5. **Migrations**: if any `Database/Migrations` changed, run the `migration-reviewer` agent.
6. **Conventions and bugs**: run the `laravel-reviewer` agent on the diff. Fix "bug" and "risk" findings (with the user's OK); list the rest.
7. **Translations**: new keys exist in both `Lang/V1/en` and `Lang/V1/nl` (see `module-translations`).
8. **Draft**:
   - Commit message with a conventional prefix (`feat:`, `fix:`, `chore:`, `perf:`, `refactor:`, `test:`), imperative, ≤72 chars, optional body.
   - PR description for `develop`: Summary, Changes per module, Migrations (yes/no + notes), How to test, Risks.

Finish with a short table of the checklist results and the drafts.
