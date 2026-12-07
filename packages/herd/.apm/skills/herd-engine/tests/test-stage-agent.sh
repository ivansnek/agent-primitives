#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
use_fake_herdr
export HERD_POLL_SECONDS=0
plan=docs/superpowers/plans/2026-09-04-sample-feature-phase-1-shell.md
BYPASS=--dangerously-bypass-approvals-and-sandbox
r="$(make_repo)"; cd "$r"
printf '{"version":1,"planStyle":"terse for this test"}\n' > "$r/.claude/herd.config.json"
"$HERD/scripts/launch.sh" --agent codex --worker-model gpt-6.2-sol "$plan" >/dev/null 2>&1
run="$r/.claude/herd-runs/sample-feature"; wt="$r/.claude/worktrees/sample-feature"
S() { "$HERD/scripts/stage.sh" "$run" "$@"; }
rc() { local c=0; "$HERD/scripts/stage.sh" "$run" "$@" >/dev/null 2>&1 || c=$?; echo "$c"; }

# ---- spawn: codex kind, pinned model, no claude flags, no append file
: > "$FAKE_HERDR_LOG"; S spawn-plan 1 >/dev/null
start="$(grep 'agent start sample-feature-plan-1' "$FAKE_HERDR_LOG")"
assert_eq "$start" "agent start sample-feature-plan-1 --kind codex --pane wT:p2 --timeout 120000 -- -m gpt-6.2-sol $BYPASS" "codex plan worker command"
assert_no_file "$run/plan-append.txt" "no system-prompt append file on codex"

# ---- check: no model gate on codex
G() { git -C "$wt" -c user.email=t@t -c user.name=t "$@"; }
G commit -q --allow-empty -m work
printf 'model: something-the-engine-never-heard-of\n' > "$run/plan-1.done"
assert_contains "$(S check 1 plan)" "DONE " "an unknown model line passes on codex"

# ---- the unpinned reviewer starts with no -m
: > "$FAKE_HERDR_LOG"; S spawn-audit 1 >/dev/null
assert_eq "$(grep 'agent start sample-feature-audit-1' "$FAKE_HERDR_LOG")" "agent start sample-feature-audit-1 --kind codex --pane wT:p3 --timeout 120000 -- $BYPASS" "unpinned auditor uses the codex default"

# ---- restart: resume is a leading subcommand
assert_eq "$(S restart 1 audit)" "$run/audit-1.brief.md"
assert_contains "$(cat "$FAKE_HERDR_LOG")" "agent start sample-feature-audit-1 --kind codex --pane wT:p3 --timeout 120000 -- resume sess-test-1 $BYPASS" "restart resumes the codex session"

# ---- waits pass TIMEOUT through
printf '{"result":{"agents":[{"name":"sample-feature-audit-1"}]}}' > "$FAKE_HERDR_STATE/agents.json"
: > "$FAKE_HERDR_STATE/wait-timeout"
assert_eq "$(rc wait sample-feature-audit-1 1000)" 8 "stage wait exits 8 on a codex timeout"
assert_eq "$(S wait sample-feature-audit-1 1000 2>/dev/null || true)" "TIMEOUT"
assert_eq "$(rc prompt-wait sample-feature-audit-1 hi 1000)" 8 "stage prompt-wait exits 8 on a codex timeout"
rm "$FAKE_HERDR_STATE/wait-timeout" "$FAKE_HERDR_STATE/agents.json"

# ---- Review Focus 4: the ledger decides, not the environment
r2="$(make_repo)"; cd "$r2"; "$HERD/scripts/launch.sh" "$plan" >/dev/null 2>&1
run2="$r2/.claude/herd-runs/sample-feature"
: > "$FAKE_HERDR_LOG"; HERD_AGENT=codex "$HERD/scripts/stage.sh" "$run2" spawn-plan 1 >/dev/null
assert_contains "$(cat "$FAKE_HERDR_LOG")" "--kind claude --pane wT:p4 --timeout 120000 -- --model sonnet --permission-mode bypassPermissions" "an exported HERD_AGENT does not change a claude run"
printf 'model: gpt-6.2-sol\n' > "$run2/plan-1.done"
assert_eq "$(c=0; "$HERD/scripts/stage.sh" "$run2" check 1 plan >/dev/null 2>&1 || c=$?; echo "$c")" 2 "claude keeps its model gate"

# ---- Review Focus 5: an unknown pinned agent stops every command
jq '.agent = "gemini"' "$run2/run.json" > "$run2/t" && mv "$run2/t" "$run2/run.json"
assert_exit 1 "$HERD/scripts/stage.sh" "$run2" note hello
assert_contains "$( ("$HERD/scripts/stage.sh" "$run2" note hello 2>&1) || true)" "invalid agent 'gemini' (claude or codex)" "the error names the bad value"
assert_exit 1 "$HERD/scripts/launch.sh" --resume sample-feature

finish
