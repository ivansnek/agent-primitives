      - `FAILED` → run `check-bs ID` first, then pause `recovery-cap` with all of its output: the
        text of `U/bs.failed` and, when it prints one, `FAILED git-write` with its reason (the
        brainstormer changed the design worktree's git state).
      - `NONE` (it stopped, no new message) → run `check-bs ID` first. When it prints `FAILED
        git-write`, pause `recovery-cap` with its output (the line and the reason). Otherwise →
        Recovery table.
