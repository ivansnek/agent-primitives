#!/usr/bin/env bash
# usage: scripts/wait-run.sh HERD_RUN_JSON ORCH_NAME [STRETCH_SECONDS STATE_FILE]
# Watches one herd run until it needs the loop orchestrator. Meant to run in the background.
#   DONE (0) | FAILED <failed stage> (2) | ORCH-GONE (4): not finished and its orchestrator
#   absent on two polls in a row | STUCK created (7) | STUCK stale (7): updated_at not moving.
#   With STRETCH_SECONDS and STATE_FILE: after STRETCH_SECONDS without a result, TIMEOUT (8). The
#   STUCK clocks then live in STATE_FILE (wall-clock seconds), so the next call carries on from
#   them; state written for another ledger is ignored. Every other exit removes STATE_FILE.
# A missing or unreadable ledger counts as status "created". Both STUCK limits are measured from
# what this process has seen.
#   LOOP_POLL_SECONDS (30), LOOP_CREATED_LIMIT_SECONDS (600), LOOP_STALE_LIMIT_SECONDS (21600)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[ $# -eq 2 ] || [ $# -eq 4 ] || herd_die "loop: usage: wait-run.sh HERD_RUN_JSON ORCH_NAME [STRETCH_SECONDS STATE_FILE]"
RUN_JSON="$1"; ORCH="$2"; STRETCH=""; STATE=""
if [ $# -eq 4 ]; then
  STRETCH="$3"; STATE="$4"
  [[ "$STRETCH" =~ ^[0-9]+$ ]] || herd_die "loop: STRETCH_SECONDS must be a whole number: $STRETCH"
fi
POLL="${LOOP_POLL_SECONDS:-30}"
CREATED_LIMIT="${LOOP_CREATED_LIMIT_SECONDS:-600}"
STALE_LIMIT="${LOOP_STALE_LIMIT_SECONDS:-21600}"
herd_require jq

created_since=""; updated=""; updated_since=""; gone=0
if [ -n "$STATE" ]; then
  LEDGER="$(cd "$(dirname "$RUN_JSON")" 2>/dev/null && pwd)/$(basename "$RUN_JSON")" || LEDGER="$RUN_JSON"
  keep_state=0
  trap '[ "$keep_state" = 1 ] || rm -f "$STATE"' EXIT
  now() { date +%s; }
  if saved="$(jq -er --arg l "$LEDGER" 'select(type == "object" and .ledger == $l)
        | [(.created_since // "" | tostring), (.updated // ""), (.updated_since // "" | tostring)] | .[]' \
        "$STATE" 2>/dev/null)"; then
    { IFS= read -r created_since; IFS= read -r updated; IFS= read -r updated_since; } <<<"$saved" || true
    # the values reach bash arithmetic: anything but digits means the file is not ours, so start fresh
    if ! [[ "$created_since" =~ ^[0-9]*$ && "$updated_since" =~ ^[0-9]*$ ]]; then
      created_since=""; updated=""; updated_since=""
    fi
  fi
else
  now() { echo "$SECONDS"; }
fi
start=$SECONDS
while :; do
  # one read per poll, so the three values belong to the same version of the file
  if snap="$(jq -ers 'if length == 1 and (.[0] | type) == "object" then .[0] else empty end
        | [.status // "created", .failed_stage // "unknown", .updated_at // "-"] | map(tostring) | .[]' \
        "$RUN_JSON" 2>/dev/null)"; then
    { IFS= read -r status; IFS= read -r stage; IFS= read -r seen; } <<<"$snap"
  else
    status=created; seen=""
  fi
  case "$status" in
    done) echo "DONE"; exit 0 ;;
    failed) echo "FAILED $stage"; exit 2 ;;
  esac

  case "$status" in
    created|running) if herd_agent_live "$ORCH"; then gone=0; else gone=$((gone + 1)); fi ;;
    *) gone=0 ;;
  esac
  [ "$gone" -lt 2 ] || { echo "ORCH-GONE"; exit 4; }

  if [ "$status" = created ]; then
    created_since="${created_since:-$(now)}"
    [ $(($(now) - created_since)) -lt "$CREATED_LIMIT" ] || { echo "STUCK created"; exit 7; }
  else
    created_since=""
  fi
  if [ -n "$seen" ]; then                      # an unreadable poll says nothing about movement
    [ "$seen" = "$updated" ] || { updated="$seen"; updated_since="$(now)"; }
    [ $(($(now) - updated_since)) -lt "$STALE_LIMIT" ] || { echo "STUCK stale"; exit 7; }
  fi
  if [ -n "$STATE" ] && [ $((SECONDS - start)) -ge "$STRETCH" ]; then
    jq -nc --arg l "$LEDGER" --arg c "$created_since" --arg u "$updated" --arg s "$updated_since" \
      '{ledger: $l, created_since: (if $c == "" then null else ($c | tonumber) end), updated: $u,
        updated_since: (if $s == "" then null else ($s | tonumber) end)}' > "$STATE"
    keep_state=1; echo "TIMEOUT"; exit 8
  fi
  sleep "$POLL"
done
