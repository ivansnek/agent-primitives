source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
export HERD_START_RETRY_SECONDS=0 HERD_POLL_SECONDS=0
LA="$LOOP/scripts/launch.sh"
new() { use_fake_herdr; r="$(make_repo)"; cd "$r"; run="$r/.claude/loop-runs/eng-1-loop"; wt="$r/.claude/worktrees/eng-1-loop-design"; }

# ---- launch: flag and pin ---------------------------------------------------------
new; out="$("$LA" --dry-run --agent codex ENG-1 2>&1)"
assert_contains "$out" "DRY-RUN: agent=codex" "dry-run names a non-default agent"
assert_contains "$out" "agent start eng-1-loop-loop --kind codex --pane <root_pane> --timeout 120000 -- --dangerously-bypass-approvals-and-sandbox" "dry-run: codex orchestrator line"
assert_not_contains "$out" "--remote-control" "dry-run: no remote control on codex"
assert_not_contains "$out" "--model" "dry-run: no claude model flag"
assert_contains "$out" "models orchestrator=codex default brainstorm=codex default advisor=codex default" "dry-run: unpinned models"
out="$("$LA" --dry-run ENG-1 2>&1)"; assert_not_contains "$out" "agent=" "claude dry-run does not mention the agent"
"$LA" --agent codex --orchestrator-model gpt-6.2-sol ENG-1 >"$r/report" 2>&1
assert_eq "$(jq -r .agent "$run/run.json")" codex "agent pinned"
assert_eq "$(jq -c .models "$run/run.json")" '{"orchestrator":"gpt-6.2-sol","brainstorm":"","advisor":""}' "no fable default on codex"
start="$(grep 'agent start' "$FAKE_HERDR_LOG")"
assert_contains "$start" "--kind codex" "orchestrator is a codex session"
assert_contains "$start" "-- -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox" "pinned model passed"
assert_not_contains "$start" "--remote-control" "no remote control"
assert_contains "$(cat "$r/report")" "agent         codex" "report names the agent"
assert_not_contains "$(cat "$r/report")" "Remote Control" "report does not offer Remote Control"
assert_contains "$(cat "$r/report")" "  resume        $LOOP/scripts/launch.sh --resume eng-1-loop" "codex report gives the script form of resume"
assert_not_contains "$(cat "$r/report")" "/linear-loop --resume" "codex report has no slash command"
assert_contains "$(cat "$r/report")" "herdr agent focus eng-1-loop-loop" "report says where to answer"
# resume reads the pin
: > "$FAKE_HERDR_LOG"; "$LA" --resume eng-1-loop >/dev/null
assert_contains "$(grep 'agent start' "$FAKE_HERDR_LOG")" "--kind codex" "resume keeps the agent"
# a ledger from before the flag is a claude run
new; "$LA" ENG-1 >"$r/report" 2>&1
assert_eq "$(jq -r .agent "$run/run.json")" claude "default agent pinned"
assert_not_contains "$(cat "$r/report")" "agent  " "claude report has no agent line"
assert_contains "$(cat "$r/report")" "  resume        /linear-loop --resume eng-1-loop" "claude report keeps the slash command"
jq 'del(.agent)' "$run/run.json" > "$r/t" && mv "$r/t" "$run/run.json"; : > "$FAKE_HERDR_LOG"
"$LA" --resume eng-1-loop >/dev/null
assert_contains "$(grep 'agent start' "$FAKE_HERDR_LOG")" "--kind claude --pane wT:p2 --timeout 120000 -- --model fable --permission-mode bypassPermissions --remote-control eng-1-loop" "old ledger resumes as claude"
# Review Focus 3
new; msg() { ( "$LA" "$@" 2>&1 ) || true; }
assert_contains "$(msg --agent gemini ENG-1)" "invalid agent 'gemini' (claude or codex)" "unknown agent"
assert_contains "$(msg --agent Codex ENG-1)" "invalid agent" "agent is case-sensitive"
assert_contains "$(msg ENG-1 --agent)" "--agent needs a value" "missing value"
assert_no_file "$run" "a refused launch leaves no run dir"; assert_no_file "$wt" "nor a design worktree"
"$LA" ENG-1 >/dev/null
assert_contains "$(msg --resume eng-1-loop --agent codex)" "--resume takes no --agent" "agent is pinned at launch"
# ---- guardrails -------------------------------------------------------------------
new; bare="$(mktemp -d)"; git init -q --bare "$bare"; git -C "$r" remote add origin "$bare"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)","Bash(supabase db:*)"]}\n' > "$r/.claude/herd.config.json"
out="$( (msg --agent codex ENG-1) || true )"
assert_contains "$out" "pnpm db:reset" "refusal lists the entries"
assert_no_file "$run" "deny refusal leaves no run dir"; assert_no_file "$wt" "nor a design worktree"
assert_exit 0 "$LA" --dry-run ENG-1                                   # claude is not affected
mkdir -p "$r/.codex/rules"; printf 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\nprefix_rule(pattern=["supabase","db"], decision="forbidden")\n' > "$r/.codex/rules/herd.rules"
assert_exit 1 "$LA" --dry-run --agent codex ENG-1                    # an uncommitted rules file never reaches a worktree
printf '# nothing\n' > "$r/.codex/rules/e.rules"; git -C "$r" add .codex/rules/e.rules; git -C "$r" -c user.name=t -c user.email=t@t commit -qm empty
assert_exit 1 "$LA" --dry-run --agent codex ENG-1                    # committed but empty: refuses
printf 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$r/.codex/rules/e.rules"; git -C "$r" add .codex/rules/e.rules; git -C "$r" -c user.name=t -c user.email=t@t commit -qm partial
out="$( ("$LA" --dry-run --agent codex ENG-1 2>&1) || true )"
assert_contains "$out" "  Bash(supabase db:*)" "partial coverage names the uncovered entry"
assert_not_contains "$out" "  Bash(pnpm db:reset)" "and not the covered one"
git -C "$r" add .codex/rules/herd.rules; git -C "$r" -c user.name=t -c user.email=t@t commit -qm rules
assert_contains "$("$LA" --dry-run --agent codex ENG-1 2>&1)" "DRY-RUN: block git push in $wt" "dry-run names the push block"
"$LA" --agent codex ENG-1 >"$r/report" 2>&1
assert_exit 128 git -C "$wt" push origin HEAD:refs/heads/probe        # blocked in the design worktree
assert_exit 0 git -C "$r" push origin HEAD:refs/heads/probe           # main checkout unaffected
assert_eq "$(git -C "$wt" status --porcelain)" "" "the block dirties nothing"
assert_contains "$(cat "$r/report")" "push          blocked in run worktrees; push finished branches from $r" "report says where to push"
# Review Focus 1: a re-created design worktree is blocked again
rm -rf "$wt"; git -C "$r" worktree prune; "$LA" --resume eng-1-loop >/dev/null
assert_exit 128 git -C "$wt" push origin HEAD:refs/heads/probe2
# a claude run's design worktree can push
new; bare="$(mktemp -d)"; git init -q --bare "$bare"; git -C "$r" remote add origin "$bare"; "$LA" ENG-1 >/dev/null
assert_exit 0 git -C "$wt" push origin HEAD:refs/heads/probe
# ---- wait-run.sh stretches --------------------------------------------------------
use_fake_herdr; d="$(mktemp -d)"; j="$d/run.json"; st="$d/watch.state"; export LOOP_POLL_SECONDS=0
printf '{"result":{"agents":[{"name":"x-orch"}]}}\n' > "$FAKE_HERDR_STATE/agents.json"
W() { "$LOOP/scripts/wait-run.sh" "$j" x-orch "$@"; }
printf '{"status":"running","updated_at":"a"}' > "$j"
out="$(W 0 "$st")" && rc=0 || rc=$?;  assert_eq "$out $rc" "TIMEOUT 8" "a stretch ends with TIMEOUT"
assert_file "$st" "state kept for the next stretch"
# Review Focus 4: the stale clock survives the stretch
out="$(LOOP_STALE_LIMIT_SECONDS=0 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "STUCK stale 7" "stale limit fires across stretches"
assert_no_file "$st" "a final result clears the state"
rm -f "$j"; W 0 "$st" >/dev/null || true
out="$(LOOP_CREATED_LIMIT_SECONDS=0 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "STUCK created 7" "created limit fires across stretches"
printf '{"status":"done","updated_at":"b"}' > "$j"; printf 'junk\n' > "$st"
assert_eq "$(W 0 "$st")" "DONE" "a corrupt state file is ignored"; assert_no_file "$st" "and cleared"
# state written for another ledger is not this run's
printf '{"status":"running","updated_at":"a"}' > "$j"; W 0 "$st" >/dev/null || true
cp "$j" "$d/other.json"
out="$(LOOP_STALE_LIMIT_SECONDS=1 "$LOOP/scripts/wait-run.sh" "$d/other.json" x-orch 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "TIMEOUT 8" "state of another ledger starts over"
# persisted clocks: old timestamps in the state file, limit larger than a fresh clock could reach
dd="$(cd "$d" && pwd)"; old=$(( $(date +%s) - 100 ))
mkstate() { jq -nc --arg l "$1" --argjson c "$2" --arg u "$3" --argjson s "$4" \
  '{ledger:$l, created_since:$c, updated:$u, updated_since:$s}' > "$st"; }
printf '{"status":"running","updated_at":"a"}' > "$j"
rm -f "$st"; out="$(LOOP_STALE_LIMIT_SECONDS=50 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "TIMEOUT 8" "fresh start does not hit a 50s stale limit"
mkstate "$dd/run.json" null a "$old"
out="$(LOOP_STALE_LIMIT_SECONDS=50 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "STUCK stale 7" "a loaded stale clock fires at limit 50"
mkstate "$dd/other-run.json" null a "$old"
out="$(LOOP_STALE_LIMIT_SECONDS=50 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "TIMEOUT 8" "old clocks of another ledger are not loaded"
rm -f "$j" "$st"; out="$(LOOP_CREATED_LIMIT_SECONDS=50 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "TIMEOUT 8" "fresh start does not hit a 50s created limit"
mkstate "$dd/run.json" "$old" "" null
out="$(LOOP_CREATED_LIMIT_SECONDS=50 W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "STUCK created 7" "a loaded created clock fires at limit 50"
printf '{"status":"running","updated_at":"a"}' > "$j"; printf 'junk\n' > "$st"
out="$(W 0 "$st")" && rc=0 || rc=$?
assert_eq "$out $rc" "TIMEOUT 8" "corrupt state on a running ledger starts over"
jq -e . "$st" >/dev/null && ok=valid || ok=invalid; assert_eq "$ok" "valid" "and is rewritten as JSON"
assert_exit 1 "$LOOP/scripts/wait-run.sh" "$j" x-orch 5                # three arguments is a usage error

# ---- loop.sh on a codex run -------------------------------------------------------
cx() {  # a mapped run pinned to codex with unpinned models; sets r run u wt L
  use_fake_herdr; r="$(make_repo)"; run="$(make_loop_run "$r")"; wt="$r/.claude/worktrees/eng-1-loop-design"
  jq '.agent="codex" | .models={orchestrator:"",brainstorm:"",advisor:""}' "$run/run.json" > "$r/t" && mv "$r/t" "$run/run.json"
  L() { "$LOOP/scripts/loop.sh" "$run" "$@"; }; u="$run/units/eng-12"; mkdir -p "$u"; printf '# t\n' > "$u/issue.md"
}
cx; L unit-start ENG-12 >/dev/null
start="$(grep 'agent start' "$FAKE_HERDR_LOG")"
assert_contains "$start" "agent start eng-1-loop-bs-eng-12 --kind codex" "brainstormer is a codex session"
assert_contains "$start" "-- --dangerously-bypass-approvals-and-sandbox" "unpinned: no model flag"
assert_not_contains "$start" "disallowedTools" "no claude deny list"; assert_not_contains "$start" "Bash(" "no claude patterns"
assert_eq "$(L unit ENG-12 | jq -r .bs_head)" "$(git -C "$wt" rev-parse HEAD)" "baseline recorded at unit-start"
sid="$(L unit ENG-12 | jq -r .session_id)"
: > "$FAKE_HERDR_LOG"; L restart ENG-12 >/dev/null
assert_contains "$(grep 'agent start' "$FAKE_HERDR_LOG" | head -1)" "-- resume $sid --dangerously-bypass-approvals-and-sandbox" "restart resumes the codex way"
sentinel() { mkdir -p "$r/docs/superpowers/specs" "$r/docs/superpowers/plans"; : > "$r/docs/superpowers/specs/s.md"; echo docs/superpowers/specs/s.md > "$r/docs/superpowers/plans/p.md"
  printf 'model: unknown\nspec: docs/superpowers/specs/s.md\nplan: docs/superpowers/plans/p.md\nadrs: none\n' > "$u/bs.done"; }
sentinel; out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$rc" 0 "codex: an unknown model line is not a mismatch"
printf x > "$wt/staged.txt"; git -C "$wt" add staged.txt
out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$(head -1 <<<"$out") $rc" "FAILED git-write 2" "a staged file fails the unit"
git -C "$wt" reset -q; rm "$wt/staged.txt"
git -C "$wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m moved
out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$(head -1 <<<"$out") $rc" "FAILED git-write 2" "a moved HEAD fails the unit"
L restart ENG-12 >/dev/null; sentinel
out="$(L check-bs ENG-12)" && rc=0 || rc=$?;  assert_eq "$rc" 2 "restart does not launder a moved HEAD"
L finish-agent ENG-12 >/dev/null 2>&1; L unit-start ENG-12 >/dev/null; sentinel
assert_exit 0 "$LOOP/scripts/loop.sh" "$run" check-bs ENG-12                       # a fresh brainstorm clears the violation
cx; L unit-start ENG-12 >/dev/null; L unit-set ENG-12 .bs_head null; sentinel
out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$(head -1 <<<"$out") $rc" "FAILED git-write 2" "a missing baseline fails the check, it is not skipped"
assert_contains "$out" "no baseline commit recorded" "and says why"
# bs.failed: the reported failure comes first, a git write is added after it
cx; L unit-start ENG-12 >/dev/null; printf 'model: x\nreason: stuck\n' > "$u/bs.failed"
out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$out $rc" "$(printf 'FAILED\nmodel: x\nreason: stuck 2')" "failed and clean: the old output, unchanged"
git -C "$wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m sneaky
out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$(sed -n 1,3p <<<"$out" | tr '\n' '|') $rc" "FAILED|model: x|reason: stuck| 2" "failed and written: the original reason is kept first"
assert_contains "$out" "FAILED git-write" "and the git write is added"
# no sentinel yet: a write already made is flagged, a clean worktree still reads NONE
cx; L unit-start ENG-12 >/dev/null
out="$(L check-bs ENG-12)" && rc=0 || rc=$?; assert_eq "$(head -1 <<<"$out") $rc" "NONE 3" "running and clean: NONE"
printf x > "$wt/q.txt"; git -C "$wt" add q.txt
out="$(L check-bs ENG-12)" && rc=0 || rc=$?; assert_eq "$(head -1 <<<"$out") $rc" "FAILED git-write 2" "running and staged: flagged before any sentinel"
cx; assert_exit 3 "$LOOP/scripts/loop.sh" "$run" check-bs ENG-12                   # no unit-start, no baseline, no sentinel: nothing to check
# the main checkout's stash list: a change is a warning on stderr, never a failure
cx; L unit-start ENG-12 >/dev/null; sentinel
err="$(L check-bs ENG-12 2>&1 >/dev/null)"; assert_eq "$err" "" "stash list unchanged: no warning"
printf y > "$r/tracked-probe.txt"; git -C "$r" add tracked-probe.txt; git -C "$r" -c user.name=t -c user.email=t@t stash -q
out="$(L check-bs ENG-12 2>"$r/err")" && rc=0 || rc=$?
assert_eq "$out $rc" "DONE 0" "a stash in the main checkout does not fail the unit"
assert_contains "$(cat "$r/err")" "WARNING main-checkout-stash" "but it is warned about"
cx; L unit-start ENG-12 >/dev/null; sentinel; printf x > "$wt/s.txt"; git -C "$wt" add s.txt; assert_exit 2 "$LOOP/scripts/loop.sh" "$run" check-bs ENG-12
cx; L unit-start ENG-12 >/dev/null; sentinel; printf x > "$r/own.txt"; git -C "$r" add own.txt
assert_exit 0 "$LOOP/scripts/loop.sh" "$run" check-bs ENG-12
# a claude run never runs the git-write check and keeps its model gate
use_fake_herdr; r="$(make_repo)"; run="$(make_loop_run "$r")"; wt="$r/.claude/worktrees/eng-1-loop-design"
L() { "$LOOP/scripts/loop.sh" "$run" "$@"; }; u="$run/units/eng-12"; mkdir -p "$u"; printf '# t\n' > "$u/issue.md"
L unit-start ENG-12 >/dev/null; sentinel; out="$(L check-bs ENG-12)" && rc=0 || rc=$?
assert_eq "$out $rc" "FAILED model-mismatch 2" "claude keeps the model gate"
sed -i.bak '1s/.*/model: fable/' "$u/bs.done"; printf x > "$wt/s.txt"; git -C "$wt" add s.txt
assert_exit 0 "$LOOP/scripts/loop.sh" "$run" check-bs ENG-12
# exec passes --agent to herd only on codex
exec_ready() {  # on the current run: a planning ENG-12 with a spec and plan, as test-loop-exec.sh sets one up
  local spec=docs/superpowers/specs/x-design.md plan=docs/superpowers/plans/x-phase-1-shell.md
  mkdir -p "$r/docs/superpowers/specs" "$r/docs/superpowers/plans"; : > "$r/$spec"; : > "$r/$plan"
  L unit-set ENG-10 . "$(L unit ENG-10 | jq '.phase="done"')"
  L unit-set ENG-12 . "$(L unit ENG-12 | jq --arg s "$spec" --arg p "$plan" '.spec=$s | .plan=$p | .phase="planning"')"
}
cx; exec_ready; mkdir -p "$run/units/eng-12"; echo stale > "$run/units/eng-12/watch.state"; L exec ENG-12 >/dev/null
assert_eq "$([ -e "$run/units/eng-12/watch.state" ] && echo kept || echo removed)" removed "exec clears a leftover watch.state"
assert_eq "$(jq -r .agent "$r/.claude/herd-runs/eng-12/run.json")" codex "herd run follows the loop's agent"
use_fake_herdr; r="$(make_repo)"; run="$(make_loop_run "$r")"
L() { "$LOOP/scripts/loop.sh" "$run" "$@"; }; exec_ready; L exec ENG-12 >/dev/null
assert_eq "$(jq -r .agent "$r/.claude/herd-runs/eng-12/run.json")" claude "a claude run launches herd as claude"
assert_contains "$(grep 'agent start eng-12-orch' "$FAKE_HERDR_LOG")" "--kind claude" "claude herd orchestrator"
# ---- templates: markers -----------------------------------------------------------
T="$LOOP/templates"
assert_eq "$(grep -ohE '^<!-- agent:[a-z-]+' "$T"/*.tmpl.md | sed 's/.*agent://' | sort -u | tr '\n' ' ')" \
  "advisor-dispatch bs-failed-check builder-check deny-list herd-resume-hint human-reply map-apply-resume map-only-resume model-check model-line model-screen output-style recovery-cap-row recovery-table waiting wake-check " "the documented block names"
for f in orchestrator brainstorm-brief; do
  assert_eq "$(grep -cE '^<!-- agent:' "$T/$f.tmpl.md")" "$(grep -cE '^<!-- /agent:' "$T/$f.tmpl.md")" "$f: markers are paired"
done
assert_eq "$(grep -cE 'agent:' "$T"/advisor-*.tmpl.md | awk -F: '{n+=$2} END {print n}')" 0 "advisor prompts carry no blocks"
# a codex render with a fragment missing fails loudly, at the loop's own templates
tmp="$(mktemp -d)"; cp -R "$T/." "$tmp/"; rm -rf "$tmp/agents"
out="$(HERD_AGENT=codex "$HERD/scripts/render.sh" "$tmp/brainstorm-brief.tmpl.md" X=y 2>&1)" && rc=0 || rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo fails)" fails "codex render without fragments fails"
assert_contains "$out" "model-check" "and names the missing fragment"
# ---- codex renderings -------------------------------------------------------------
new; mkdir -p "$r/.codex/rules"; printf 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$r/.codex/rules/x.rules"; git -C "$r" add .codex; git -C "$r" -c user.name=t -c user.email=t@t commit -qm rules
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)"]}\n' > "$r/.claude/herd.config.json"
"$LA" --agent codex ENG-1 >/dev/null; orch="$(cat "$run/orchestrator.md")"
cx; brief="$(cat "$(L unit-start ENG-12)")"
for f in "$T"/agents/codex/*.md "$T"/advisor-*.tmpl.md; do all="${all:-}$(cat "$f")"; done
for s in 'Skill tool' 'Agent tool' 'caveman:caveman' 'Claude banner' 'system prompt' 'Remote Control' 'run_in_background' '--remote-control'; do
  assert_not_contains "$orch" "$s" "codex orchestrator: no '$s'"
  assert_not_contains "$brief" "$s" "codex brief: no '$s'"
  assert_not_contains "$all" "$s" "codex fragments and advisor prompts: no '$s'"
done
assert_eq "$(printf '%s\n' "$orch" "$brief" | grep -c '{{' || true)" 0 "codex brief: no placeholder"
assert_eq "$(printf '%s\n' "$orch" "$brief" | grep -cE '^<!-- /?agent:' || true)" 0 "no raw marker in a rendered file"
for n in $(grep -ohE '^<!-- agent:[a-z-]+' "$T"/*.tmpl.md | sed 's/.*agent://' | sort -u); do assert_file "$T/agents/codex/$n.md" "fragment $n"; done
assert_not_contains "$orch" "LOOP-WAKE-OK" "no wake check on codex"
assert_contains "$orch" "run \`check-bs ID\` first, then pause \`recovery-cap\` with all of its output" "codex: a bs.failed pause carries check-bs's output"
assert_contains "$orch" "When it prints \`FAILED" "codex: a quiet brainstormer is checked for a git write before the recovery table"
assert_eq "$(grep -c '^| `recovery-cap` |' <<<"$orch")" 1 "codex: one recovery-cap row"
row="$(grep '^| `recovery-cap` |' <<<"$orch")"
assert_contains "$row" "\`FAILED git-write\` → never \`restart\`" "codex: a git write is not retried with restart"
assert_contains "$row" "\`finish-agent ID\`, \`unit-start ID\`" "codex: it is retried as a fresh brainstorm"
assert_not_contains "$orch" "/linear-loop --resume" "codex orchestrator types no Claude slash command to resume"
assert_not_contains "$orch" "/execute-plans --resume" "codex orchestrator names no herd slash command"
assert_not_contains "$brief" "/linear-loop --resume" "codex brainstormer brief names no slash command"
assert_not_contains "$brief" "/execute-plans --resume" "codex brainstormer brief names no herd slash command"
assert_contains "$orch" "launch.sh --resume $(basename "$run")" "codex orchestrator resumes through the launcher script"
assert_contains "$orch" "wait-run.sh <herd ledger> <orch name> 300 " "the watcher is called in stretches"
assert_contains "$orch" '`TIMEOUT`' "the orchestrator knows the timeout result"
assert_contains "$orch" 'never repeat `prompt-wait`' "a timed-out prompt is not typed twice"
assert_contains "$orch" "300000" "the stretch length is rendered"
assert_contains "$orch" "provisional" "the codex recovery table is marked provisional"
assert_contains "$orch" "in this session's terminal" "human replies arrive in the terminal"
assert_contains "$orch" "codex default" "unpinned models are labelled"
assert_not_contains "$brief" "model-mismatch" "no mismatch stop for a codex brainstormer"
assert_contains "$brief" "superpowers:brainstorming" "the skill is still named"
# the deny list reaches the brief only when the repo has one
assert_not_contains "$brief" "pnpm db:reset" "no list without a config"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)"]}\n' > "$r/.claude/herd.config.json"
L finish-agent ENG-12 >/dev/null 2>&1 || true; use_fake_herdr
assert_contains "$(cat "$(L unit-start ENG-12)")" "pnpm db:reset" "codex brief lists the repo's forbidden commands"
# Review Focus 5: a fragment key nobody passes stops the launch
new; tl="$(mktemp -d)"; cp -R "$LOOP/." "$tl/"; printf '{{NOT_A_KEY}}\n' >> "$tl/templates/agents/codex/waiting.md"
out="$( ("$tl/scripts/launch.sh" --agent codex ENG-1 2>&1) || true )"; rc=0; "$tl/scripts/launch.sh" --agent codex ENG-1 >/dev/null 2>&1 || rc=$?
assert_eq "$rc" 1 "an unpassed fragment key stops the launch"
assert_contains "$out" "could not render" "and says so"
assert_eq "$(grep -c 'agent start' "$FAKE_HERDR_LOG" || true)" 0 "no agent was started"
# ---- wait-run.sh: a planted state file is never evaluated ---------------------------
d="$(cd "$(mktemp -d)" && pwd)"; j="$d/run.json"; st="$d/watch.state"; mark="$d/MARKER"
printf '{"result":{"agents":[{"name":"x-orch"}]}}\n' > "$FAKE_HERDR_STATE/agents.json"
jq -n --arg l "$j" --arg c "a[\$(touch $mark)]" '{ledger: $l, created_since: $c, updated: "", updated_since: null}' > "$st"
out="$(LOOP_POLL_SECONDS=0 "$LOOP/scripts/wait-run.sh" "$j" x-orch 0 "$st" 2>&1)" && rc=0 || rc=$?
assert_eq "$([ -e "$mark" ] && echo created || echo absent)" absent "a planted created_since is not evaluated"
assert_eq "$out" "TIMEOUT" "a planted state starts fresh: the stretch ends as on a first call"
assert_eq "$(jq -r .created_since "$st")" "$(jq -r .created_since "$st" | grep -E '^[0-9]+$' || echo bad)" "fresh state holds a number"
jq -n --arg l "$j" --arg u "a[\$(touch $mark)]" '{ledger: $l, created_since: null, updated: "-", updated_since: $u}' > "$st"
LOOP_POLL_SECONDS=0 "$LOOP/scripts/wait-run.sh" "$j" x-orch 0 "$st" >/dev/null 2>&1 || true
assert_eq "$([ -e "$mark" ] && echo created || echo absent)" absent "a planted updated_since is not evaluated"
# ---- docs -------------------------------------------------------------------------
skill="$(cat "$LOOP/SKILL.md")"; prompt="$(cat "$LOOP/../../prompts/linear-loop.prompt.md")"
for s in '## Launching' '## Running on Codex' '--agent claude|codex' 'FAILED git-write' 'bs_head' 'TIMEOUT' 'watch.state' \
         'templates/agents/codex' 'codex mcp add' 'not been verified on a real Codex' 'main checkout is not checked'; do
  assert_contains "$skill" "$s" "skill documents $s"
done
assert_contains "$skill" ".agents/skills/linear-loop-engine/scripts/launch.sh --agent codex" "skill gives the direct Codex command (no skill invocation needed)"
assert_contains "$(sed -n 1,6p "$LOOP/SKILL.md")" "disable-model-invocation: true" "the engine skill keeps its invocation guard"
assert_contains "$skill" "run it only on issues from authors you trust" "trust warning unchanged"
assert_contains "$skill" "permissions bypassed" "trust warning names the bypass"
assert_contains "$prompt" "--agent claude|codex" "prompt documents the flag"
assert_contains "$prompt" '[--agent <claude|codex>]' "argument hint has the flag"
guard="$(cat "$LOOP/agents/openai.yaml" 2>/dev/null || true)"
assert_contains "$guard" "allow_implicit_invocation: false" "codex may not invoke the engine skill on its own"
finish
