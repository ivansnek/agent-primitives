#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
use_fake_herdr
plan=docs/superpowers/plans/2026-09-04-sample-feature-phase-1-shell.md
L() { "$HERD/scripts/launch.sh" "$@"; }
BYPASS=--dangerously-bypass-approvals-and-sandbox

# ---- claude stays silent about the agent
r="$(make_repo)"; cd "$r"
out="$(L --dry-run "$plan" 2>&1)"
assert_not_contains "$out" "agent=" "claude dry-run does not mention the agent"
assert_exit 1 "$HERD/scripts/launch.sh" --dry-run --agent gemini "$plan"
msg="$( (L --dry-run --agent gemini "$plan" 2>&1) || true )"
assert_contains "$msg" "invalid agent 'gemini' (claude or codex)" "unknown agent is named"
assert_exit 1 "$HERD/scripts/launch.sh" --dry-run "$plan" --agent

# ---- codex dry-run
out="$(L --dry-run --agent codex "$plan" 2>&1)"
assert_contains "$out" "DRY-RUN: agent=codex" "codex dry-run names the agent"
assert_contains "$out" "DRY-RUN: models orchestrator=codex default plan=codex default review=codex default" "no model defaults on codex"
assert_contains "$out" "agent start sample-feature-orch --kind codex --pane <root_pane> --timeout 120000 -- $BYPASS" "codex orchestrator start"
assert_contains "$out" "DRY-RUN: block git push in $r/.claude/worktrees/sample-feature" "dry-run announces the push block"
assert_not_contains "$out" "--model" "no claude flag on a codex run"
out="$(L --dry-run --agent codex --worker-model gpt-6.2-sol --orchestrator-model gpt-6.2-astra "$plan" 2>&1)"
assert_contains "$out" "models orchestrator=gpt-6.2-astra plan=gpt-6.2-sol review=codex default" "pinned codex models"
assert_contains "$out" "-- -m gpt-6.2-astra $BYPASS" "pinned orchestrator model is passed"

# ---- codex launch
bare="$(mktemp -d "${TMPDIR:-/tmp}/herd-bare.XXXXXX")"; git init -q --bare "$bare"; git remote add origin "$bare"
out="$(L --agent codex --worker-model gpt-6.2-sol "$plan" 2>&1)"
run="$r/.claude/herd-runs/sample-feature"; wt="$r/.claude/worktrees/sample-feature"
assert_eq "$(jq -r .agent "$run/run.json")" codex "agent pinned in the ledger"
assert_eq "$(jq -r '.models | "[\(.orchestrator)][\(.plan)][\(.review)]"' "$run/run.json")" "[][gpt-6.2-sol][]" "unpinned models are empty strings"
assert_contains "$(cat "$FAKE_HERDR_LOG")" "agent start sample-feature-orch --kind codex --pane wT:p1 --timeout 120000 -- $BYPASS" "codex orchestrator started"
assert_contains "$out" "agent         codex" "report names the agent"
assert_contains "$out" "sample-feature-plan-N (gpt-6.2-sol) / sample-feature-audit-N (codex default)" "report labels unpinned models"
assert_contains "$out" "git push is blocked in this worktree; push the branch from $r" "report says where to push from"
assert_contains "$out" "  resume        $HERD/scripts/launch.sh --resume sample-feature" "codex report gives the script form of resume"
assert_not_contains "$out" "/execute-plans --resume" "codex report has no slash command"
assert_exit 128 git -C "$wt" push origin feat/sample-feature
assert_not_contains "$(cat "$run/orchestrator.md")" "{{" "orchestrator file still renders"

# ---- resume
assert_exit 1 "$HERD/scripts/launch.sh" --resume sample-feature --agent codex
msg="$( (L --resume sample-feature --agent codex 2>&1) || true )"
assert_contains "$msg" "--resume takes no --agent: the agent is pinned at launch (see .agent in run.json)" "resume rejects --agent"
out="$(L --dry-run --resume sample-feature 2>&1)"
assert_contains "$out" "--kind codex --pane <pane> --timeout 120000 -- $BYPASS" "resume dry-run reads the pinned agent"
git -C "$wt" config --worktree --unset remote.origin.pushurl
: > "$FAKE_HERDR_LOG"; L --resume sample-feature >/dev/null 2>&1
assert_contains "$(cat "$FAKE_HERDR_LOG")" "agent start sample-feature-orch --kind codex --pane wT:p2 --timeout 120000 -- $BYPASS" "resume starts a codex orchestrator"
assert_eq "$(git -C "$wt" config --get remote.origin.pushurl)" "herd-push-blocked://run-sample-feature" "resume re-installs the push block"

# ---- claude report has no blank lines (byte-identical to before the flag)
r4="$(make_repo)"; cd "$r4"; out="$(L "$plan" 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -c '^$')" 0 "claude report has no blank line"
assert_not_contains "$out" "push          " "claude report has no push line"
assert_contains "$out" "  resume        /execute-plans --resume " "claude report keeps the slash command"

# ---- a ledger from before the flag is a claude run
r2="$(make_repo)"; cd "$r2"; L "$plan" >/dev/null 2>&1; run2="$r2/.claude/herd-runs/sample-feature"
assert_eq "$(jq -r .agent "$run2/run.json")" claude "a claude launch pins claude"
assert_eq "$(git -C "$r2/.claude/worktrees/sample-feature" config --get extensions.worktreeConfig || true)" "" "a claude run installs no push block"
jq 'del(.agent)' "$run2/run.json" > "$run2/t" && mv "$run2/t" "$run2/run.json"
: > "$FAKE_HERDR_LOG"; L --resume sample-feature >/dev/null 2>&1
assert_contains "$(cat "$FAKE_HERDR_LOG")" "--kind claude --pane wT:p3 --timeout 120000 -- --model fable --permission-mode bypassPermissions" "old ledger resumes as claude"

# ---- disallowedTools: refuse until a rules file is committed on the base (Review Focus 2)
r3="$(make_repo)"; cd "$r3"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)"]}\n' > "$r3/.claude/herd.config.json"
assert_exit 0 "$HERD/scripts/launch.sh" --dry-run "$plan"
assert_exit 1 "$HERD/scripts/launch.sh" --dry-run --agent codex "$plan"
msg="$( (L --dry-run --agent codex "$plan" 2>&1) || true )"
assert_contains "$msg" 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")' "refusal suggests the rule"
mkdir -p .codex/rules; printf '# r\n' > .codex/rules/herd.rules
git add .codex/rules/herd.rules; git -c user.email=t@t -c user.name=t commit -q -m rules
assert_exit 1 "$HERD/scripts/launch.sh" --dry-run --agent codex "$plan"   # committed but empty: no coverage
printf 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > .codex/rules/herd.rules
assert_exit 1 "$HERD/scripts/launch.sh" --dry-run --agent codex "$plan"   # covering but uncommitted
git add .codex/rules/herd.rules; git -c user.email=t@t -c user.name=t commit -q -m rules2
assert_exit 0 "$HERD/scripts/launch.sh" --dry-run --agent codex "$plan"

finish
