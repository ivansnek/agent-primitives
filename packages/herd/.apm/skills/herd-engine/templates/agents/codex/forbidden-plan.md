5. Never run `git push`, a database reset, or a database migration. Nothing in this session
   blocks these commands, so keeping this rule is up to you. A migration a task writes is a
   file only; the user applies it. This repo also forbids:
{{DENY_LIST}}
