#!/usr/bin/env bash
# Installs modular-laravel-backend into a project for agents that have no plugin system.
#
#   bash scripts/install.sh <project> [--agent <ids>] [--shared] [--force] [--uninstall]
#
# --agent: comma-separated or repeated: antigravity, windsurf, cline, opencode, other, codex, or all
#          (all = antigravity, windsurf, cline, opencode, other). Default: all.
#          codex is only for when the Codex plugin's hooks don't run for you: it writes .codex/hooks.json,
#          so don't also approve the plugin's hooks, or every check runs twice.
# --shared: commit the copied scripts (.modular-laravel/ is not added to .gitignore).
# --force:  replace a skill folder of the same name that this installer didn't write.
# --uninstall: remove everything this installer wrote, for every agent, whatever --agent says.
#
# Safe to re-run. Every file or entry it writes is marked (hook commands run .modular-laravel/scripts/,
# files carry "modular-laravel:"), and uninstall removes only marked ones. JSON files with comments
# are refused rather than rewritten. Needs bash and jq.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"   # the plugin folder
DEST_NAME=".modular-laravel"
SKILL_MARK=".installed-by-modular-laravel"
FILE_MARK="modular-laravel:installed"
BLOCK_START="<!-- modular-laravel:start -->"
BLOCK_END="<!-- modular-laravel:end -->"

project=""; agents=""; shared=false; force=false; uninstall=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --agent) agents="${agents},${2:-}"; shift 2 ;;
    --agent=*) agents="${agents},${1#--agent=}"; shift ;;
    --shared) shared=true; shift ;;
    --force) force=true; shift ;;
    --uninstall) uninstall=true; shift ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; exit 1 ;;
    *) project="$1"; shift ;;
  esac
done
[[ -n "$project" && -d "$project" ]] || { echo "Usage: install.sh <project-folder> [--agent ...]" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }
P="$(cd "$project" && pwd)"
[[ "$P" == "$SRC" || "$P/" == "$SRC/"* ]] && { echo "Point install.sh at your project, not at the plugin." >&2; exit 1; }

agents="${agents#,}"; [[ -n "$agents" ]] || agents="all"
agents="$(tr ',' '\n' <<<"$agents" | sed 's/^ *//; s/ *$//' | grep -v '^$' | sort -u | tr '\n' ' ')"
[[ " $agents " == *" all "* ]] && agents="$agents antigravity windsurf cline opencode other"
for a in $agents; do
  case "$a" in antigravity|windsurf|cline|opencode|other|codex|all) ;; *) echo "Unknown agent: $a (antigravity, windsurf, cline, opencode, other, codex, all)" >&2; exit 1 ;; esac
done
want() { [[ " $agents " == *" $1 "* ]]; }

log() { echo "  $*"; }
rel() { echo "${1#"$P"/}"; }

# ---- JSON helpers ----

# The config file as JSON, or stop: a file that jq can't read (JSONC, say) is never rewritten.
json_in() { # $1 = file
  if [[ ! -s "$1" ]]; then echo '{}'; return; fi
  jq -e 'type == "object"' "$1" >/dev/null 2>&1 \
    || { echo "$(rel "$1") is not plain JSON (comments?). Remove the comments or add the hooks by hand, then re-run." >&2; exit 1; }
  cat "$1"
}

# jq filter that deletes our hook entries ({command: ".../.modular-laravel/scripts/..."}) at any depth,
# then matcher groups and event arrays left empty.
STRIP='
  def ours: type == "object" and (.command? // "" | tostring | contains(".modular-laravel/scripts/"));
  walk(if type == "array" then map(select(ours | not)) else . end)
  | walk(if type == "array" then map(select((type == "object" and has("hooks") and (.hooks | type == "array") and (.hooks | length == 0)) | not)) else . end)
  | if (.hooks? | type) == "object" then .hooks |= with_entries(select(.value != [])) else . end'

# Drops blank lines at the end of a file (left by a block or line we appended).
trim_trailing_blank() { # $1 = file
  local tmp; tmp="$(mktemp)"
  awk '{ lines[NR] = $0 } END { n = NR; while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }' "$1" >"$tmp"
  mv "$tmp" "$1"
}

write_json() { # $1 = file, $2 = json
  mkdir -p "$(dirname "$1")"
  local tmp; tmp="$(mktemp)"
  jq . <<<"$2" >"$tmp" && mv "$tmp" "$1"
}

# Removes our entries from a JSON hooks file; deletes the file when nothing else is left in it.
strip_json_file() { # $1 = file
  [[ -f "$1" ]] && grep -q '.modular-laravel/scripts/' "$1" || return 0
  local cur out
  cur="$(json_in "$1")"
  out="$(jq "$STRIP" <<<"$cur")"
  if jq -e '. == {} or . == {hooks: {}} or . == {version: 1, hooks: {}}' >/dev/null <<<"$out"; then
    rm -f "$1"; log "Removed $(rel "$1")"
  else
    write_json "$1" "$out"; log "Removed our hooks from $(rel "$1")"
  fi
}

# ---- Shared pieces ----

copy_core() {
  local d="$P/$DEST_NAME"
  rm -rf "$d/scripts" "$d/rules"
  mkdir -p "$d"
  cp -R "$SRC/scripts" "$SRC/rules" "$d/"
  rm -f "$d/scripts/install.sh"
  jq -r '.version' "$SRC/.claude-plugin/plugin.json" >"$d/VERSION"
  if ! $shared; then
    touch "$P/.gitignore"
    grep -qxF "$DEST_NAME/" "$P/.gitignore" || { printf '\n%s\n' "$DEST_NAME/" >>"$P/.gitignore"; log "Added $DEST_NAME/ to .gitignore"; }
  fi
  log "Copied the hook scripts to $DEST_NAME/ (version $(cat "$d/VERSION"))"
}

team_rules_text() {
  bash -c 'source "$1/scripts/lib.sh"; team_rules' _ "$SRC"
}

install_skills() { # $1 = skills folder, relative to the project
  local root="$P/$1" s name target n=0 skipped=""
  mkdir -p "$root"
  for s in "$SRC"/skills/*/; do
    name="$(basename "$s")"; target="$root/$name"
    if [[ -e "$target" && ! -f "$target/$SKILL_MARK" ]] && ! $force; then
      skipped="$skipped $name"; continue
    fi
    rm -rf "$target"; cp -R "$s" "$target"; touch "$target/$SKILL_MARK"; n=$((n + 1))
  done
  log "Copied $n skills to $1/"
  [[ -z "$skipped" ]] || log "Skipped skills you already have in $1/:$skipped (use --force to replace them)"
}

remove_skills() {
  local d
  for d in .windsurf/skills .cline/skills .opencode/skills .agents/skills; do
    [[ -d "$P/$d" ]] || continue
    while IFS= read -r m; do rm -rf "$(dirname "$m")"; done < <(find "$P/$d" -maxdepth 2 -name "$SKILL_MARK" 2>/dev/null)
    rmdir "$P/$d" 2>/dev/null && log "Removed $d/" || true
  done
}

write_rule_file() { # $1 = file relative to project, $2 = frontmatter ("" for none)
  local f="$P/$1"
  if [[ -f "$f" ]] && ! grep -q "$FILE_MARK" "$f"; then log "Skipped $1: you have a file there"; return; fi
  mkdir -p "$(dirname "$f")"
  { [[ -n "$2" ]] && printf -- '---\n%s\n---\n\n' "$2"; team_rules_text; printf '\n<!-- %s (scripts/install.sh) -->\n' "$FILE_MARK"; } >"$f"
  log "Wrote $1"
}

agents_md_block() {
  local f="$P/AGENTS.md" tmp block
  block="$BLOCK_START
$(team_rules_text)

Skills for this repo's modular Laravel work are in .agents/skills (or your agent's own skills folder).
$BLOCK_END"
  tmp="$(mktemp)"
  if [[ -f "$f" ]] && grep -qF "$BLOCK_START" "$f"; then
    # Replace the block where it is. (BSD awk can't take a multi-line -v value, so read it from a file.)
    local bf; bf="$(mktemp)"; printf '%s\n' "$block" >"$bf"
    awk -v s="$BLOCK_START" -v e="$BLOCK_END" -v bf="$bf" '
      $0 == s { while ((getline l < bf) > 0) print l; skip = 1; next } skip && $0 == e { skip = 0; next } !skip { print }' "$f" >"$tmp"
    rm -f "$bf"
  else
    { if [[ -s "$f" ]]; then cat "$f"; echo; fi; echo "$block"; } >"$tmp"
  fi
  mv "$tmp" "$f"
  log "Updated the team rules block in AGENTS.md"
}

remove_agents_md_block() {
  local f="$P/AGENTS.md" tmp
  [[ -f "$f" ]] && grep -qF "$BLOCK_START" "$f" || return 0
  tmp="$(mktemp)"
  awk -v s="$BLOCK_START" -v e="$BLOCK_END" '$0 == s { skip = 1; next } skip && $0 == e { skip = 0; next } !skip { print }' "$f" \
    | awk 'NF { blank = 0 } !NF { if (++blank > 1) next } { print }' >"$tmp"
  if [[ -z "$(tr -d '[:space:]' <"$tmp")" ]]; then rm -f "$f" "$tmp"; log "Removed AGENTS.md"
  else mv "$tmp" "$f"; trim_trailing_blank "$f"; log "Removed the team rules block from AGENTS.md"; fi
}

# ---- Subagents (agents/*.md, Claude Code frontmatter) for other agents ----

agent_field() { # $1 = file, $2 = key: the frontmatter value
  awk -v k="$2" 'NR == 1 && /^---$/ { fm = 1; next } fm && /^---$/ { exit } fm && index($0, k ": ") == 1 { print substr($0, length(k) + 3); exit }' "$1"
}
agent_body() { # $1 = file: the text after the frontmatter
  awk 'NR == 1 && /^---$/ { fm = 1; next } fm && /^---$/ { fm = 0; next } !fm { print }' "$1" | sed -e '/./,$!d'
}
has_tool() { [[ ", $(agent_field "$1" tools), " == *", $2, "* ]]; }
yaml_str() { jq -Rn --arg s "$1" '$s'; }  # a JSON string is a valid YAML string

REVIEWERS="laravel-reviewer api-reviewer migration-reviewer"

# Windsurf, Cline and plain agents have no subagents: one skill with the reviewers' checklists.
install_review_skill() { # $1 = skills folder, relative to the project
  local d="$P/$1/review-changes" r
  if [[ -e "$d" && ! -f "$d/$SKILL_MARK" ]] && ! $force; then log "Skipped $1/review-changes: you have one"; return; fi
  rm -rf "$d"; mkdir -p "$d/references"
  for r in $REVIEWERS; do agent_body "$SRC/agents/$r.md" >"$d/references/$r.md"; done
  cat >"$d/SKILL.md" <<'EOF2'
---
name: review-changes
description: Review the current diff of a modular Laravel project before a PR, for real bugs and team conventions, API breaking changes / N+1 / missing auth, and migration safety. Use after a feature or fix is implemented, when asked to review changes, or before preparing a PR.
---

# Review changes

These are the plugin's reviewer checklists, for agents without subagents. Don't edit files while reviewing.

1. Scope: `git status --short`, `git diff`, `git diff develop...HEAD` (untracked files too).
2. Run the checklists that apply, one after the other, each as written:
   - Always: `references/laravel-reviewer.md` (conventions and bugs).
   - Routes, controllers, FormRequests, API Resources, GraphQL types or the queries behind them changed: `references/api-reviewer.md`.
   - Anything under `modules/*/Database/Migrations` or `database/migrations` changed: `references/migration-reviewer.md`.
3. Report findings per checklist, most severe first, with file:line. Say which checklists you skipped and why.
EOF2
  touch "$d/$SKILL_MARK"
  log "Added the review-changes skill to $1/"
}

# OpenCode subagents: .opencode/agents/<name>.md (mode: subagent; read-only ones may not edit).
install_opencode_agents() {
  local d="$P/.opencode/agents" f name n=0
  mkdir -p "$d"
  for f in "$SRC"/agents/*.md; do
    name="$(basename "$f" .md)"
    if [[ -f "$d/$name.md" ]] && ! grep -q "$FILE_MARK" "$d/$name.md"; then log "Skipped .opencode/agents/$name.md: you have one"; continue; fi
    {
      echo "---"
      echo "description: $(yaml_str "$(agent_field "$f" description)")"
      echo "mode: subagent"
      echo "permission:"
      if has_tool "$f" Edit || has_tool "$f" Write; then echo "  edit: allow"; else echo "  edit: deny"; fi
      if has_tool "$f" Bash; then echo "  bash: allow"; else echo "  bash: deny"; fi
      echo "---"
      echo
      agent_body "$f"
      printf '
<!-- %s (scripts/install.sh, from agents/%s.md) -->
' "$FILE_MARK" "$name"
    } >"$d/$name.md"
    n=$((n + 1))
  done
  log "Added $n subagents to .opencode/agents/"
}

# Antigravity subagent frontmatter: its own tool names and models.
antigravity_agent() { # $1 = source agent file
  local f="$1" tools=() model
  has_tool "$f" Read && tools+=(read_file)
  { has_tool "$f" Bash || has_tool "$f" Grep || has_tool "$f" Glob; } && tools+=(run_command)
  has_tool "$f" Edit && tools+=(edit_file)
  has_tool "$f" Write && tools+=(write_file)
  case "$(agent_field "$f" model)" in opus) model=pro ;; haiku) model=flash ;; *) model=inherit ;; esac
  echo "---"
  echo "name: $(agent_field "$f" name)"
  echo "description: $(yaml_str "$(agent_field "$f" description)")"
  echo "mainAgent: false"
  echo "subagent: true"
  echo "model: $model"
  echo "tools: [$(IFS=,; echo "${tools[*]}" | sed 's/,/, /g')]"
  echo "---"
  echo
  agent_body "$f"
}

# ---- Agents ----

# Antigravity loads plugins copied into the workspace's .agents/plugins/. This builds a copy of the plugin
# there with Antigravity's own subagent frontmatter (agents/ in the plugin source is Claude Code's).
install_antigravity() {
  echo "Antigravity"
  local d="$P/.agents/plugins/modular-laravel-backend" f
  if [[ -e "$d" && ! -f "$d/$SKILL_MARK" ]]; then log "Skipped .agents/plugins/modular-laravel-backend: you have a folder there"; return; fi
  rm -rf "$d"; mkdir -p "$d/agents"
  cp -R "$SRC/.antigravity-plugin" "$SRC/hooks.json" "$SRC/scripts" "$SRC/rules" "$SRC/skills" "$d/"
  rm -f "$d/scripts/install.sh"
  for f in "$SRC"/agents/*.md; do antigravity_agent "$f" >"$d/agents/$(basename "$f")"; done
  touch "$d/$SKILL_MARK"
  log "Built the plugin in .agents/plugins/modular-laravel-backend/ (skills, subagents, hooks, team rules)"
}

install_windsurf() {
  echo "Windsurf"
  local f="$P/.windsurf/hooks.json" cfg c
  cfg="$(json_in "$f")"
  c() { echo "bash $DEST_NAME/scripts/$1 --agent windsurf"; }
  cfg="$(jq "$STRIP" <<<"$cfg" | jq \
    --arg guard "$(c guard.sh)" --arg db "$(c db-guard.sh)" --arg pint "$(c pint-file.sh)" \
    --arg gate "$(c quality-gate.sh)" --arg notify "$(c notify.sh)" '
    .hooks //= {}
    | .hooks.pre_read_code += [{command: $guard}]
    | .hooks.pre_write_code += [{command: $guard}]
    | .hooks.pre_run_command += [{command: $guard}, {command: $db}]
    | .hooks.pre_mcp_tool_use += [{command: $db}]
    | .hooks.post_write_code += [{command: $pint}]
    | .hooks.post_cascade_response += [{command: $gate}, {command: $notify}]')"
  write_json "$f" "$cfg"
  log "Added hooks to .windsurf/hooks.json"
  install_skills .windsurf/skills
  install_review_skill .windsurf/skills
  write_rule_file .windsurf/rules/modular-laravel.md "trigger: always_on
description: Team rules for modular Laravel repos"
}

cline_script() { # $@ = scripts to run, in order
  cat <<EOF
#!/bin/sh
# $FILE_MARK: Cline hook for modular-laravel-backend (scripts/install.sh). Runs: $*
# Prints the first {"cancel":true} answer, else the last answer. Missing scripts or jq: allow.
root="\$(cd "\$(dirname "\$0")/../.." && pwd)"
dir="\$root/$DEST_NAME/scripts"
[ -d "\$dir" ] && command -v jq >/dev/null 2>&1 || exit 0
input="\$(cat)"
last=""
for s in $*; do
  out="\$(printf '%s' "\$input" | CLAUDE_PROJECT_DIR="\$root" bash "\$dir/\$s" --agent cline 2>/dev/null)"
  case "\$out" in *'"cancel":true'*) printf '%s\n' "\$out"; exit 0 ;; esac
  [ -n "\$out" ] && last="\$out"
done
[ -n "\$last" ] && printf '%s\n' "\$last"
exit 0
EOF
}

install_cline() {
  echo "Cline"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) log "Cline hooks don't run on Windows: skipped the hooks (skills and rules are still added)." ;;
    *)
      local d="$P/.clinerules/hooks" ev scripts
      mkdir -p "$d"
      for ev in PreToolUse PostToolUse TaskStart TaskComplete; do
        case "$ev" in
          PreToolUse) scripts="guard.sh db-guard.sh" ;;
          PostToolUse) scripts="pint-file.sh" ;;
          TaskStart) scripts="project-context.sh" ;;
          TaskComplete) scripts="quality-gate.sh notify.sh" ;;
        esac
        if [[ -f "$d/$ev" ]] && ! grep -q "$FILE_MARK" "$d/$ev"; then
          log "Skipped .clinerules/hooks/$ev: you already have a hook there. Call our scripts from it by hand if you want them."
          continue
        fi
        # shellcheck disable=SC2086
        cline_script $scripts >"$d/$ev"
        chmod 755 "$d/$ev"
      done
      log "Added hooks to .clinerules/hooks/"
      ;;
  esac
  install_skills .cline/skills
  install_review_skill .cline/skills
  write_rule_file .clinerules/modular-laravel.md ""
}

install_opencode() {
  echo "OpenCode"
  local f="$P/.opencode/plugins/modular-laravel.js"
  if [[ -f "$f" ]] && ! grep -q "modular-laravel:plugin" "$f"; then
    log "Skipped .opencode/plugins/modular-laravel.js: you have a file there"
  else
    mkdir -p "$(dirname "$f")"; cp "$SRC/templates/opencode/modular-laravel.js" "$f"
    log "Added .opencode/plugins/modular-laravel.js"
  fi
  install_skills .opencode/skills
  install_opencode_agents
  agents_md_block
}

install_other() {
  echo "Other agents (basic)"
  install_skills .agents/skills
  install_review_skill .agents/skills
  agents_md_block
}

install_codex() {
  echo "Codex (hooks fallback)"
  local f="$P/.codex/hooks.json" cfg
  cfg="$(json_in "$f")"
  # Codex runs hooks in the session folder, which may be below the project root.
  local c='bash "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/'"$DEST_NAME"'/scripts/%s" --agent codex'
  cfg="$(jq "$STRIP" <<<"$cfg" | jq \
    --arg ctx "$(printf "$c" project-context.sh)" --arg guard "$(printf "$c" guard.sh)" --arg db "$(printf "$c" db-guard.sh)" \
    --arg pint "$(printf "$c" pint-file.sh)" --arg gate "$(printf "$c" quality-gate.sh)" --arg notify "$(printf "$c" notify.sh)" '
    def h($cmd; $t): {type: "command", command: $cmd, timeout: $t};
    .hooks //= {}
    | .hooks.SessionStart += [{hooks: [h($ctx; 15)]}]
    | .hooks.PreToolUse += [{matcher: "Bash|apply_patch", hooks: [h($guard; 10)]},
                            {matcher: "Bash|mcp__.*(sql|database|query).*", hooks: [h($db; 10)]}]
    | .hooks.PostToolUse += [{matcher: "apply_patch", hooks: [h($pint; 60)]}]
    | .hooks.Stop += [{hooks: [h($gate; 600), h($notify; 10)]}]')"
  write_json "$f" "$cfg"
  log "Added hooks to .codex/hooks.json. In Codex, run /hooks and approve them."
  log "Don't also approve the Codex plugin's hooks, or every check runs twice."
  install_skills .agents/skills
  agents_md_block
}

uninstall_all() {
  echo "Removing modular-laravel-backend from $P"
  strip_json_file "$P/.windsurf/hooks.json"
  strip_json_file "$P/.codex/hooks.json"
  local f
  for f in "$P"/.clinerules/hooks/*; do
    [[ -f "$f" ]] && grep -q "$FILE_MARK" "$f" && rm -f "$f" && log "Removed $(rel "$f")"
  done
  rmdir "$P/.clinerules/hooks" 2>/dev/null || true
  for f in "$P/.windsurf/rules/modular-laravel.md" "$P/.clinerules/modular-laravel.md"; do
    [[ -f "$f" ]] && grep -q "$FILE_MARK" "$f" && rm -f "$f" && log "Removed $(rel "$f")"
  done
  f="$P/.opencode/plugins/modular-laravel.js"
  [[ -f "$f" ]] && grep -q "modular-laravel:plugin" "$f" && rm -f "$f" && log "Removed $(rel "$f")"
  for f in "$P"/.opencode/agents/*.md; do
    [[ -f "$f" ]] && grep -q "$FILE_MARK" "$f" && rm -f "$f" && log "Removed $(rel "$f")"
  done
  f="$P/.agents/plugins/modular-laravel-backend"
  [[ -f "$f/$SKILL_MARK" ]] && rm -rf "$f" && log "Removed $(rel "$f")/"
  remove_skills
  remove_agents_md_block
  if [[ -d "$P/$DEST_NAME" ]]; then rm -rf "${P:?}/$DEST_NAME"; log "Removed $DEST_NAME/"; fi
  if [[ -f "$P/.gitignore" ]] && grep -qxF "$DEST_NAME/" "$P/.gitignore"; then
    local tmp; tmp="$(mktemp)"; grep -vxF "$DEST_NAME/" "$P/.gitignore" >"$tmp" || true; mv "$tmp" "$P/.gitignore"
    trim_trailing_blank "$P/.gitignore"
    [[ -s "$P/.gitignore" ]] || rm -f "$P/.gitignore"  # we created it
    log "Removed $DEST_NAME/ from .gitignore"
  fi
  # Folders we may have created and left empty.
  for f in .windsurf/rules .windsurf .clinerules .cline .opencode/plugins .opencode/agents .opencode .codex .agents/plugins .agents; do
    rmdir "$P/$f" 2>/dev/null || true
  done
}

if $uninstall; then
  uninstall_all
  exit 0
fi

echo "Installing modular-laravel-backend into $P for:$(for a in $agents; do [[ $a == all ]] || printf ' %s' "$a"; done)"
copy_core
want antigravity && install_antigravity
want windsurf && install_windsurf
want cline && install_cline
want opencode && install_opencode
want other && install_other
want codex && install_codex

echo
echo "Next:"
want antigravity && echo "  Antigravity: restart agy in $P; check /plugin list and /hooks. Don't also install the plugin with agy plugin install."
want windsurf && echo "  Windsurf: open $P as the workspace (hooks run from the workspace root). Restart it if it was open."
want cline && echo "  Cline: restart it; hooks are in .clinerules/hooks/ (macOS and Linux only)."
want opencode && echo "  OpenCode: restart it so it loads .opencode/plugins/modular-laravel.js."
want codex && echo "  Codex: run codex in $P, then /hooks and approve the hooks."
echo "  Re-run this after updating the plugin, to copy the new scripts. Remove with: bash $SRC/scripts/install.sh $P --uninstall"
