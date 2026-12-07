# agent-primitives

[APM](https://github.com/microsoft/apm) packages for Claude Code, with optional and so far unverified support for the OpenAI Codex CLI: a plan-execution engine, a
Linear-to-branch loop built on it, and a skill pack for pnpm + Turbo full-stack monorepos.

| Package | What it is |
|---|---|
| `packages/herd` | Generic plan-execution engine. `/execute-plans` runs [superpowers](https://github.com/obra/superpowers) plans in herdr-managed agent sessions (Claude Code by default), with security-audit and code-review stages. Contains no repo-specific knowledge; a repo adapts it through `.claude/herd.config.json`. |
| `packages/linear-loop` | Built on `herd`. `/linear-loop` takes Linear issues and epics, one at a time in dependency order, from ticket to a reviewed local branch: brainstorm answered by advisor agents, spec, plan, herd execution. It asks you only when nobody else can decide, and never merges or pushes. |
| `packages/turbo-fullstack` | Skills for a pnpm + Turbo monorepo with a NestJS API, Next.js web apps, an Expo mobile app and Supabase (API endpoints, backend patterns, web and mobile patterns, offline PWA, shared feature modules, i18n, frontend performance, on-demand code review), plus `herd-preset/`: an example herd config, worktree prep script and review standards for that stack. |

## Requirements

- [Claude Code](https://docs.claude.com/en/docs/claude-code) or, with `--agent codex`, the OpenAI Codex CLI (see [Running on Codex](#running-on-codex)); and [APM](https://github.com/microsoft/apm)
- For `herd`: `herdr`, `git`, `jq`, bash 4.4 or newer (macOS ships 3.2 at `/bin/bash`: `brew install bash`), and plans written with the superpowers `writing-plans` skill
- For `linear-loop`: everything `herd` needs, the `herd` package (0.8.0 or newer), Linear tools available to the agent CLI, and the superpowers `brainstorming` skill. Its briefs also ask for the `caveman` skill, and carry the output rules for when it is missing

## Install

Add the packages you want to your repo's `apm.yml`. `herd` works on its own; `linear-loop`, and `turbo-fullstack`'s `execute-code-review` skill and `herd-preset/`, build on `herd`, so install it with them:

```yaml
dependencies:
  apm:
    - git: https://github.com/ivansnek/agent-primitives.git
      path: packages/herd
      ref: main
    - git: https://github.com/ivansnek/agent-primitives.git
      path: packages/turbo-fullstack
      ref: main
    - git: https://github.com/ivansnek/agent-primitives.git
      path: packages/linear-loop
      ref: main
```

Then run `apm install`. If the repo has both `.claude/` and `.codex/` directories (an earlier `--target codex` install leaves an empty `.codex/`), plain `apm install` refuses ("Multiple harnesses detected") and deploys nothing; run `apm install --target claude,codex`. Skills and prompts deploy into `.claude/`. For Codex run `apm install --target codex`: skills deploy into `.agents/skills/`, and the `/execute-plans` and `/linear-loop` prompts are not deployed (APM has no Codex location for them). Each package's folder (including
`herd-preset/`) lands under `apm_modules/ivansnek/agent-primitives/packages/`.

## Configure herd

1. Copy the preset: `cp apm_modules/ivansnek/agent-primitives/packages/turbo-fullstack/herd-preset/herd.config.json .claude/herd.config.json`
2. Adjust it: `defaultBase`, `testCommand`, `disallowedTools`. Every key is optional; the full
   list is in the `herd-engine` skill (`.claude/skills/herd-engine/SKILL.md` → "Repo profile"). On Codex, `disallowedTools` needs a committed `.codex/rules` file; see [Running on Codex](#running-on-codex).
3. Add `.claude/herd-runs` and `.claude/worktrees` (or your `runsDir` and `worktreeDir`) to
   `.gitignore`; otherwise `git add -A` in the main checkout stages the run worktrees.

The preset's `prepScript` installs with `pnpm install --frozen-lockfile` and builds the workspace
packages matching `HERD_PREP_BUILD_FILTER` (default `./packages/*`). Point `prepScript` and
`reviewStandards` at your own files to customize them.

Optional: `planStyle` appends an output style to every plan worker's system prompt, e.g.

```json
"planStyle": "Output style: terse. Drop filler and progress narration; code, commit messages and sentinel files keep their exact required shape."
```

## Configure linear-loop

1. Optionally add `.claude/linear-loop.config.json`. Every key is optional; `version` is required
   when the file exists:

   ```json
   {"version": 1, "adrDir": "docs/adr", "linearWrites": "status", "advisorMaxRevisions": 2}
   ```

   | Key | Default | Meaning |
   |---|---|---|
   | `adrDir` | `docs/adr` | The ADR folder: where architecture decisions are written and read. Relative, inside the repo. |
   | `runsDir` | `.claude/loop-runs` | Where run state is written. |
   | `statusStarted` | none (first status of type `started`) | Linear status set when a unit starts. |
   | `statusReview` | none (`In Review`, if the team has it) | Linear status set when a unit's branch is ready. |
   | `linearWrites` | `"status"` | `"none"`, `"comments"`, or `"status"` (comments and status). Sub-issues of a split you approve are created either way. |
   | `advisorMaxRevisions` | `2` | Spec revise rounds before you are asked. |

2. Add `.claude/loop-runs` (or your `runsDir`), `.claude/herd-runs` and `.claude/worktrees` to
   `.gitignore`.
3. ADRs go to `adrDir` (default `docs/adr`), following the format of the ones already there. An
   empty or missing folder starts with a short default format.
4. Remote Control: the orchestrator session appears in claude.ai/code and the Claude mobile app under the run's slug.
   Answer its questions there or in the terminal.

Specs, plans, worktrees and herd run state use fixed paths (`docs/superpowers/specs`,
`docs/superpowers/plans`, `.claude/worktrees`, `.claude/herd-runs`); herd's `specDirs`,
`planDirs` and `worktreeDir` keys do not move them. Details are in the `linear-loop-engine`
skill (`.claude/skills/linear-loop-engine/SKILL.md`).

## Run

With the herdr server running, preview the dependency map first:

```
/linear-loop --map-only ENG-1 ENG-7
```

The orchestrator reads the issues, prints the ordered units and stops. Check the list, exit that
session (`herdr agent prompt eng-1-loop-loop /exit`), then run it:

```
/linear-loop --resume eng-1-loop
```

**Trust.** The loop orchestrator and its brainstormer sessions run with permissions bypassed,
and they read Linear ticket and comment text. Nothing sandboxes that text:
run it only on issues from authors you trust.

Without `--map-only` the run starts right after mapping. `--resume <slug>` also recovers an
interrupted run, as long as the run's herdr workspace still exists. Finished branches are local
and stacked, each on the one before it; you merge them.

## Running on Codex

The Codex path is unverified: it has not been run on a real Codex CLI. The automated tests drive a fake herdr, so they cannot show that Codex behaves the way the engine expects. The checklist in [`docs/codex-verification.md`](docs/codex-verification.md) is what turns "unverified" into "verified". Please do not treat anything below as a promise that it works.

**Install and launch.** Run `apm install --target codex`. There is no slash command on Codex. Run the launcher script directly from the repo root, in a terminal or by giving Codex the command, with the same arguments as on Claude Code plus `--agent codex`:

```
.agents/skills/herd-engine/scripts/launch.sh --agent codex docs/superpowers/plans/x.md
.agents/skills/linear-loop-engine/scripts/launch.sh --agent codex ENG-1 ENG-7
```

To resume, run the same script with `--resume <slug>`. This does not rely on Codex invoking a skill; each engine skill's "Launching" section explains the same command.

**The flag.** `--agent claude|codex` defaults to `claude`, even when you launch from a Codex session. It is pinned at launch, so `--resume` takes no `--agent`. A run uses one agent CLI throughout: the orchestrator and every worker are Codex sessions.

**Models.** There are no defaults on Codex. Without a `--*-model` flag, a role runs on whatever your Codex config selects, shown as `codex default` in reports. A model flag takes a Codex model id. There is no model-mismatch gate on Codex.

**Prerequisites.** superpowers installed for Codex. Codex multi-agent support enabled, for `--execution subagent`, audit slices and linear-loop advisors. For `linear-loop`, a Linear MCP server configured in Codex (`codex mcp add ...`).

**What is weaker or different than on Claude Code.**

- Sessions run with Codex approvals and sandbox both off, the same trust level as `permissions bypassed` on Claude Code. The **Trust** paragraph above applies unchanged.
- `git push` is blocked in a run's worktree by a worktree-scoped push URL, and the block is never lifted: push the finished branch from the main checkout. The block sets `extensions.worktreeConfig=true` in the repo's shared git config, and that setting stays after the run. It covers run worktrees only, and it only sets `remote.<name>.pushurl`: an explicit `git push <url>` is not blocked. The engine sets and checks only `remote.<name>.pushurl` and does not inspect `pushInsteadOf` rewrites, so do not rely on the block for a remote that uses one. If the shared config already has a `pushurl` for a remote, the launch refuses rather than leave that remote open.
- A repo with `disallowedTools` in `.claude/herd.config.json`: the launch refuses unless the `*.rules` files under `.codex/rules/` committed on the run's base branch (an uncommitted file never reaches the run's worktree) hold a `forbidden` `prefix_rule` for every entry that can be written as a command prefix (`Bash(words)` or `Bash(words:*)`). It names each uncovered entry and prints the `prefix_rule` line to add. Entries that are not Bash prefixes are not required; they are named in the launch log whether it passes or refuses. Only files directly in `.codex/rules/` count. The check is a text match on the words in each rule's `pattern=[...]`, not a parse of the rules language, and a rule that is present may still not be enforced. Whether Codex enforces rules with approvals off is one of the unverified items. The `turbo-fullstack` preset has `disallowedTools`, so a Codex user of the preset must commit a rules file first.
- `linear-loop`: no Remote Control on Codex; answer the orchestrator in its terminal. The brainstormer's "no git writes" rule is checked in the design worktree only (a moved HEAD, staged files or a missing baseline fail the unit, whether the brainstormer reported done, reported failure or is still running). A git write or push by a Codex brainstormer from the main checkout is neither denied nor detected, except that a changed stash list there prints a warning; otherwise the brief's rule is the only guard.
- Orchestrators wait in the foreground in 5-minute stretches instead of being woken in the background.
- On Codex the `linear-loop` orchestrator is told to resume through `scripts/launch.sh --resume <slug>`, not the Claude slash commands (`/linear-loop --resume`, `/execute-plans --resume`). It still types `/exit` to close a session, as the herd scripts do, and whether Codex accepts `/exit` is one of the unverified items.

**Paths.** Config and run state stay under `.claude/` on Codex too (`.claude/herd.config.json`, `.claude/herd-runs`, `.claude/worktrees`, `.claude/loop-runs`), and the `.gitignore` advice above applies unchanged.

## Your layout wins

The `turbo-fullstack` skills write paths the conventional Turbo way (`apps/api`, `apps/web`,
`apps/mobile`, `packages/shared`, `packages/i18n`, …), package names as `@<scope>/…`, and name
helpers as examples. If your repo differs — say your web app is `apps/admin`, or a rule does
not apply — state it in `CLAUDE.md` / `AGENTS.md`; the skills defer to it.

If your repo already has a local skill with the same name as one of these, keep one of the two.

## Development

```bash
bash tests/run.sh            # repo tests + the herd and linear-loop engine suites
scripts/check-generic.sh     # tracked files carry no repo-specific leaks
```

## License

MIT
