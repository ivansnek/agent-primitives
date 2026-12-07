#!/usr/bin/env bash
# Shared helpers for the herd scripts (.claude/herd/*). Source it; never execute it.
# Callers run under `set -euo pipefail`.

HERD_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERD_DIR="$(cd "$HERD_SCRIPTS_DIR/.." && pwd)"          # the engine root: scripts/ templates/ tests/
HERD_TEMPLATES_DIR="$HERD_DIR/templates"
HERDR_BIN="${HERDR_BIN:-herdr}"

# The installed engine's version, as "herd@<version>". Read from ENGINE_VERSION, a plain text
# file shipped inside the engine's own skill-resource tree (not crawled from apm.yml via
# relative ".." segments: after `apm install` the deployed skill directory sits at a DIFFERENT
# depth than in the source monorepo, and the package's own apm.yml is not deployed alongside
# it at all — only the raw apm_modules/_local/<pkg>/apm.yml is, which is not reachable by
# walking up from the installed skill dir. A file inside the skill resources travels with it
# at any install depth). "herd@unknown" when absent. Recorded in the ledger as PROVENANCE
# ONLY — see herd_engine_dir below.
herd_engine_version() {
  local f="$HERD_DIR/ENGINE_VERSION" v=""
  [ -f "$f" ] && v="$(head -1 "$f" | tr -d '[:space:]')"
  printf 'herd@%s\n' "${v:-unknown}"
}

# The engine root, resolved fresh from THIS file's location on every invocation. Installed
# package roots are version-addressed, so a path captured at launch points into a directory
# the next update deletes — and --resume is exactly the path that re-renders the orchestrator
# from the current template. Never resolve a script from run.json's herd_dir.
herd_engine_dir() { printf '%s\n' "$HERD_DIR"; }

herd_log() { printf 'herd: %s\n' "$*" >&2; }
herd_die() { printf 'herd: error: %s\n' "$*" >&2; exit 1; }
herd_require() { command -v "$1" >/dev/null 2>&1 || herd_die "missing required tool: $1"; }
herd_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

herd_validate_slug() {
  [[ "$1" =~ ^[a-z][a-z0-9-]{0,19}$ ]] || herd_die "invalid slug '$1' (need ^[a-z][a-z0-9-]{0,19}$)"
}

# Default model per role. A launch flag overrides one; the chosen set is pinned in the ledger.
HERD_DEFAULT_ORCHESTRATOR_MODEL=fable
HERD_DEFAULT_PLAN_MODEL=sonnet
HERD_DEFAULT_REVIEW_MODEL=sonnet

# A model value: for claude an alias (fable, opus, sonnet, haiku) or a full id (claude-opus-5-5).
# Strict on purpose: herdr types the value into a shell pane, and a leading alphanumeric stops
# `--worker-model --slug x` from swallowing the next flag.
herd_validate_model() {                                              # FLAG VALUE
  [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || herd_die "invalid model for $1: '$2' (an alias like sonnet, or an id like claude-opus-5-5 or gpt-6.2-sol)"
}

# The family a model value names (fable/opus/sonnet/haiku), lowercased; the value itself when it
# names none. The sentinel gate matches on this, so `claude-opus-5-5` accepts "Opus 5.5".
herd_model_family() {                                                # MODEL -> family
  local m; m="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$m" in
    *fable*) echo fable ;; *opus*) echo opus ;; *sonnet*) echo sonnet ;; *haiku*) echo haiku ;;
    *) printf '%s\n' "$m" ;;
  esac
}

# ---- agent CLI adapter
# The only place that knows what each agent CLI needs. Every other script asks these functions.
HERD_DEFAULT_AGENT=claude
export HERD_AGENT="$HERD_DEFAULT_AGENT"          # assigned, never inherited; exported for render.sh

herd_validate_agent() {                                              # VALUE -> claude|codex
  local a; a="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$a" in
    claude|codex) printf '%s\n' "$a" ;;
    *) herd_die "invalid agent '$1' (claude or codex)" ;;
  esac
}

herd_ledger_agent() { jq -r '.agent // "claude"' "$1"; }            # FILE

herd_use_agent() {                                                   # AGENT
  local a; a="$(herd_validate_agent "$1")" || exit 1
  HERD_AGENT="$a"; export HERD_AGENT
}

# Sets HERD_FLAGS=(...): the flags every session of this agent gets.
herd_session_flags() {                                               # MODEL
  case "$HERD_AGENT" in
    claude) HERD_FLAGS=(--model "$1" --permission-mode bypassPermissions) ;;
    codex)
      HERD_FLAGS=()
      [ -n "$1" ] && HERD_FLAGS+=(-m "$1")                           # [verify] against a real codex binary
      HERD_FLAGS+=(--dangerously-bypass-approvals-and-sandbox) ;;    # [verify] against a real codex binary
  esac
}

# Extends HERD_FLAGS with extra denied tool patterns. Codex has no such flag: a no-op.
herd_flags_add_deny() {                                              # PATTERN...
  case "$HERD_AGENT" in
    claude) HERD_FLAGS+=("$@") ;;
    codex) : ;;
  esac
}

# Sets HERD_RESUME=(...): the arguments that resume session SID; callers place them first after `--`.
herd_resume_args() {                                                 # SID
  case "$HERD_AGENT" in
    claude) HERD_RESUME=(--resume "$1") ;;
    codex) HERD_RESUME=(resume "$1") ;;                              # [verify] against a real codex binary
  esac
}

# Sets HERD_APPEND=(...): append a file to the system prompt. Codex has none.
herd_append_args() {                                                 # FILE
  case "$HERD_AGENT" in
    claude) HERD_APPEND=(--append-system-prompt-file "$1") ;;
    codex) HERD_APPEND=() ;;
  esac
}

# Sets HERD_REMOTE=(...): remote control under SLUG. Codex has none.
herd_remote_args() {                                                 # SLUG
  case "$HERD_AGENT" in
    claude) HERD_REMOTE=(--remote-control "$1") ;;
    codex) HERD_REMOTE=() ;;
  esac
}

# Whether the model sentinel gate applies (a claude session echoes its model name).
herd_model_gate_enabled() {
  case "$HERD_AGENT" in
    claude) return 0 ;;
    codex) return 1 ;;
  esac
}

herd_model_label() { if [ -n "$1" ]; then printf '%s\n' "$1"; else printf 'codex default\n'; fi; }   # MODEL

# How a plan worker executes its plan, after the two superpowers execution skills:
#   linear   — superpowers:executing-plans: the worker implements every task itself, inline.
#   subagent — superpowers:subagent-driven-development: the worker is a controller that
#              dispatches a fresh subagent per task and reviews each one.
# A launch flag picks one; it is pinned in the ledger like the models. Each mode's rules are
# one file, templates/execution-<mode>.tmpl.md — a new mode is that file plus a case below.
HERD_DEFAULT_EXECUTION=linear

# The canonical mode a flag value names. Strict for the same reason as herd_validate_model:
# the result selects a template file and is rendered into every brief.
herd_execution_mode() {                                              # VALUE -> linear|subagent
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
    linear|native) echo linear ;;
    subagent|sub-agent) echo subagent ;;
    *) herd_die "invalid execution mode '$1' (linear or subagent)" ;;
  esac
}

# The mode a run is pinned to. A ledger written before the flag existed has no .execution;
# that run was launched under the only behavior there was, linear.
herd_ledger_execution() {                                            # FILE -> linear|subagent
  jq -r --arg d "$HERD_DEFAULT_EXECUTION" '.execution // $d' "$1"
}

# The rules a plan worker follows under MODE, rendered. One text, used twice: as a section of
# the plan brief, and appended to the worker's system prompt so it survives /compact.
herd_execution_rules() {                                             # MODE WORKTREE BRANCH -> text
  "$HERD_SCRIPTS_DIR/render.sh" "$HERD_TEMPLATES_DIR/execution-$1.tmpl.md" WORKTREE="$2" BRANCH="$3"
}

# Slug from a plan path: drop the YYYY-MM-DD- prefix and any -phase-N… suffix,
# lowercase, squash everything else to '-', keep 20 chars.
herd_slug_from_plan() {
  local base
  base="$(basename "$1" .md)"
  base="$(printf '%s' "$base" | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//; s/-phase-[0-9]+.*$//')"
  base="$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g; s/^-+//; s/-+$//')"
  base="$(printf '%s' "${base:0:20}" | sed -E 's/-+$//')"
  herd_validate_slug "$base"
  printf '%s\n' "$base"
}

# "# Title — Implementation Plan" -> "Title"
herd_plan_title() {
  sed -n '1{s/^# *//; s/ *— *Implementation Plan *$//; s/ *- *Implementation Plan *$//; p;}' "$1"
}

# ---- ledger (run.json) ---------------------------------------------------------
herd_ledger_get() { jq -r "$2" "$1"; }                               # FILE JQ_PATH
herd_ledger_set() {                                                  # FILE JQ_PATH JSON_VALUE (atomic)
  local file="$1" path="$2" value="$3" tmp
  tmp="$(mktemp "${file}.XXXXXX")"
  # never mv a partial/empty tmp over the ledger: a failed jq must leave run.json intact
  # and report failure (errexit is off inside a function called in a `||` list, e.g. stage.sh start_worker)
  if jq --argjson v "$value" --arg now "$(herd_now)" "${path} = \$v | .updated_at = \$now" "$file" > "$tmp"; then
    mv "$tmp" "$file"
  else
    rm -f "$tmp"; herd_log "ledger write failed: $path"; return 1
  fi
}
herd_ledger_set_str() { herd_ledger_set "$1" "$2" "$(jq -Rn --arg s "$3" '$s')"; }   # FILE JQ_PATH STRING

# ---- repo profile (.claude/herd.config.json) -----------------------------------
# Every field is optional. An absent file means engine defaults and sequential behavior.
# An unknown `version` is a loud failure: silently defaulting would run a repo under a
# contract it did not agree to.
HERD_CONFIG_VERSION=1

herd_config_file() {                                                 # ROOT -> path or ""
  local f="$1/.claude/herd.config.json"
  [ -f "$f" ] && printf '%s\n' "$f"
  return 0
}
herd_config_check() {                                                # ROOT -> 0 ok, dies otherwise
  local f; f="$(herd_config_file "$1")"
  [ -n "$f" ] || return 0
  jq -e . "$f" >/dev/null 2>&1 || herd_die "herd.config.json is not valid JSON: $f"
  local v; v="$(jq -r '.version // empty' "$f")"
  [ -n "$v" ] || herd_die "herd.config.json has no version: $f"
  [ "$v" = "$HERD_CONFIG_VERSION" ] \
    || herd_die "herd.config.json version $v is not supported (this engine reads version $HERD_CONFIG_VERSION): $f"
}
herd_config_get() {                                                  # ROOT JQ_PATH DEFAULT
  local f; f="$(herd_config_file "$1")"
  if [ -z "$f" ]; then printf '%s\n' "$3"; return 0; fi
  local v; v="$(jq -r "$2 // empty" "$f" 2>/dev/null)"
  printf '%s\n' "${v:-$3}"
}
herd_config_array() {                                                # ROOT JQ_PATH -> one per line
  local f; f="$(herd_config_file "$1")"
  [ -n "$f" ] || return 0
  jq -r "($2 // []) | .[]" "$f" 2>/dev/null || true
}

# The prep script a run must use: the repo's prepScript when configured, else the engine
# default. A configured path is resolved against the repo root and must exist — a missing
# prep script is a launch-time failure, not a twenty-minute-later one.
herd_prep_script() { herd_config_path "$1" prepScript "$HERD_SCRIPTS_DIR/prep-default.sh"; }   # ROOT -> absolute path

# A file path from the repo profile: KEY's value resolved against ROOT (it must exist), else DEFAULT.
herd_config_path() {                                                 # ROOT KEY DEFAULT -> absolute path
  local root="$1" key="$2" rel; rel="$(herd_config_get "$root" ".$key" "")"
  if [ -z "$rel" ]; then printf '%s\n' "$3"; return 0; fi
  case "$rel" in /*) : ;; *) rel="$root/$rel" ;; esac
  [ -f "$rel" ] || herd_die "$key not found: $rel"
  printf '%s\n' "$rel"
}

# ---- herdr ---------------------------------------------------------------------
herd_json_field() { printf '%s' "$1" | jq -r "$2 // empty"; }         # JSON JQ_PATH -> value or ""
herd_server_running() { "$HERDR_BIN" workspace list >/dev/null 2>&1; }
herd_agent_live() {                                                  # NAME -> exit 0 if a live agent has that name
  "$HERDR_BIN" agent list 2>/dev/null | jq -e --arg n "$1" '.result.agents[] | select(.name == $n)' >/dev/null 2>&1
}
herd_agent_session_id() {                                            # NAME -> claude session id or "" (polls 15 s)
  local i v
  for i in $(seq 1 15); do
    v="$("$HERDR_BIN" agent get "$1" 2>/dev/null | jq -r '.result.agent.agent_session.value // empty')"
    if [ -n "$v" ]; then printf '%s\n' "$v"; return 0; fi
    sleep 1
  done
  printf '\n'
}
# The pane's interactive shell prompt. `herdr agent start` TYPES its command into the pane and
# documents that the pane must already be at that prompt. Override if the prompt is not zsh's `❯`.
HERD_SHELL_PROMPT="${HERD_SHELL_PROMPT:-❯}"
HERD_CODEX_WAIT_MS=300000

# Block until PANE is at an interactive shell prompt, ready to be typed into. Two signals, because
# neither alone is sufficient:
#   - no foreground process besides the shell — catches a pane being reused by `stage.sh restart`,
#     whose previous agent is still exiting (its prompt glyph is already in the scrollback there, so
#     wait-output alone would match the stale one and return immediately);
#   - the prompt glyph on screen — catches a fresh pane still sourcing .zshrc, where the shell IS
#     the foreground process but has not armed ZLE yet.
# Typing before this point silently loses input: until zsh puts the tty in raw mode the line stays
# canonical, and macOS discards everything past MAX_CANON. Measured 2026-09-09 on Darwin 25.5: a
# 1000-byte pre-shell write arrives whole, an 1100-byte one arrives as exactly 1024. A worker
# command cut at 1024 ends mid-quote, leaving zsh in a `quote>` continuation where every retry
# types into the open quote instead of running anything.
herd_pane_wait_prompt() {                                            # PANE [TIMEOUT_MS] -> 0 when ready
  local pane="$1" timeout="${2:-30000}" deadline info busy
  deadline=$(( $(date +%s) + timeout / 1000 ))
  while :; do
    info="$("$HERDR_BIN" pane process-info --pane "$pane" 2>/dev/null || true)"
    busy=1
    if [ -n "$info" ]; then
      busy="$(printf '%s' "$info" | jq '[.result.process_info.foreground_processes[]?
        | select(.name | test("^-?(zsh|bash|sh|fish)$") | not)] | length' 2>/dev/null || echo 1)"
    fi
    [ "$busy" = 0 ] && break
    [ "$(date +%s)" -lt "$deadline" ] \
      || { herd_log "pane $pane still had a foreground process after ${timeout}ms"; return 1; }
    sleep 1
  done
  "$HERDR_BIN" pane wait-output "$pane" --match "$HERD_SHELL_PROMPT" --source visible \
    --timeout "$timeout" >/dev/null 2>&1 \
    || { herd_log "pane $pane never showed the prompt ('$HERD_SHELL_PROMPT') within ${timeout}ms"; return 1; }
}

# Start an agent session in PANE. Waits for the shell prompt first (herd_pane_wait_prompt) and
# retries, because a fresh pane's shell needs a moment.
# herd_agent_start NAME PANE -- <agent args...>
herd_agent_start() {
  local name="$1" pane="$2"; shift 2
  [ "${1:-}" = "--" ] && shift
  local attempt out
  for attempt in 1 2 3 4 5; do
    if [ "$attempt" -gt 1 ]; then
      # A previous attempt can leave zsh mid-command (an unterminated quote from a truncated line).
      # Clear the line buffer, or every later attempt just types into that open quote and times out.
      "$HERDR_BIN" pane send-keys "$pane" ctrl+c >/dev/null 2>&1 || true
    fi
    if ! herd_pane_wait_prompt "$pane"; then
      herd_log "agent start $name attempt $attempt: pane $pane was not at a shell prompt"
      sleep "${HERD_START_RETRY_SECONDS:-3}"
      continue
    fi
    if out="$("$HERDR_BIN" agent start "$name" --kind "$HERD_AGENT" --pane "$pane" --timeout 120000 -- "$@" 2>&1)"; then
      printf '%s\n' "$out"; return 0
    fi
    herd_log "agent start $name attempt $attempt failed: $out"
    sleep "${HERD_START_RETRY_SECONDS:-3}"
  done
  return 1
}
# Sets HERD_FLAGS=(...): the flags every worker session gets. The engine's own minimum
# is git-write denial — everything else is repo policy, because the engine does not know what
# a repository's destructive commands are called.
herd_worker_flags() {                                                # MODEL ROOT
  local model="$1" root="${2:-}"
  case "$HERD_AGENT" in
    claude)
      HERD_FLAGS=(--model "$model" --permission-mode bypassPermissions
        --disallowedTools "Bash(git push)" "Bash(git push:*)")
      if [ -n "$root" ]; then
        local t
        while IFS= read -r t; do [ -n "$t" ] && HERD_FLAGS+=("$t"); done < <(herd_config_array "$root" .disallowedTools)
      fi ;;
    codex) herd_session_flags "$model" ;;
  esac
}

# ---- codex guardrails ----------------------------------------------------------
# Codex has no per-command deny list on its command line, so a codex run gets a git-level
# push block and a launch refusal in place of the Claude flags.

# Point every remote's push URL at a dead scheme, in this worktree's own config only.
# Known limit: `git push <explicit-url>` bypasses it.
herd_push_block() {                                                  # WORKTREE SLUG
  local wt="$1" slug="$2" name
  git -C "$wt" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || { herd_log "push block: not a git worktree: $wt"; return 1; }
  git -C "$wt" config extensions.worktreeConfig true \
    || { herd_log "push block: cannot enable worktree config in $wt"; return 1; }
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    git -C "$wt" config --worktree --replace-all "remote.$name.pushurl" "herd-push-blocked://run-$slug" \
      || { herd_log "push block: cannot block remote $name in $wt"; return 1; }
    # Fail closed: a pushurl already in the shared config would be pushed to as well, so the
    # worktree value must be the only one git sees.
    [ "$(git -C "$wt" config --get-all "remote.$name.pushurl")" = "herd-push-blocked://run-$slug" ] \
      || { herd_log "push block: remote $name has another pushurl in the shared config; cannot block it"; return 1; }
  done < <(git -C "$wt" remote)
  return 0
}

herd_codex_deny_list() { herd_config_array "$1" .disallowedTools; }  # ROOT -> one entry per line

# The repo's forbidden commands as the Codex plan brief lists them (a Codex session has no tool
# policy of its own); empty for claude, whose session enforces them.
herd_brief_deny_text() {                                             # ROOT -> lines or ""
  [ "$HERD_AGENT" = codex ] || return 0
  local entries e; entries="$(herd_codex_deny_list "$1")"
  if [ -z "$entries" ]; then printf '   - none configured for this repo\n'; return 0; fi
  while IFS= read -r e; do printf '   - `%s`\n' "$e"; done <<<"$entries"
}

# Refuse to launch codex when the repo denies tools and the *.rules files committed on REF do
# not cover them. Each entry that can be turned into a command prefix (Bash(words) or
# Bash(words:*)) needs a forbidden prefix_rule for those words, or for a shorter prefix of them.
# The rules are read from REF with git show, never from the working tree. Entries that cannot
# be turned into a prefix (other tools, globs) are not required, and are named with herd_log
# whether or not the launch passes; when none can be, any committed *.rules file passes, as before.
# [verify] Codex's rules syntax is not verified here. The match is a text check on the words
# inside a prefix_rule(...) pattern=[...] list, tolerant of quotes, spacing, line breaks and
# comments. It does not parse the language and does not know whether Codex enforces the rule.
herd_codex_rules_files() {                                           # ROOT REF -> *.rules blobs directly in .codex/rules/
  git -C "$1" ls-tree "$2" -- .codex/rules/ 2>/dev/null \
    | awk -F'\t' '$1 ~ / blob / && $2 ~ /\.rules$/ { print $2 }' || true
}

herd_codex_rules_text() {                                            # ROOT REF -> rules files' text, comments removed
  local root="$1" ref="$2" f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    # drop a # comment that is outside quotes, whole-line or trailing
    git -C "$root" show "$ref:$f" 2>/dev/null | awk '{
      q = ""; out = ""
      for (i = 1; i <= length($0); i++) {
        c = substr($0, i, 1)
        if (q == "" && c == "#") break
        if (q == "" && (c == "\"" || c == "\047")) q = c
        else if (q != "" && c == q) q = ""
        out = out c
      }
      print out
    }' || true
  done < <(herd_codex_rules_files "$root" "$ref")
}

# 0 when the rules text has a forbidden prefix_rule whose pattern is WORDS or a prefix of it.
herd_codex_rule_covers() {                                           # TEXT COMMA_WORDS
  local text="$1" want="$2" blk pat inner
  text="$(printf '%s' "$text" | tr '\n' ' ')"
  local q1='"[^"[:space:],]+"' q2="'[^'[:space:],]+'" el
  el="($q1|$q2)"
  local re_rule='(^|[^A-Za-z0-9_])prefix_rule\(([^)]*)\)'
  local re_dec='(^|,)[[:space:]]*decision[[:space:]]*=[[:space:]]*("forbidden"|'"'forbidden'"')[[:space:]]*(,|$)'
  local re_pat='(^|,)[[:space:]]*pattern[[:space:]]*=[[:space:]]*\[([^]]*)\]'
  local re_list="^[[:space:]]*$el([[:space:]]*,[[:space:]]*$el)*[[:space:]]*,?[[:space:]]*\$"
  while [[ "$text" =~ $re_rule ]]; do
    blk="${BASH_REMATCH[2]}"
    text="${text#*"${BASH_REMATCH[0]}"}"
    [[ "$blk" =~ $re_dec ]] || continue
    [[ "$blk" =~ $re_pat ]] || continue
    inner="${BASH_REMATCH[2]}"
    [[ "$inner" =~ $re_list ]] || continue           # an element with a comma or space inside is not a word
    pat="$(printf '%s' "$inner" | tr -d "\"' \t")"
    pat="${pat%,}"
    [ -n "$pat" ] || continue
    case "$want," in "$pat",*) return 0 ;; esac
  done
  return 1
}

herd_codex_deny_check() {                                            # ROOT [REF]
  local root="$1" ref="${2:-HEAD}" entries e inner
  entries="$(herd_codex_deny_list "$root")"
  [ -n "$entries" ] || return 0
  local re='^Bash\(([A-Za-z0-9_./:@=+-]+( [A-Za-z0-9_./:@=+-]+)*)\)$'
  local rules=() skipped=() uncovered=() w words probe pat text; text="$(herd_codex_rules_text "$root" "$ref")"
  local translatable=0
  while IFS= read -r e; do
    probe="$e"
    case "$probe" in 'Bash('*':*)') probe="${probe%:\*)})" ;; esac   # drop a trailing :* first
    if [[ "$probe" =~ $re ]]; then
      inner="${BASH_REMATCH[1]}"
      read -ra words <<<"$inner"
      pat=""; local want=""
      for w in "${words[@]}"; do pat+="${pat:+,}\"$w\""; want+="${want:+,}$w"; done
      translatable=$((translatable + 1))
      if ! herd_codex_rule_covers "$text" "$want"; then
        uncovered+=("$e"); rules+=("prefix_rule(pattern=[$pat], decision=\"forbidden\")")
      fi
    else
      skipped+=("$e")
    fi
  done <<<"$entries"
  local ok=1
  if [ "$translatable" -eq 0 ]; then
    if [ -n "$text" ] || [ -n "$(herd_codex_rules_files "$root" "$ref")" ]; then ok=0; fi
  elif [ "${#uncovered[@]}" -eq 0 ]; then
    ok=0
  fi
  if [ "$ok" -eq 0 ]; then
    for e in ${skipped[@]+"${skipped[@]}"}; do herd_log "codex: not checked against the committed rules (cannot be turned into a command prefix): $e"; done
    return 0
  fi
  herd_log "codex: this repo's disallowedTools cannot be passed to Codex on the command line, and the .codex/rules/*.rules files committed on $ref do not cover:"
  for e in ${uncovered[@]+"${uncovered[@]}"}; do herd_log "  $e"; done
  if [ "${#rules[@]}" -gt 0 ]; then
    herd_log "add to .codex/rules/herd.rules and commit on $ref:"
    for e in "${rules[@]}"; do herd_log "  $e"; done
  fi
  for e in ${skipped[@]+"${skipped[@]}"}; do herd_log "no rule suggested for: $e"; done
  herd_die "codex: commit .codex/rules/*.rules covering the entries above before launching with --agent codex"
}

# The output style appended to PLAN workers' system prompt, from the repo profile. Empty when
# the repo configures none — style is an operator preference, not an engine property. (How the
# plan is executed is the engine's: see herd_execution_rules.)
herd_plan_style() {                                                  # ROOT -> text or ""
  local root="$1" name; name="$(herd_config_get "$root" .planStyle "")"
  [ -n "$name" ] || return 0
  printf '%s\n' "$name"
}

# The review bar a review stage is held to: the repo's when configured, else the engine default.
herd_review_standards() { herd_config_path "$1" reviewStandards "$HERD_DIR/review-standards.default.md"; }   # ROOT -> absolute path

# The security bar an audit stage is held to: the repo's when configured, else the engine default.
herd_security_standards() { herd_config_path "$1" securityStandards "$HERD_DIR/security-standards.default.md"; }   # ROOT -> absolute path

# How many slice subagents one audit may dispatch to read files whole (8 files per slice).
# Past it the lowest-risk files are judged from their diff. A repo raises it for sensitive
# code or lowers it to spend less; a value that is not a positive integer is the default.
HERD_DEFAULT_AUDIT_MAX_SLICES=5
herd_audit_max_slices() {                                            # ROOT -> integer
  local n; n="$(herd_config_get "$1" .auditMaxSlices "$HERD_DEFAULT_AUDIT_MAX_SLICES")"
  [[ "$n" =~ ^[1-9][0-9]*$ ]] || n="$HERD_DEFAULT_AUDIT_MAX_SLICES"
  printf '%s\n' "$n"
}

# How an audit or review stage verifies its own fixes: the repo's testCommand when configured
# (a literal {{BASE}} in it becomes the run's base branch), else the repo's documented checks.
# A repo with no checks at all must not fail every stage, so the fallback says "none
# configured" is a valid verification result.
herd_verify_text() {                                                 # ROOT BASE -> one paragraph
  local cmd; cmd="$(herd_config_get "$1" .testCommand "")"; cmd="${cmd//"{{BASE}}"/"${2:-}"}"
  if [ -n "$cmd" ]; then
    printf 'Run `%s` in the worktree and make it green; it is the repo'"'"'s configured verification command. Also run any narrower checks the repo'"'"'s own docs (`CLAUDE.md`, `AGENTS.md`, README) require for the files you touched.\n' "$cmd"
  else
    printf 'This repo configures no verification command (`testCommand` in `.claude/herd.config.json`). Use the typecheck, lint and test commands the repo'"'"'s own docs (`CLAUDE.md`, `AGENTS.md`, README) or package manifest define, scoped to the files you touched. If the repo defines none, record `- none configured -> n/a` under `verification:`; that is not a failure.\n'
  fi
}

# The model a stage runs on. The security audit has no model of its own: it runs on the code
# reviewer's, so `--review-model` sets both and a ledger from before the audit stage still works.
herd_stage_model() {                                                 # RUN_JSON KIND -> model
  case "$2" in
    plan) herd_ledger_get "$1" .models.plan ;;
    audit|review) herd_ledger_get "$1" .models.review ;;
    *) herd_die "no model for stage kind: $2" ;;
  esac
}

# The ledger record of one stage, fresh. jq definition shared by launch and the resume backfill.
HERD_JQ_STAGE='def stage($slug; $index; kind): {status:"pending", agent:($slug + "-" + kind + "-" + ($index|tostring)),
  pane:null, tab:null, session_id:null, head_before:null, head_after:null, attempts:0, restarts:0, recovery:{},
  started_at:null, finished_at:null};'

# Give every plan of a ledger written before the audit stage existed an `.audit` record. Its
# status is `pending` only while the plan's review has not started: an audit must never run
# after (or alongside) a review of the same plan, so a later one is recorded as `skipped`.
herd_ledger_backfill_audit() {                                       # FILE
  local file="$1" plans
  [ "$(jq 'all(.plans[]; has("audit"))' "$file")" = false ] || return 0
  plans="$(jq "$HERD_JQ_STAGE"'
      .slug as $slug | .plans | map(if has("audit") then . else
        .audit = (stage($slug; .index; "audit")
          + {status: (if .review.status == "pending" then "pending" else "skipped" end)})
      end)' "$file")" || { herd_log "ledger audit backfill failed: $file"; return 1; }
  herd_ledger_set "$file" .plans "$plans"
}

# Write a plan worker's system-prompt append TEXT (execution rules, then the repo's style) to
# FILE so it can be passed as --append-system-prompt-file. Inline, a ~620-byte style pushed a
# plan worker's command line to 1229 bytes — past the canonical-mode limit
# herd_pane_wait_prompt describes. The file keeps the typed command short, so losing the
# prompt race stays harmless instead of corrupting the line.
# Returns non-zero rather than dying: the caller (stage.sh start_worker) is inside spawn's
# `if ! start_worker`, whose failure branch closes the tab it just created. An exit here would
# strand that tab.
herd_write_plan_append() {                                           # FILE TEXT -> prints FILE
  printf '%s\n' "$2" > "$1" \
    || { herd_log "could not write the plan worker's system-prompt append to $1"; return 1; }
  printf '%s\n' "$1"
}
herd_notify() {                                                      # TITLE [BODY] [SOUND]
  if [ -n "${2:-}" ]; then "$HERDR_BIN" notification show "$1" --body "$2" --sound "${3:-done}" >/dev/null 2>&1 || true
  else "$HERDR_BIN" notification show "$1" --sound "${3:-done}" >/dev/null 2>&1 || true; fi
}

# ---- talking to an agent -------------------------------------------------------
# Shared by stage.sh and linear-loop. Poll interval: HERD_POLL_SECONDS (default 2), read per call.
herd_agent_exit() {                                                  # NAME -> 0 once no live agent has the name
  "$HERDR_BIN" agent send-keys "$1" esc >/dev/null 2>&1 || true     # close any open dialog first (probe 2026-09-05: a dialog swallows /exit)
  "$HERDR_BIN" agent prompt "$1" "/exit" >/dev/null 2>&1 || true
  local i
  for i in $(seq 1 30); do herd_agent_live "$1" || return 0; sleep "${HERD_POLL_SECONDS:-2}"; done
  "$HERDR_BIN" agent send-keys "$1" ctrl+c ctrl+c >/dev/null 2>&1 || true
  for i in $(seq 1 10); do herd_agent_live "$1" || return 0; sleep "${HERD_POLL_SECONDS:-2}"; done
  return 1
}

# True when the captured herdr stderr FILE is a wait timeout on a codex run.
# [verify] agent prompt --wait is assumed to report the same "code":"timeout"; agent wait was observed
herd_wait_timed_out() {                                              # ERRFILE
  [ "$HERD_AGENT" = codex ] && grep -q '"code":"timeout"' "$1"
}

# -> SETTLED <status> (0) | GONE (4) | STALLED (7) | WAIT-ERROR (5) | TIMEOUT (8, codex runs only)
herd_agent_prompt_wait() {                                           # NAME TEXT [TIMEOUT_MS]
  local name text timeout err out
  name="${1:?NAME}"; text="${2:?TEXT}"; timeout="${3:-14400000}"
  herd_agent_live "$name" || { echo "GONE"; return 4; }
  err="$(mktemp)"
  if out="$("$HERDR_BIN" agent prompt "$name" "$text" --wait --until idle --until done --until blocked --timeout "$timeout" 2>"$err")"; then
    rm -f "$err"; echo "SETTLED $(herd_json_field "$out" '.result.agent.agent_status')"
  elif grep -q agent_prompt_stalled "$err"; then
    rm -f "$err"; echo "STALLED"; return 7        # text was typed, but no lifecycle change in 5 s (local slash command, dialog, or nothing happened)
  elif herd_wait_timed_out "$err"; then
    rm -f "$err"; echo "TIMEOUT"; return 8
  else
    cat "$err" >&2; rm -f "$err"; echo "WAIT-ERROR"; return 5
  fi
}

# -> SETTLED <status> (0) | GONE (4) | WAIT-ERROR (5) | TIMEOUT (8, codex runs only)
herd_agent_wait() {                                                  # NAME [TIMEOUT_MS]
  local name timeout err out
  name="${1:?NAME}"; timeout="${2:-14400000}"
  herd_agent_live "$name" || { echo "GONE"; return 4; }
  err="$(mktemp)"
  if out="$("$HERDR_BIN" agent wait "$name" --until idle --until done --until blocked --timeout "$timeout" 2>"$err")"; then
    rm -f "$err"; echo "SETTLED $(herd_json_field "$out" '.result.agent.agent_status')"
  elif herd_wait_timed_out "$err"; then
    rm -f "$err"; echo "TIMEOUT"; return 8
  else
    cat "$err" >&2; rm -f "$err"; echo "WAIT-ERROR"; return 5
  fi
}

herd_agent_screen() {                                                # NAME [LINES] -> screen text
  local name="${1:?NAME}"
  if [ -n "${2:-}" ]; then "$HERDR_BIN" agent read "$name" --source recent-unwrapped --lines "$2"
  else "$HERDR_BIN" agent read "$name" --source visible; fi
}

herd_agent_keys() {                                                  # NAME KEY...
  local name="${1:?NAME}"; shift
  "$HERDR_BIN" agent send-keys "$name" "$@" >/dev/null
}
