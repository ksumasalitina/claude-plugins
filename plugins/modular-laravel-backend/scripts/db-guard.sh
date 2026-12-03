#!/usr/bin/env bash
# PreToolUse (Bash + database MCP tools): database guard.
# - Denies DROP / TRUNCATE sent to a database (SQL clients, tinker, artisan db, MCP SQL tools),
#   except on scratch databases named *_migration_copy (see the db-migration skill).
# - Denies connections to anything but the local dev DB: non-local hosts, ssh tunnels,
#   DB URLs, artisan --env=production / APP_ENV=production.
# Extra allowed hosts: MODULAR_LARAVEL_DB_ALLOWED_HOSTS="db.local other-host" (space separated).
# Works for every agent: agent.sh reads its payload and answers in its format.
set -uo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/agent.sh"

read_hook_input "$@"
hook_event_is PreToolUse || exit 0
tool="$(hook_tool)"

decide() { # $1 = deny|ask, $2 = reason
  if [[ "$1" == "ask" ]]; then emit_ask "$2"; else emit_deny "$2"; fi
}

local_hosts=" localhost 127.0.0.1 ::1 0.0.0.0 mysql mariadb pgsql postgres postgresql redis sqlite host.docker.internal ${MODULAR_LARAVEL_DB_ALLOWED_HOSTS:-} "
is_local_host() { [[ "$local_hosts" == *" $(tr '[:upper:]' '[:lower:]' <<<"$1") "* ]]; }

# DROP/TRUNCATE in SQL or Laravel code. Arg: text. Ignores statements on *_migration_copy.
destructive_sql() {
  local sql
  # Lowercase, then remove whole statements that target a *_migration_copy scratch database.
  sql="$(tr '[:upper:]' '[:lower:]' <<<"$1" \
    | sed -E 's/(drop|truncate)[[:space:]]+(table|database|schema)?[[:space:]]*(if[[:space:]]+exists[[:space:]]+)?[^[:space:];]*_migration_copy[^[:space:];]*//g')"
  grep -qE '(^|[^[:alnum:]_])(drop[[:space:]]+(table|database|schema|view|index|column|user|trigger|procedure|function|constraint|foreign|primary)|truncate([[:space:]]+table)?[[:space:]]+[`"'"'"'[:alnum:]_])' <<<"$sql" \
    || grep -qE 'Schema::(drop|dropIfExists|dropAllTables|dropAllViews|dropColumns)[[:space:]]*\(|->(truncate|dropColumn|dropTable)[[:space:]]*\(|::truncate[[:space:]]*\(' <<<"$1" \
    || grep -qE '(^|[^[:alnum:]_])(flushdb|flushall)([^[:alnum:]_]|$)' <<<"$sql"
}

# Non-local hosts in DB URLs (mysql://u:p@host/db, jdbc:mysql://host:3306/db). Prints the first one.
remote_url_host() {
  local h
  while IFS= read -r h; do
    [[ -z "$h" ]] && continue
    is_local_host "$h" || { echo "$h"; return 0; }
  done < <(grep -oiE '(jdbc:)?(mysql|mariadb|postgres|postgresql|pgsql|sqlserver|redis|rediss)://([^@/[:space:]"'"'"']*@)?[^:/?[:space:]"'"'"']+' <<<"$1" \
             | sed -E 's#^.*://([^@]*@)?##')
  return 1
}

case "$tool" in
  Bash)
    cmd="$(hook_field command)"
    db_client='(^|[;&|({[:space:]/"'"'"'])(mysql|mariadb|mysqldump|mariadb-dump|mysqladmin|psql|pg_dump|pg_restore|sqlite3|redis-cli|mongosh|mongo)([[:space:]]|$)|artisan[[:space:]]+(tinker|db([[:space:]]|$)|db:)|sail[[:space:]]+(mysql|mariadb|psql|redis|tinker)'
    talks_to_db=false
    grep -qE "$db_client" <<<"$cmd" && talks_to_db=true

    # Production / non-local environments.
    if grep -qiE '(--env[= ]+|APP_ENV=)(prod|production|staging|acc|acceptance)([^[:alnum:]]|$)' <<<"$cmd"; then
      decide deny "Database guard: commands against production/staging environments are not allowed. Use the local dev environment."
    fi
    if h="$(remote_url_host "$cmd")"; then
      decide deny "Database guard: '$h' is not the local dev database. Only localhost / Sail containers are allowed (extend with MODULAR_LARAVEL_DB_ALLOWED_HOSTS)."
    fi
    if grep -qE '(^|[[:space:];&|])DB_HOST=' <<<"$cmd"; then
      h="$(grep -oE 'DB_HOST=["'"'"']?[^[:space:]"'"'"';&|]+' <<<"$cmd" | head -n1 | sed -E 's/^DB_HOST=["'"'"']?//')"
      is_local_host "$h" || decide deny "Database guard: DB_HOST=$h is not the local dev database."
    fi

    if $talks_to_db; then
      if grep -qE '(^|[;&|[:space:]])(ssh|kubectl|gcloud|aws|heroku|forge|vapor|ploi)([[:space:]]|$)' <<<"$cmd"; then
        decide deny "Database guard: database access through ssh / cloud CLIs (remote databases) is not allowed. Use the local dev DB."
      fi
      # -h host / -hhost / --host=host / --host host
      while IFS= read -r h; do
        [[ -z "$h" ]] && continue
        is_local_host "$h" || decide deny "Database guard: host '$h' is not the local dev database. Only localhost / Sail containers are allowed (extend with MODULAR_LARAVEL_DB_ALLOWED_HOSTS)."
      done < <(grep -oE '(^|[[:space:]])(-h[[:space:]]*|--host[= ])[^-[:space:]][^[:space:]]*' <<<"$cmd" \
                 | sed -E 's/^[[:space:]]*(-h[[:space:]]*|--host[= ])//; s/["'"'"']//g')
      if destructive_sql "$cmd"; then
        decide deny "Database guard: DROP / TRUNCATE (or flush) is blocked. Write a migration with a down() instead, or let the developer run it. Scratch databases named *_migration_copy are exempt."
      fi
    fi
    ;;
  mcp__*)
    # Database MCP tools only (e.g. PhpStorm execute_sql_query / create_database_connection). Agents whose
    # MCP hook has no tool-name matcher (Cursor) send every MCP call here.
    grep -qiE 'sql|database|query|(^|_)db(_|$)' <<<"$tool" || exit 0
    payload="$(jq -c '.tool_input // {}' <<<"$INPUT")"
    if destructive_sql "$(jq -r '[.. | strings] | join("\n")' <<<"$payload")"; then
      decide deny "Database guard: DROP / TRUNCATE through $tool is blocked. Write a migration with a down() instead, or let the developer run it."
    fi
    if h="$(remote_url_host "$payload")"; then
      decide deny "Database guard: '$h' is not the local dev database."
    fi
    h="$(jq -r '[.. | objects | (.host? // .hostname? // .server? // empty) | strings] | first // empty' <<<"$payload")"
    if [[ -n "$h" ]] && ! is_local_host "$h"; then
      decide deny "Database guard: host '$h' is not the local dev database."
    fi
    ;;
esac
exit 0
