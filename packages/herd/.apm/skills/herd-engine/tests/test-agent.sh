#!/usr/bin/env bash
# The per-agent adapter: one place knows what each agent CLI needs.
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
HERD_AGENT=codex                      # an inherited value must not survive sourcing lib.sh
source "$HERD/scripts/lib.sh"
use_fake_herdr
r="$(make_repo)"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)"]}\n' > "$r/.claude/herd.config.json"

# ---- defaults and validation
assert_eq "$HERD_AGENT" claude "sourcing lib.sh resets the agent to claude"
assert_eq "$(bash -c 'printf %s "${HERD_AGENT:-unset}"')" claude "the agent is exported to child processes"
herd_use_agent codex; assert_eq "$(bash -c 'printf %s "$HERD_AGENT"')" codex "herd_use_agent updates the exported value"; herd_use_agent claude
assert_eq "$(herd_validate_agent codex)" codex "codex is an agent"
assert_eq "$(herd_validate_agent CODEX)" codex "agent names are case-insensitive"
assert_exit 1 herd_validate_agent gemini
assert_contains "$(herd_validate_agent gemini 2>&1 || true)" "invalid agent 'gemini' (claude or codex)" "error names the valid agents"
j="$r/run.json"; printf '{"updated_at":null}\n' > "$j"
assert_eq "$(herd_ledger_agent "$j")" claude "a ledger with no .agent is a claude run"
herd_ledger_set_str "$j" .agent codex
assert_eq "$(herd_ledger_agent "$j")" codex "ledger agent read back"
assert_exit 1 herd_use_agent gemini

# ---- claude: today's vectors, exactly
herd_session_flags fable
assert_eq "${HERD_FLAGS[*]}" "--model fable --permission-mode bypassPermissions" "claude session flags"
herd_worker_flags sonnet "$r"
assert_eq "${HERD_FLAGS[*]}" "--model sonnet --permission-mode bypassPermissions --disallowedTools Bash(git push) Bash(git push:*) Bash(pnpm db:reset)" "claude worker flags unchanged"
herd_flags_add_deny "Bash(git commit:*)" "Bash(git add:*)"
assert_eq "${HERD_FLAGS[*]: -2}" "Bash(git commit:*) Bash(git add:*)" "claude: extra denies extend the list"
herd_resume_args s1;        assert_eq "${HERD_RESUME[*]}" "--resume s1" "claude resume"
herd_append_args /x/f.txt;  assert_eq "${HERD_APPEND[*]}" "--append-system-prompt-file /x/f.txt" "claude append"
herd_remote_args my-slug;   assert_eq "${HERD_REMOTE[*]}" "--remote-control my-slug" "claude remote control"
assert_exit 0 herd_model_gate_enabled
assert_eq "$(herd_model_label sonnet)" sonnet "a pinned model is its own label"
herd_agent_start a1 wT:p1 -- --x >/dev/null
assert_contains "$(cat "$FAKE_HERDR_LOG")" "agent start a1 --kind claude --pane wT:p1 --timeout 120000 -- --x" "claude kind"

# ---- codex
herd_use_agent codex
herd_session_flags ""
assert_eq "${HERD_FLAGS[*]}" "--dangerously-bypass-approvals-and-sandbox" "codex, unpinned: no model flag"
herd_session_flags gpt-6.2-sol
assert_eq "${HERD_FLAGS[*]}" "-m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox" "codex, pinned"
herd_worker_flags gpt-6.2-sol "$r"
assert_eq "${HERD_FLAGS[*]}" "-m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox" "codex worker flags carry no deny list"
herd_flags_add_deny "Bash(git commit:*)"
assert_eq "${#HERD_FLAGS[@]}" 3 "codex: extra denies are a no-op"
herd_resume_args s1;        assert_eq "${HERD_RESUME[*]}" "resume s1" "codex resume is a subcommand"
herd_append_args /x/f.txt;  assert_eq "${#HERD_APPEND[@]}" 0 "codex has no system-prompt append"
herd_remote_args my-slug;   assert_eq "${#HERD_REMOTE[@]}" 0 "codex has no remote control"
assert_exit 1 herd_model_gate_enabled
assert_eq "$(herd_model_label "")" "codex default" "an unpinned model is labelled"
assert_eq "$(herd_model_label gpt-6.2-sol)" gpt-6.2-sol "a pinned codex model is its own label"
herd_agent_start a2 wT:p1 -- resume s1 >/dev/null
assert_contains "$(cat "$FAKE_HERDR_LOG")" "agent start a2 --kind codex --pane wT:p1 --timeout 120000 -- resume s1" "codex kind"
printf -v typed '%q ' codex resume 0199aaaa-bbbb-7ccc-8ddd-eeeeffff0000 "${HERD_FLAGS[@]}"
assert_eq "$([ "${#typed}" -lt 1024 ] && echo yes || echo no)" yes "typed codex command stays under the 1024-byte tty limit"
herd_use_agent claude
assert_contains "$(herd_validate_model --worker-model 'so net' 2>&1 || true)" "gpt-" "model error no longer names claude examples only"

# ---- waits: a timeout is its own result on codex, and what it always was on claude
printf '{"result":{"agents":[{"name":"w1"}]}}' > "$FAKE_HERDR_STATE/agents.json"
assert_eq "$HERD_CODEX_WAIT_MS" 300000 "codex wait stretch is five minutes"
: > "$FAKE_HERDR_STATE/wait-timeout"
out="$(herd_agent_wait w1 1000 2>/dev/null)" && c=0 || c=$?
assert_eq "$out $c" "WAIT-ERROR 5" "claude: a timed-out wait is still WAIT-ERROR"
out="$(herd_agent_prompt_wait w1 hi 1000 2>/dev/null)" && c=0 || c=$?
assert_eq "$out $c" "WAIT-ERROR 5" "claude: a timed-out prompt-wait is still WAIT-ERROR"
herd_use_agent codex
out="$(herd_agent_wait w1 1000 2>/dev/null)" && c=0 || c=$?
assert_eq "$out $c" "TIMEOUT 8" "codex: wait reports the timeout"
out="$(herd_agent_prompt_wait w1 hi 1000 2>/dev/null)" && c=0 || c=$?
assert_eq "$out $c" "TIMEOUT 8" "codex: prompt-wait reports the timeout"
rm "$FAKE_HERDR_STATE/wait-timeout"; : > "$FAKE_HERDR_STATE/stall"
out="$(herd_agent_prompt_wait w1 /status 1000 2>/dev/null)" && c=0 || c=$?
assert_eq "$out $c" "STALLED 7" "codex: a stall is still a stall"
rm "$FAKE_HERDR_STATE/stall"
assert_eq "$(herd_agent_wait w1 1000)" "SETTLED idle" "codex: a settled wait is unchanged"
herd_use_agent claude; rm "$FAKE_HERDR_STATE/agents.json"

# ---- no script but lib.sh spells an agent CLI flag
leak="$(grep -nE -- '--permission-mode|bypassPermissions|--disallowedTools|--append-system-prompt-file|--dangerously-bypass|--remote-control|--kind (claude|codex)|-- --model' \
  "$HERD/scripts/launch.sh" "$HERD/scripts/stage.sh" "$HERD/scripts/render.sh" "$HERD/scripts/prep-default.sh" || true)"
assert_eq "$leak" "" "agent flags live in lib.sh only"

finish
