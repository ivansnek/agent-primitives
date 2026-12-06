#!/usr/bin/env bash
# Sourced after assert.sh (uses $HERD). Fixed-argument renderings of every template.
FX_NAMES=(plan-linear plan-subagent execution-linear execution-subagent review audit orchestrator)
_fx_common=(SLUG=s N=1 TOTAL=2 PLAN_TITLE="Sample — Phase 1" WORKTREE=/wt BRANCH=feat/s BASE=dev MODEL=sonnet SENTINEL_DONE=/run/plan-1.done SENTINEL_FAILED=/run/plan-1.failed
  DENY_LIST=$'   - `Bash(pnpm db:reset)`\n   - `Bash(supabase db:*)`' PLAN_STYLE='terse & plain')
_fx_rules() { "$HERD/scripts/render.sh" "$HERD/templates/execution-$1.tmpl.md" WORKTREE=/wt BRANCH=feat/s; }
_fx_plan() { "$HERD/scripts/render.sh" "$HERD/templates/plan-brief.tmpl.md" "${_fx_common[@]}" PLAN_PATH=/wt/docs/p.md PLAN_BASENAME=p EXECUTION="$1" EXECUTION_RULES="$(_fx_rules "$1")"; }
fx_render() {
  case "$1" in
    plan-linear) _fx_plan linear ;;
    plan-subagent) _fx_plan subagent ;;
    execution-linear) _fx_rules linear ;;
    execution-subagent) _fx_rules subagent ;;
    review) "$HERD/scripts/render.sh" "$HERD/templates/review-brief.tmpl.md" "${_fx_common[@]}" RANGE=abc..HEAD STANDARDS=/herd/review-standards.md FINDINGS=/run/review-1.findings.md AUDIT_FINDINGS=/run/audit-1.findings.md VERIFY='Run `make check`.' ;;
    audit) "$HERD/scripts/render.sh" "$HERD/templates/audit-brief.tmpl.md" "${_fx_common[@]}" RANGE=abc..HEAD STANDARDS=/herd/security-standards.md FINDINGS=/run/audit-1.findings.md MAX_SLICES=3 VERIFY='Run `make check`.' ;;
    orchestrator) "$HERD/scripts/render.sh" "$HERD/templates/orchestrator.tmpl.md" SLUG=s TOTAL=2 RUN_DIR=/run HERD_DIR=/herd PREP_SCRIPT=/herd/scripts/prep-default.sh ROOT=/root WORKTREE=/wt BRANCH=feat/s BASE=dev PLAN_MODEL=claude-opus-5-5 PLAN_FAMILY=opus REVIEW_MODEL=haiku EXECUTION=subagent REVIEW_STANDARDS=/repo/review.md SECURITY_STANDARDS=/repo/security.md WAIT_MS=300000 ;;
    *) echo "fx_render: unknown name $1" >&2; return 2 ;;
  esac
}
