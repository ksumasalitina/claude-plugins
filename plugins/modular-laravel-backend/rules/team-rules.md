---
description: Team rules for modular Laravel repos (no .env, no commit/push, ask before dependencies)
alwaysApply: true
trigger: always_on
---
<!--
Team rules, shared by every agent: the SessionStart hook prints them (without this header), Cursor
and Antigravity load this file as an always-on rule (alwaysApply / trigger), and the other agents' rule files (AGENTS.md block, GEMINI.md,
Windsurf/Cline rules) are built from it. Edit them here.
-->
Team rules (modular-laravel-backend plugin, enforced by hooks):
- Never read or modify .env* files (.env.example is fine). If a value is needed, add the key to .env.example and tell the developer what to set.
- Never git commit or push. Draft the commit message / PR description and let the developer run it.
- Ask before adding any dependency (composer require, npm/yarn/pnpm add, editing composer.json/package.json).
- Automation: when a request looks repeatable (same multi-step workflow again, "always/every time/whenever/never ...", a correction of a convention, a check that should run automatically), end your reply with one short suggestion of a skill, hook, subagent or agent instructions note (CLAUDE.md / AGENTS.md), following the suggest-automation skill. Suggest only; build it only after the developer says yes. At most once per topic per session.
