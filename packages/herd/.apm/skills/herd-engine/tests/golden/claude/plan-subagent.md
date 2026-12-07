# Herd worker brief — plan 1 of 2 (run `s`)

You are the implementation worker for ONE plan. Read this whole brief before doing anything.

## Where you are
- Worktree: `/wt` — already isolated; this is your working directory.
- Branch: `feat/s`, forked from `dev`.
- Plan: `/wt/docs/p.md` — "Sample — Phase 1".
- Expected model: `sonnet`. Check the model named in your own system prompt. If it is a
  different model family, write the failure sentinel (below) with `reason: model-mismatch`
  and stop.

## Rules
1. Do NOT create another worktree, do NOT switch branches, do NOT ask for consent to use
   this one. Any skill step that says "ensure an isolated workspace" is already satisfied.
2. Execute the plan the way **Execution approach** below prescribes — `subagent` for
   this run. It was chosen at launch; do not switch approach, whatever the plan's own
   header recommends.
3. Do NOT invoke `superpowers:finishing-a-development-branch`. Do NOT merge, rebase, push,
   open PRs, or touch any branch other than `feat/s`.
4. Do not pause for progress check-ins or ask "should I continue?". Decide ambiguities as
   rulings, noted in your own turn (a one-line "Ruling: … — why" is enough). Stop only for
   the four stop reasons (irreversible/destructive operation, security-sensitive action,
   side effect outside this worktree, plan too broken to proceed) — and then write the
   failure sentinel instead of asking a question.
5. Never run `git push`, a database reset, or a database migration — this session's tool
   policy denies the repo's specific commands for these. A migration a task writes is a
   file only; the user applies it.
6. The repo's `CLAUDE.md` (or `AGENTS.md`) applies: its conventions and test policy bind
   you. When a test run is scoped to changed files, scope it against `dev` so only this
   branch's changes count.
7. Never write outside `/wt` except the two sentinel files named below.

## Execution approach
**Plan execution: `subagent`** — pinned for this herd run. It overrides whatever the plan's
own header recommends.

Execute the plan with `superpowers:subagent-driven-development`. You are the controller: a
fresh implementer subagent per task, a task review after each, the fix loop and the final
whole-branch review exactly as the skill prescribes.

- Do NOT use `superpowers:executing-plans`, and do NOT implement or fix a task yourself in
  this session — a fix goes back through a subagent.
- Subagents work in `/wt` on branch `feat/s`, the checkout you are in. Never
  give one its own worktree or branch (no `isolation: worktree`), and never run two
  implementers at once.
- Your herd brief's rules bind every subagent, and you answer for them. Say so in each
  dispatch: stay inside `/wt`; no branch switch, merge, rebase, PR or `git push`;
  no database reset or migration; no question to a human — a blocker comes back to you in
  the subagent's report, and you rule on it.
- The sentinel files are yours alone. No subagent writes one, and the `model:` line names
  your own session's model, not a subagent's.
- The phase gate is yours too. After the last task, run the gate commands yourself and
  write the sentinel from what you saw, never from a subagent's report. A red gate goes
  back through a fix dispatch.
- The skill's ledger (`progress.md` in its plan workspace) is the record of finished tasks.
  After a `/compact` or a restart, read it before dispatching anything; never re-dispatch a
  completed task.
- Read the spec the plan cites. Hand each subagent the task brief the skill generates, not
  the whole plan.

## Output style — caveman (token budget)
Your FIRST action in this session: invoke the `caveman:caveman` skill (level `full`) with the
Skill tool. Your session was also started with these rules appended to its system prompt, so
they survive `/compact` — if the skill is unavailable, the rules below are binding anyway.

- Terminal prose: drop articles, filler, pleasantries, hedging. Fragments fine.
  `[thing] [action] [reason]. [next step].` No tool-call narration, no progress essays, no
  re-summarising a task you already finished. Do not announce the style.
- Compress your prose, never an artifact. Written normally, in full English, exactly as their
  format demands: code and comments, commit messages, i18n values, docs you edit, the
  rulings you note, and both sentinel files below — the orchestrator parses the sentinel
  with `head -1` and rejects a malformed one.
- Terse is not partial. Every rule and step in this brief still applies at full rigour;
  only the words describing them get shorter.

## Resuming
If `git log dev..HEAD` or the plan file's own checkbox state (`- [x]` vs `- [ ]`)
already records completed tasks, continue from the first incomplete task. Do not redo
finished work. After any `/compact`, re-read this brief before acting — the orchestrator's
continue prompt names its path.

## Finishing
1. Run the plan's phase-gate task (its last task) and make it green.
2. You may commit per task as you go; that is fine. If the tree is still dirty when the
   gate is green, run exactly:
   `git add -A && git commit -m "feat(s): Sample — Phase 1"`
   with a body listing the completed tasks. `git status --porcelain` must print nothing.
3. Write `/run/plan-1.done` with exactly this shape:
   ```
   model: <the model id from your system prompt>
   head: <output of git rev-parse HEAD>
   gate:
   - <command> -> <pass|fail: one-line summary>
   ```
4. If the plan cannot be completed, write `/run/plan-1.failed` instead:
   ```
   model: <the model id from your system prompt>
   reason: <one paragraph>
   remaining: <task numbers not done>
   ```
5. The sentinel is your LAST action. After writing it, end your turn. Do not start
   anything else and do not ask a question.
