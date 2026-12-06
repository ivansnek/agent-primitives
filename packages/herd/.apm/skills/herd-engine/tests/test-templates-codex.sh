#!/usr/bin/env bash
# Agent blocks in render.sh, and the block/fragment parity of the herd templates.
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
source "$TESTS_DIR/render-fixtures.sh"
# --- agent blocks; $d stands in for any template directory, the loop's included
R="$HERD/scripts/render.sh"; d="$(mktemp -d)"; mkdir -p "$d/agents/codex"
printf 'top {{K}}\n<!-- agent:one-two -->\n  c1 {{K}}\n  c2\n<!-- /agent:one-two -->\nmid\n<!-- agent:tail -->\nlast\n<!-- /agent:tail -->\n' > "$d/t.tmpl.md"
printf 'top {{K}}\n  c1 {{K}}\n  c2\nmid\nlast\n' > "$d/plain.tmpl.md"
printf '  x1 {{K}} & more\n' > "$d/agents/codex/one-two.md"; printf 'codex last' > "$d/agents/codex/tail.md"   # no final newline
env -u HERD_AGENT "$R" "$d/t.tmpl.md" K=v > "$d/out.claude"; "$R" "$d/plain.tmpl.md" K=v > "$d/out.plain"
cmp -s "$d/out.claude" "$d/out.plain" && pass || fail "claude: markers removed, body kept, byte-identical to the unmarked template"
HERD_AGENT=codex "$R" "$d/t.tmpl.md" K=v > "$d/out.codex"; printf 'top v\n  x1 v & more\nmid\ncodex last\n' > "$d/want.codex"
cmp -s "$d/out.codex" "$d/want.codex" && pass || fail "codex: blocks replaced by fragments, keys substituted, & literal, one newline after a fragment"
HERD_AGENT=codex "$R" "$d/plain.tmpl.md" K=v > "$d/out.plain.codex"
cmp -s "$d/out.plain.codex" "$d/out.plain" && pass || fail "a template without blocks renders the same for every agent"
printf 'a\n<!-- agent:one-two -->\nb\n<!-- /agent:one-two -->\n<!-- agent:one-two -->\nc\n<!-- /agent:one-two -->\n' > "$d/twice.tmpl.md"
assert_eq "$(HERD_AGENT=codex "$R" "$d/twice.tmpl.md" K=v)" "$(printf 'a\n  x1 v & more\n  x1 v & more')" "one name may be used by several blocks"
printf 'a {{K}}\n<!-- agent:k -->\nb\n<!-- /agent:k -->\n' > "$d/val.tmpl.md"
assert_contains "$("$R" "$d/val.tmpl.md" K='<!-- agent:x -->')" "a <!-- agent:x -->" "a marker inside a value is plain text"
# the four error cases
printf 'a\n<!-- agent:nofile -->\nb\n<!-- /agent:nofile -->\n' > "$d/e1.tmpl.md"
printf 'a\n<!-- agent:tail -->\nb\n' > "$d/e2.tmpl.md"
printf '<!-- agent:tail -->\n<!-- agent:one-two -->\nb\n<!-- /agent:one-two -->\n<!-- /agent:tail -->\n' > "$d/e3.tmpl.md"
printf 'a\n<!-- /agent:tail -->\n' > "$d/e4.tmpl.md"
assert_exit 2 env HERD_AGENT=codex "$R" "$d/e1.tmpl.md"
assert_exit 0 env HERD_AGENT=claude "$R" "$d/e1.tmpl.md"
for e in e2 e3 e4; do for a in claude codex; do assert_exit 2 env HERD_AGENT="$a" "$R" "$d/$e.tmpl.md"; done; done
assert_contains "$(HERD_AGENT=codex "$R" "$d/e1.tmpl.md" 2>&1 || true)" "nofile" "the error names the block"
# --- every block used by the herd templates has a Codex fragment, and nothing else is there
used="$(grep -ohE '^<!-- agent:[a-z][a-z0-9-]* -->$' "$HERD"/templates/*.tmpl.md | sed -E 's/^<!-- agent:(.*) -->$/\1/' | sort -u | tr '\n' ' ' || true)"
have="$({ cd "$HERD/templates/agents/codex" 2>/dev/null && ls | sed 's/\.md$//' | sort | tr '\n' ' '; } || true)"
assert_eq "$have" "$used" "templates/agents/codex holds exactly one fragment per block name"
finish
