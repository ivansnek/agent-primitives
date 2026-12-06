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
assert_contains "$(cat "$r/report")" "herdr agent focus eng-1-loop-loop" "report says where to answer"
# resume reads the pin
: > "$FAKE_HERDR_LOG"; "$LA" --resume eng-1-loop >/dev/null
assert_contains "$(grep 'agent start' "$FAKE_HERDR_LOG")" "--kind codex" "resume keeps the agent"
# a ledger from before the flag is a claude run
new; "$LA" ENG-1 >"$r/report" 2>&1
assert_eq "$(jq -r .agent "$run/run.json")" claude "default agent pinned"
assert_not_contains "$(cat "$r/report")" "agent  " "claude report has no agent line"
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
finish
