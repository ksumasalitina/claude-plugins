---
name: project-claude-md
description: Create or refresh a project CLAUDE.md for a modular Laravel repo, modelled on a good existing team CLAUDE.md (commands, module loading, tenancy/permissions, entity conventions, business-critical areas, gotchas). Use when a repo has no CLAUDE.md or it is outdated.
---

# Project CLAUDE.md

Goal: a CLAUDE.md that tells Claude what is **specific to this repo**. Team-wide conventions already come from the modular-laravel-backend plugin (skills, SessionStart hook), so don't repeat them at length; link to the skills instead.

## Gather (read-only, never open `.env*`)
- `composer.json` (Laravel/PHP/Filament/Livewire versions, notable packages), `package.json` scripts, `docker-compose.yml`/`compose.yaml` services.
- `modules_statuses.json`, `modules/Core/Providers/*` (how modules, routes, migrations, lang are loaded; `MAX_VERSIONED_FILE` if present).
- Panel providers (`grep -rn "extends PanelProvider" modules`), auth guards (`config/auth.php`), tenancy (`Context::`, host/domain resolution).
- `.github/workflows/*` (target branch, shared workflow), `phpunit.xml` (suites), README and `technical-docs/` / `docs/` if present.
- Domain hot spots: biggest modules (`du -s modules/* | sort -n | tail`), payment/webhook/formula/queue code.

## Write, in this order (keep it under ~150 lines)
1. **What this is**: one paragraph — product, stack versions, where code lives, panels/portals.
2. **Commands**: Sail up, migrate + which module seeders work, dev server, queues, pint, tests (say honestly if there is no working suite), asset builds per theme.
3. **Architecture**: module loading, tenancy, auth guards, permissions, Filament panels and discovery paths.
4. **Entity conventions** only where this repo deviates from the standard Fields-enum pattern.
5. **Business-critical areas**: money flows, formulas, external integrations (webhooks, gateways), jobs needing workers.
6. **Gotchas**: caches that freeze config/routes, stale seeders/factories, legacy files that look live but aren't.

If the user points to a sibling repo with a good CLAUDE.md, use it as the reference for tone and density. Aim for: concrete paths, class names and commands, no generic advice. If a CLAUDE.md exists, update it in place and keep correct content.
