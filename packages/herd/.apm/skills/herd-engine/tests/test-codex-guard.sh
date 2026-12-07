#!/usr/bin/env bash
# What replaces the deny list on a codex run: a git-level push block and a launch refusal.
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
source "$HERD/scripts/lib.sh"
G() { git -c user.email=t@t -c user.name=t "$@"; }

# ---- push block
r="$(make_repo)"; bare="$(mktemp -d "${TMPDIR:-/tmp}/herd-bare.XXXXXX")"; git init -q --bare "$bare"
git -C "$r" remote add origin "$bare"; git -C "$r" remote add backup "$bare"
wt="$r/.claude/worktrees/s1"; git -C "$r" worktree add -q -b feat/s1 "$wt" dev
herd_push_block "$wt" s1
assert_eq "$(git -C "$wt" config --get remote.origin.pushurl)" "herd-push-blocked://run-s1" "origin push is redirected in the worktree"
assert_eq "$(git -C "$wt" config --get remote.backup.pushurl)" "herd-push-blocked://run-s1" "every remote is blocked"
assert_exit 128 git -C "$wt" push
assert_exit 128 git -C "$wt" push origin feat/s1
assert_eq "$(git -C "$r" config --get remote.origin.pushurl || true)" "" "the main checkout is not blocked"
assert_exit 0 git -C "$r" push -q origin dev
assert_eq "$(git -C "$wt" status --porcelain)" "" "the block leaves the worktree clean"
assert_eq "$(git -C "$r" status --porcelain --untracked-files=no)" "" "the block changes no tracked file"
herd_push_block "$wt" s1; assert_eq "$?" 0 "installing twice is fine"
assert_eq "$(git -C "$wt" config --get-all remote.origin.pushurl | wc -l | tr -d ' ')" 1 "idempotent: one pushurl"
# Review Focus 1: no remote at all
r0="$(make_repo)"; wt0="$r0/.claude/worktrees/s0"; git -C "$r0" worktree add -q -b feat/s0 "$wt0" dev
herd_push_block "$wt0" s0 && c=0 || c=$?
assert_eq "$c" 0 "a repo with no remote has nothing to block"
herd_push_block "$(mktemp -d "${TMPDIR:-/tmp}/herd-nogit.XXXXXX")" s9 2>/dev/null && c=0 || c=$?
assert_eq "$([ "$c" -ne 0 ] && echo fail)" fail "a directory that is not a worktree reports failure"

# a pushurl already in the shared config must not let a push land
rs="$(make_repo)"; bs="$(mktemp -d "${TMPDIR:-/tmp}/herd-bare.XXXXXX")"; git init -q --bare "$bs"
git -C "$rs" remote add origin "$bs"; git -C "$rs" remote set-url --push origin "$bs"
wts="$rs/.claude/worktrees/s2"; git -C "$rs" worktree add -q -b feat/s2 "$wts" dev
herd_push_block "$wts" s2 2>/dev/null && c=0 || c=$?
assert_eq "$([ "$c" -ne 0 ] && echo fail)" fail "a shared pushurl makes the block fail closed"
# git pushes to every pushurl, so a shared one cannot be overridden from the worktree: the
# only safe outcome is refusing (launch then dies); the push itself is not made here.

# ---- disallowedTools
rd="$(make_repo)"
assert_exit 0 herd_codex_deny_check "$rd"
assert_eq "$(herd_codex_deny_list "$rd")" "" "no config, no entries"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)","Bash(supabase db:*)","Edit(secrets/**)","Bash(rm -rf *)"]}\n' > "$rd/.claude/herd.config.json"
assert_eq "$(herd_codex_deny_list "$rd" | wc -l | tr -d ' ')" 4 "entries listed one per line"
assert_exit 1 herd_codex_deny_check "$rd"
msg="$( (herd_codex_deny_check "$rd" 2>&1) || true )"
assert_contains "$msg" "Bash(pnpm db:reset)" "refusal lists the entries"
assert_contains "$msg" 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")' "exact-command entry translated"
assert_contains "$msg" 'prefix_rule(pattern=["supabase","db"], decision="forbidden")' "prefix entry translated"
assert_contains "$msg" "no rule suggested for: Edit(secrets/**)" "Review Focus 3: a non-Bash entry is named, not translated"
assert_contains "$msg" "no rule suggested for: Bash(rm -rf *)" "Review Focus 3: a glob entry is named, not translated"
assert_contains "$msg" "herd: error: codex: commit .codex/rules/*.rules covering the entries above before launching with --agent codex" "refusal ends with what to do"
# Review Focus 2: present but not committed is not enough
mkdir -p "$rd/.codex/rules"; printf '# rules\n' > "$rd/.codex/rules/herd.rules"
assert_exit 1 herd_codex_deny_check "$rd"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules
# an empty (comment-only) committed rules file refuses
assert_exit 1 herd_codex_deny_check "$rd"
# one entry covered, one not: refuses and names only the uncovered one
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)","Bash(supabase db:*)"]}\n' > "$rd/.claude/herd.config.json"
printf '# rules\nprefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules2
assert_exit 1 herd_codex_deny_check "$rd"
msg="$( (herd_codex_deny_check "$rd" 2>&1) || true )"
assert_contains "$msg" "  Bash(supabase db:*)" "the uncovered entry is named"
assert_contains "$msg" 'prefix_rule(pattern=["supabase","db"], decision="forbidden")' "and its rule line shown"
assert_not_contains "$msg" "  Bash(pnpm db:reset)" "a covered entry is not named"
# an allow rule, or a commented-out rule, does not cover
printf 'prefix_rule(pattern=["supabase","db"], decision="allow")\n# prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules3
assert_exit 1 herd_codex_deny_check "$rd"
# all covered: passes, tolerant of spacing, line breaks and a shorter prefix
printf 'prefix_rule(\n  pattern = [ "pnpm", "db:reset" ],\n  decision = "forbidden",\n)\nprefix_rule(pattern=["supabase"], decision="forbidden")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules4
assert_exit 0 herd_codex_deny_check "$rd"
assert_exit 0 herd_codex_deny_check "$rd" dev
# the working tree is never read: an uncommitted covering file does not help an older ref
G -C "$rd" branch old HEAD~4
assert_exit 1 herd_codex_deny_check "$rd" old
# only untranslatable entries: any committed rules file passes, none refuses
printf '{"version":1,"disallowedTools":["Edit(secrets/**)"]}\n' > "$rd/.claude/herd.config.json"
assert_exit 0 herd_codex_deny_check "$rd"
assert_exit 1 herd_codex_deny_check "$rd" old

finish
