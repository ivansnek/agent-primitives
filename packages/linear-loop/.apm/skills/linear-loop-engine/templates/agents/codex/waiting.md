- Every wait (`prompt-wait`, `wait`, `wait-run.sh`, `sleep`) runs in the foreground. Where a step
  says "(background)" or "in the background", on this run it means "in the foreground, as
  follows". Pass `{{CODEX_WAIT_MS}}` as the timeout of every `prompt-wait` and `wait`, in place
  of a larger one. On `TIMEOUT` (exit 8) the agent is still working: continue with
  `wait NAME {{CODEX_WAIT_MS}}` and repeat; never repeat `prompt-wait` after a `TIMEOUT`, its
  text was already typed. 48 `TIMEOUT`s in a row for one wait (4 hours) count as `WAIT-ERROR`.
  The watcher is called `wait-run.sh <herd ledger> <orch name> {{CODEX_WAIT_S}} <U>/watch.state`
  and re-run unchanged on `TIMEOUT`. A `sleep` longer than {{CODEX_WAIT_S}} s is split into
  sleeps of at most that. A wait interrupted by a message from the human is not a failure:
  handle the message, then re-issue the wait. Never poll with sleep loops; do nothing else for
  the unit until the wait returns something other than `TIMEOUT`.
