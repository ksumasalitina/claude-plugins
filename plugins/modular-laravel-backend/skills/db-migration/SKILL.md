---
name: db-migration
description: Plan and write a safe database migration in a modular Laravel project — backward-compatible (expand/contract) steps, a real rollback, and a test run on a copy of the local dev database before touching the real one. Use when a column/table/index is renamed, dropped, retyped or made required, data must be backfilled, a table is large, or the developer asks for a "safe", "zero-downtime" or "reversible" migration.
---

# Safe migrations

`module-entity` covers the file shape (Fields enum, `V1` folder, timestamp). This skill covers **safety**. Production runs the migration while the *previous* release's code is still serving requests, so every migration must work with both the old and the new code.

## 1. Study first
- The module's existing migrations in `modules/{M}/Database/Migrations/V1/` and the entity's `{Entity}Fields` enum.
- Where the column/table is used: `grep -rn "{Entity}Fields::X" modules app` plus Filament resources, API resources, jobs, raw SQL.
- Which DB the project uses: check `config/database.php` default and `.env.example` (`DB_CONNECTION`). Never open `.env`.
- Is the table large in production (orders, transactions, properties, logs, messages)? If unsure, ask.

## 2. Pick the backward-compatible steps
Split risky changes into releases (**expand → migrate data → contract**). Each numbered step is its own migration and, where marked, its own deploy:

| Change | Safe sequence |
|---|---|
| Add a column | Add it `nullable()` or with a `default()`. Make it required later in a separate migration, after a backfill. |
| Make a column required | 1) backfill nulls (chunked) → 2) next release: `->nullable(false)->change()`. |
| Rename a column | 1) add new column, write to both in code, backfill → 2) read from new → 3) later release: drop old. Never `renameColumn` on a live table. |
| Change a type | Same as rename (new column + backfill), unless it only widens (`varchar(100)`→`varchar(255)`, `int`→`bigint` on a small table). |
| Drop a column/table | 1) release where code no longer reads/writes it (remove from Fields enum, `#[Fillable]`, resources, Filament) → 2) next release: drop. |
| Add an index / FK on a large table | Own migration, nothing else in it. On MySQL 8 prefer online DDL: `DB::statement('ALTER TABLE … ADD INDEX …, ALGORITHM=INPLACE, LOCK=NONE')`. Mention expected lock time in the PR. |
| Backfill data | Not in the schema migration for big tables: an artisan command or queued job using `chunkById()`, idempotent, re-runnable. Small tables: a separate data migration with `chunkById()`. |
| Enum/status values | Add new values first; remove old ones only after no row and no code uses them. |

Tell the developer which steps belong in **this** PR and which in a follow-up, and write the follow-up as a TODO in the PR description.

## 3. Write it
- `up()` does one logical step. No model classes inside migrations (they change over time): use `DB::table({Entity}Fields::table())` with `chunkById` for data.
- `down()` truly reverses `up()`: drops what was added, in reverse order (FKs before columns), restores what was changed. If a step cannot be reversed without data loss (a drop), say so in a comment and make `down()` recreate the structure (nullable) so a rollback at least doesn't crash.
- Never edit a migration that may have run on staging/production; add a new one.
- Foreign keys: indexed, explicit `onDelete`. Defaults for status columns via the enum `->value`.

## 4. Test it on a copy (never on the shared/remote DB)
Only local dev. The database guard hook blocks remote hosts and `DROP`/`TRUNCATE`, except on databases named `*_migration_copy`.

**MySQL/MariaDB under Sail** (credentials stay inside the container; nothing reads `.env`):
```bash
DB=$(./vendor/bin/sail exec mysql printenv MYSQL_DATABASE | tr -d '\r')
./vendor/bin/sail exec mysql bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "CREATE DATABASE IF NOT EXISTS \`${MYSQL_DATABASE}_migration_copy\`" && mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines "$MYSQL_DATABASE" | mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "${MYSQL_DATABASE}_migration_copy"'
APP=$(grep -E '^APP_SERVICE=' .env.example | cut -d= -f2); APP=${APP:-laravel.test}
run() { ./vendor/bin/sail exec -e DB_DATABASE="${DB}_migration_copy" "$APP" php artisan "$@"; }
```
(the database service may be called `mariadb`/`pgsql` — check `docker-compose.yml`).

**SQLite**: `cp database/database.sqlite database/migration_copy.sqlite` and `run() { DB_DATABASE="$PWD/database/migration_copy.sqlite" php artisan "$@"; }`.

Then, against the copy:
1. `run migrate --pretend` — read the SQL; look for table rebuilds, locks, implicit drops.
2. `run migrate` — must succeed on realistic data (duplicates for new unique keys, nulls for new NOT NULL, orphans for new FKs).
3. Spot-check the data: `run tinker --execute "…"` (row counts, backfilled values).
4. `run migrate:rollback --step=N` (N = new migrations; the guard will ask — that's expected) — must succeed and leave the schema as before.
5. `run migrate` again — up/down/up must be clean.
6. Clean up: `./vendor/bin/sail exec mysql bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "DROP DATABASE \`${MYSQL_DATABASE}_migration_copy\`"'` or `rm database/migration_copy.sqlite`.

Run the module tests too (`artisan test modules/{M}/Tests`); the Stop hook does it anyway.

## 5. Finish
- Run the `migration-reviewer` agent on the diff.
- Report: the step plan (this PR vs follow-ups), files, the copy-test results (pretend SQL highlights, up/down/up OK, data checks), expected lock/runtime on production, and whether a backfill command must run after deploy.
- Only migrate the real local dev DB if the developer agrees.
