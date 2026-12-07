# Codex live verification

The automated tests drive a fake herdr, and every Codex fact in the design came from documentation read on 2026-12-06, so none of it has been checked against a real Codex. This checklist is how that gets checked. It needs a machine with the Codex CLI, herdr and a throwaway repo.

Fill in the run record, then fill in the result column of each table row and tick each box only when its "Pass when:" line holds.

## Run record

- Codex CLI version:
- herdr version:
- Date:
- Run by:

## Flags to confirm

Each row is something the engine assumes about Codex or herdr. Run the check, write what you saw in the result column, and note any difference from the assumption. The engine's own `[verify]` markers are in `packages/herd/.apm/skills/herd-engine/scripts/lib.sh`; run `grep -n '\[verify\]' packages/herd/.apm/skills/herd-engine/scripts/lib.sh` to see the current list, because rows here should be added or removed when it changes. Rows without a `[verify]` marker (`/exit`, session id, multi-agent, and similar) come from sections 2 and 3 of the design spec.

| What the engine assumes | How to check | Result |
| --- | --- | --- |
| `-m <model>` selects the model (`lib.sh`, codex flags; only passed when a model was requested) | Run `codex -m <model>` in a throwaway repo and look at the model the session reports | |
| `--dangerously-bypass-approvals-and-sandbox` starts a session with no approval prompts (`lib.sh`, codex flags) | Start `codex --dangerously-bypass-approvals-and-sandbox`, ask it to create a file and run a shell command, and confirm nothing asks for approval | |
| `resume <session id>` as the first arguments restarts a session, and `-m` plus the bypass flag may follow it (`lib.sh`, resume vector) | Note a session id, exit, then run `codex resume <id> -m <model> --dangerously-bypass-approvals-and-sandbox` and confirm the earlier conversation is back | |
| `herdr agent get <name>` returns a session id for a Codex agent (`agent_session.value`) | Start a Codex agent with `herdr agent start --kind codex`, then run `herdr agent get <name>` and read `agent_session.value`. If it is empty the engine falls back to a fresh session on restart, so record that too | |
| `/exit` ends the session | Type `/exit` in a Codex session and confirm the process ends and the pane returns to the shell (the docs also list `/quit`) | |
| `herdr agent prompt --wait` reports a timeout with the same `"code":"timeout"` error that `herdr agent wait` does (`lib.sh`, `herd_wait_timed_out`; the `wait` form was observed on 2026-12-06, the `prompt --wait` form was not) | Run `herdr agent prompt <name> "<text>" --wait` with a short timeout against a busy Codex agent and read stderr for `"code":"timeout"` | |
| A tool call that outlasts the orchestrator's shell-call timeout cuts the wait short: the engine waits in five-minute foreground stretches (`HERD_CODEX_WAIT_MS=300000`), so the orchestrator's own shell call must be allowed to run longer than 300000 ms | In a Codex session, run a foreground command that sleeps for 6 minutes and see whether Codex stops it early. Record the longest it allowed | |
| The longest command Codex will run in the foreground: the engine assumes at least 5 minutes, and several minutes more for a prep script | Run foreground commands that sleep for 5, 10 and 15 minutes and record where Codex gives up. If it cannot run a prep that long, `launch.sh` has to run prep itself on Codex runs | |
| Multi-agent support is on by default, or it needs `[features] multi_agent = true` in `~/.codex/config.toml` | In a Codex session with no config change, ask it to dispatch a subagent. If that fails, add the feature flag and try again | |
| `.agents/skills/herd-engine/scripts/launch.sh --agent codex --dry-run <plan.md>` runs from the repo root, both typed in a terminal and when Codex is asked to run it with approvals off | Run it by hand, then ask a Codex session started with the bypass flag to run the same command, and compare the output | |
| A Codex session can be asked to use a skill whose frontmatter says `disable-model-invocation: true` (information only: the documented Codex entry point is the launcher script run directly, which does not depend on this) | If the engine skills carry that frontmatter, ask a Codex session to use one by name and record whether it does | |
| APM deploys `agents/openai.yaml` with each engine skill for the Codex target, and Codex does not invoke the skill implicitly | After `apm install --target codex`, confirm `.agents/skills/herd-engine/agents/openai.yaml` exists, then give Codex a task the skill description matches without naming the skill and record whether it loads it | |

## Checklist

Tick a box only after the "Pass when:" line is true. Use the plain bullets for what to observe and write down; they are not separate boxes.

- [ ] 1. Every row of the flags table is filled in.
  - Pass when: no result cell is blank, and each row says either that it matched the assumption or what Codex did instead. Anything that did not match has an issue open and the engine or README is changed to fit.
- [ ] 2. `herdr agent start --kind codex` with the engine's argument vector reaches a ready session, and a restart resumes it.
  - Pass when: the agent reaches a ready state without anyone typing into it, and after the engine's restart path runs, the new session is the same conversation (or, if no session id was available, a fresh session as documented).
- [ ] 3. A one-plan herd run with `--agent codex` reaches `done`: the worker commits in the worktree, audit and review write sentinels, `git push` from the worktree fails.
  - Pass when: the run's state reaches `done`, the worktree has the worker's commits, both sentinel files exist, and `git push` from inside the worktree is refused.
  - Observe: after the run, `extensions.worktreeConfig=true` is still set in the shared repo config (the README says it stays). Record it; do not treat it as a failure.
  - Observe: with a `pushInsteadOf` rewrite configured for the remote, run `git push` from the worktree and confirm that a `pushInsteadOf` rewrite does not let a push out of the worktree. The engine does not inspect it; one scratch test suggested it stays blocked. Record the result; this is unverified.
- [ ] 4. A committed `.codex/rules` file stops a forbidden command with approvals off, or it does not and the README's sentence about rules is changed to say so.
  - Pass when: with a committed `.codex/rules/*.rules` file forbidding a command and the bypass flag on, Codex refuses that command; or it runs the command, and the README is changed to say that rules are not enforced under the bypass flag.
  - Observe: the launch gate reads the committed `.codex/rules/*.rules` files and requires a `forbidden` `prefix_rule` for each `Bash(...)` entry of `disallowedTools` that can be written as a command prefix. It is a text match on the words in `pattern=[...]`, not a parse. Confirm that the rule syntax the gate accepts (and the one it prints for you to add) is what Codex really loads, and that a file that only looks right to the gate is not silently ignored by Codex.
- [ ] 5. The orchestrator recovers a stuck Codex worker, and the provisional screen table in the orchestrator template and the engine skill is completed from what was seen.
  - Pass when: a worker made to stall is detected and recovered by the orchestrator, and each row of the provisional screen table now describes a screen actually observed on Codex.
- [ ] 6. A Codex orchestrator holds a foreground wait for a full stretch, sees the timeout result, and re-issues it; a prep of several minutes completes.
  - Pass when: the orchestrator's wait runs the full 300000 ms stretch without Codex cutting it off, the timeout result is read as a timeout and not as a failure, the wait is re-issued without re-sending the prompt, and a prep script that takes several minutes finishes.
- [ ] 7. `linear-loop --map-only … --agent codex` reads Linear and prints the units.
  - Pass when: the command exits cleanly and prints the units for a real Linear project, using the Linear access Codex has on that machine.

## When all seven pass

Replace the README sentence `The Codex path is unverified: it has not been run on a real Codex CLI.` with a statement of the Codex version and date it was verified on, update the assertion in `tests/test-readme.sh` that pins the old sentence, and remove the word "provisional" from the screen table in the orchestrator template and the engine skill. If an item fails, open an issue and leave the README as it is.
