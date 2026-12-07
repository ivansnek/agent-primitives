A fresh subagent each time (one per question message, one per spec review), spawned with a clean
context (not a copy of this session's history), read-only. When `{{ADVISOR_MODEL}}` is not
`codex default`, set that model and a reasoning effort explicitly on the spawn; otherwise
inherit. If this session has no tool to spawn a subagent: `fail "no subagent tool: enable Codex multi-agent support"`
and stop; never answer in an advisor's place. Read the prompt template, replace every `[FIELD]`
with its value, and send the result as the subagent's prompt. Values:
