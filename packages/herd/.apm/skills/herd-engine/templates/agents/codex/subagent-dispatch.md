- Subagents work in `{{WORKTREE}}` on branch `{{BRANCH}}`, the checkout you are in. Never
  give one its own worktree or branch, and never run two implementers at once.
- Spawn each subagent with a clean context, as superpowers' `references/codex-tools.md`
  describes. When this run pins a model, set the model and the reasoning effort explicitly
  on every spawn.
- If this session has no agent-spawning tool, write the failure sentinel with
  `reason: no subagent tool in this Codex session (enable multi-agent support)` and stop.
