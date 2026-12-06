#!/usr/bin/env bash
# usage: render.sh TEMPLATE KEY=VALUE [KEY=VALUE ...]  > output
# Replaces every {{KEY}} in TEMPLATE.
# Exit codes: 0 rendered; 2 bad template, key, or agent block; 3 a {{PLACEHOLDER}} is left.
# Agent blocks (resolved first, with agent = ${HERD_AGENT:-claude}): lines `<!-- agent:NAME -->` ... `<!-- /agent:NAME -->`,
# each marker alone on its line at column 0, no nesting; a line that looks like a marker but is not exact exits 2. Claude: marker lines are dropped, the body stays.
# Any other agent: the block is replaced by the lines of <dir of TEMPLATE>/agents/<agent>/NAME.md (missing file: exit 2).
set -euo pipefail
shopt -u patsub_replacement 2>/dev/null || true   # keep '&' literal in values (bash >= 5.2)
tpl="${1:?usage: render.sh TEMPLATE KEY=VALUE...}"; shift
[ -f "$tpl" ] || { printf 'render: no template %s\n' "$tpl" >&2; exit 2; }
content="$(cat "$tpl"; printf x)"; content="${content%x}"   # preserve trailing newlines
agent="${HERD_AGENT:-claude}"
[[ $agent =~ ^[a-z][a-z0-9-]*$ ]] || { printf 'render: bad agent name %s\n' "$agent" >&2; exit 2; }
tdir="$(dirname "$tpl")"
out=""; open=""; skipping=0; n=0
nl=$'\n'; last=""
while true; do
  if IFS= read -r line; then last=""; else [ -n "$line" ] || break; last="$line"; fi
  n=$((n+1))
  if [[ "$line" =~ ^\<!--\ (/?)agent:([a-z][a-z0-9-]*)\ --\>$ ]]; then
    close="${BASH_REMATCH[1]}"; name="${BASH_REMATCH[2]}"
    if [ -z "$close" ]; then
      [ -z "$open" ] || { printf 'render: %s: block %s opened inside block %s (line %d)\n' "$tpl" "$name" "$open" "$n" >&2; exit 2; }
      open="$name"
      if [ "$agent" != claude ]; then
        ff="$tdir/agents/$agent/$name.md"
        [ -f "$ff" ] || { printf 'render: %s: block %s has no fragment %s\n' "$tpl" "$name" "$ff" >&2; exit 2; }
        frag="$(cat "$ff"; printf x)"; frag="${frag%x}"
        while [[ "$frag" == *$'\n' ]]; do frag="${frag%$'\n'}"; done
        out+="$frag$nl"; skipping=1
      fi
    else
      [ "$open" = "$name" ] || { printf 'render: %s: closing marker for block %s does not match open block %s (line %d)\n' "$tpl" "$name" "${open:-none}" "$n" >&2; exit 2; }
      open=""; skipping=0
    fi
    last=""; continue
  fi
  if [[ "$line" == *'<!--'*'agent:'* ]]; then
    printf 'render: %s: malformed agent marker (line %d)\n' "$tpl" "$n" >&2; exit 2
  fi
  [ "$skipping" = 1 ] && { last=""; continue; }
  out+="$line$nl"
done < <(printf '%s' "$content")
# a template whose last line has no newline keeps it that way
[ -z "$last" ] || out="${out%"$nl"}"
[ -z "$open" ] || { printf 'render: %s: block %s is never closed\n' "$tpl" "$open" >&2; exit 2; }
content="$out"
for kv in "$@"; do
  key="${kv%%=*}"; val="${kv#*=}"
  [[ "$key" =~ ^[A-Z][A-Z0-9_]*$ ]] || { printf 'render: bad key %s\n' "$key" >&2; exit 2; }
  content="${content//"{{$key}}"/$val}"
done
if left="$(printf '%s' "$content" | grep -oE '\{\{[A-Z][A-Z0-9_]*\}\}' | sort -u)"; then
  printf 'render: unreplaced placeholders in %s: %s\n' "$tpl" "$(printf '%s' "$left" | tr '\n' ' ')" >&2
  exit 3
fi
printf '%s' "$content"
