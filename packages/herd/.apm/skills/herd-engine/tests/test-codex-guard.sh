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
printf 'prefix_rule(pattern=["supabase","db"], decision="forbidden")\nprefix_rule(pattern=["pnpm","db:reset"], decision="allow")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules3a
assert_exit 1 herd_codex_deny_check "$rd"
printf 'prefix_rule(pattern=["supabase","db"], decision="forbidden")\n# prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules3b
assert_exit 1 herd_codex_deny_check "$rd"
# all covered: passes, tolerant of spacing, line breaks and a shorter prefix
printf 'prefix_rule(\n  pattern = [ "pnpm", "db:reset" ],\n  decision = "forbidden",\n)\nprefix_rule(pattern=["supabase"], decision="forbidden")\n' > "$rd/.codex/rules/herd.rules"
G -C "$rd" add .codex/rules/herd.rules; G -C "$rd" commit -q -m rules4
assert_exit 0 herd_codex_deny_check "$rd"
assert_exit 0 herd_codex_deny_check "$rd" dev
# the working tree is never read: an uncommitted covering file does not help an older ref
G -C "$rd" branch old HEAD~5
assert_exit 1 herd_codex_deny_check "$rd" old
# only untranslatable entries: any committed rules file passes, none refuses
printf '{"version":1,"disallowedTools":["Edit(secrets/**)"]}\n' > "$rd/.claude/herd.config.json"
assert_exit 0 herd_codex_deny_check "$rd"
assert_exit 1 herd_codex_deny_check "$rd" old

# ---- S1: a rule counts only when it really forbids the command
rc_="$(make_repo)"; mkdir -p "$rc_/.codex/rules"; n_=0
cov() {                                                              # commit TEXT as a rules file, read it back, test it
  printf '%s\n' "$1" > "$rc_/.codex/rules/c.rules"; n_=$((n_ + 1))
  G -C "$rc_" add -A; G -C "$rc_" commit -q -m "c$n_"
  herd_codex_rule_covers "$(herd_codex_rules_text "$rc_" HEAD)" "git,push" && echo covered || echo no
}
assert_eq "$(cov 'prefix_rule(pattern=["git","push"], decision="forbidden")')" covered "control: a plain forbidden rule covers"
assert_eq "$(cov 'prefix_rule(pattern=["git","push"], decision="allow", justification="force push is forbidden")')" no "the word in a justification is not the decision"
assert_eq "$(cov $'prefix_rule(\n  pattern=["git","push"],\n  decision = "prompt",  # allow | prompt | forbidden\n)')" no "the word in a trailing comment is not the decision"
assert_eq "$(cov 'prefix_rule(pattern=["git","push"], decision="prompt", justification="decision=\"forbidden\" later")')" no "a quoted decision text is not the decision"
assert_eq "$(cov 'my_prefix_rule(pattern=["git"], decision="forbidden")')" no "prefix_rule is anchored on its left"
assert_eq "$(cov 'prefix_rule(justification="old pattern=[git] dropped", pattern=["rm"], decision="forbidden")')" no "pattern= inside a string is not the pattern"
assert_eq "$(cov 'prefix_rule(pattern=["git,push"], decision="forbidden")')" no "an element with a comma is not two words"
assert_eq "$(cov 'prefix_rule(pattern=["gi t","push"], decision="forbidden")')" no "an element with a space is refused"
assert_eq "$(cov 'prefix_rule(pattern=["git","push",], decision="forbidden")')" covered "a trailing comma is fine"
assert_eq "$(cov $'prefix_rule(\n  pattern=["git","push"], # note\n  decision="forbidden",\n)')" covered "a trailing comment does not hide a real forbidden rule"
# only files directly in .codex/rules/ count
rn="$(make_repo)"; mkdir -p "$rn/.codex/rules/sub"
printf 'prefix_rule(pattern=["git","push"], decision="forbidden")\n' > "$rn/.codex/rules/sub/x.rules"
printf '{"version":1,"disallowedTools":["Bash(git push)"]}\n' > "$rn/.claude/herd.config.json"
G -C "$rn" add -A; G -C "$rn" commit -q -m nested
assert_exit 1 herd_codex_deny_check "$rn"
printf 'prefix_rule(pattern=["git","push"], decision="forbidden")\n' > "$rn/.codex/rules/top.rules"
G -C "$rn" add -A; G -C "$rn" commit -q -m top
assert_exit 0 herd_codex_deny_check "$rn"

# ---- S2: entries that cannot be translated are named even when the launch passes
rg="$(make_repo)"; mkdir -p "$rg/.codex/rules"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)","Bash(supabase db *)"]}\n' > "$rg/.claude/herd.config.json"
printf 'prefix_rule(pattern=["pnpm","db:reset"], decision="forbidden")\n' > "$rg/.codex/rules/herd.rules"
G -C "$rg" add -A; G -C "$rg" commit -q -m r
msg="$( (herd_codex_deny_check "$rg" 2>&1) )"; rc=$?
assert_eq "$rc" 0 "a covered translatable entry passes"
assert_contains "$msg" "Bash(supabase db *)" "a skipped entry is logged on a passing launch"
printf '{"version":1,"disallowedTools":["Bash(pnpm db:reset)"]}\n' > "$rg/.claude/herd.config.json"
msg="$( (herd_codex_deny_check "$rg" 2>&1) )"
assert_eq "$msg" "" "no skipped entries, no log"

finish
