- Every wait runs in the foreground, in stretches of `{{WAIT_MS}}` ms. Wherever the Loop or the
  recovery table writes a timeout (`14400000`, `7200000`, `600000`, `T`), pass `{{WAIT_MS}}`
  instead and treat the written value as the stage's total budget. `prompt-wait` and `wait`
  print `TIMEOUT` (exit 8) when a stretch ends with the agent still working. That is not an
  error: continue with `wait NAME {{WAIT_MS}}`. After a `prompt-wait` printed `TIMEOUT`,
  never send the same prompt again; only `wait`. When the stretches add up to more than the
  stage's total budget, treat it as the table's `wait_error` row. Wait this way and
  never poll with sleep loops. The prep script runs in the foreground too.
