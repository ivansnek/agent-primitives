source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
export HERD_START_RETRY_SECONDS=0 HERD_POLL_SECONDS=0
G="$LOOP/tests/golden"
norm() {   # FILE ROOT -> text with every machine path replaced
  local phys; phys="$(cd "$2" && pwd -P)"
  sed -e "s|$phys|<ROOT>|g" -e "s|$2|<ROOT>|g" -e "s|$LOOP|<LOOP>|g" -e "s|$HERD_ENGINE_DIR|<HERD>|g" "$1"
}
check() {  # NAME FILE ROOT
  if [ "${GOLDEN_UPDATE:-0}" = 1 ]; then mkdir -p "$G"; norm "$2" "$3" > "$G/$1"; pass
  else assert_eq "$(norm "$2" "$3")" "$(cat "$G/$1")" "golden $1"; fi
}
# orchestrator.md through the real launcher
use_fake_herdr; r="$(make_repo)"; cd "$r"
"$LOOP/scripts/launch.sh" --map-only ENG-1 ENG-7 >/dev/null
check orchestrator.md "$r/.claude/loop-runs/eng-1-loop/orchestrator.md" "$r"
# brief.md for both unit kinds through loop.sh unit-start
use_fake_herdr; r="$(make_repo)"; run="$(make_loop_run "$r")"
for id in ENG-10 ENG-12; do
  mkdir -p "$run/units/$(printf %s "$id" | tr '[:upper:]' '[:lower:]')"
  printf '# t\n' > "$run/units/$(printf %s "$id" | tr '[:upper:]' '[:lower:]')/issue.md"
done
check brief-epic-design.md "$("$LOOP/scripts/loop.sh" "$run" unit-start ENG-10)" "$r"
check brief-issue.md "$("$LOOP/scripts/loop.sh" "$run" unit-start ENG-12)" "$r"
finish
