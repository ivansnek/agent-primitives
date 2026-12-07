      - `spawn-plan N` → prints the brief path. The plan worker's model is fixed by how its
        session was started; there is no screen check to make.
      - `prompt-wait {{SLUG}}-plan-N "Read <brief path> and follow it exactly." 14400000`.
        Do nothing else until it returns.
