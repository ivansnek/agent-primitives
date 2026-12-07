           so exit its orchestrator first (`herdr agent prompt <uslug>-orch /exit`), then run
           herd's launcher from the repo root: `scripts/launch.sh --resume <uslug>` in the
           `herd-engine` skill directory next to `{{LOOP_DIR}}`. Options: continue (after the fix;
           `exec-resume` exits that orchestrator itself) or skip.
