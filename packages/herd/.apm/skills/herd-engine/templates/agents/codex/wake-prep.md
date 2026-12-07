2. **Prep** — only if `ledger get .prep.status` is `pending`:
   run `{{PREP_SCRIPT}} {{ROOT}} {{WORKTREE}} $({{HERD_DIR}}/scripts/stage.sh {{RUN_DIR}} ledger get '.plans[].path' | tr '\n' ' ')`
   in the foreground and wait for it to finish (it installs and builds; minutes).
   Success → `ledger set .prep.status '"done"'`. Failure → `fail prep "<last error line>"`, step 5.
