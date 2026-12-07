#!/usr/bin/env bash
# A Claude run's rendered files are byte-identical to the goldens captured before agent blocks existed.
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
source "$TESTS_DIR/render-fixtures.sh"
export HERD_AGENT=claude          # the environment must not pick the agent for this test
tmp="$(mktemp)"
for name in "${FX_NAMES[@]}"; do
  golden="$TESTS_DIR/golden/claude/$name.md"
  assert_file "$golden" "golden exists: $name"
  fx_render "$name" > "$tmp"
  if cmp -s "$tmp" "$golden"; then pass; else fail "claude rendering of $name differs from golden: $(diff "$golden" "$tmp" | head -5)"; fi
done
assert_eq "${#FX_NAMES[@]}" 7 "seven goldens"
finish
