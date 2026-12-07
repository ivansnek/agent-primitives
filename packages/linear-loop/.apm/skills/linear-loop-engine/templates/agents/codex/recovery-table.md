This table is provisional for this agent CLI: it has not been checked against its screen.

| screen shows | counter | action | cap → ↓ |
|---|---|---|---|
| Running subagents listed (the skill's builder check), no error, no question | `subagents` | `wait AGENT T`, then b | 20 → `other` |
| `Context limit reached`, `context window`, `Prompt is too long`, `Conversation too long` | `context` | `prompt-wait AGENT "/compact" 600000`, then `prompt-wait AGENT "Re-read the brief at B and continue. Your history is in U/outbox and U/inbox." T` | 2 → restart |
| `error`, `rate limit`, `overloaded`, `timed out` | `api_error` | Bash `sleep` 60 → 300 → 900 → 1800 s (attempt 1..4, then 1800), then `prompt-wait AGENT "Retry the last step and continue the brief at B." T` | 5 → restart |
| Text addressed to you on screen (a question, a design, a request for approval) with no new outbox file | `question` | `prompt-wait AGENT "Write your message to the outbox as the brief says, then stop." T` | 3 → pause `recovery-cap` |
| Agent gone: `GONE`, or a shell prompt is visible | `gone` | restart, then `prompt-wait AGENT "Continue the brief at B. Your history is in U/outbox and U/inbox." T` | 2 → pause `recovery-cap` |
| `prompt-wait` printed `STALLED` | `stalled` | `keys AGENT esc`; then `wait AGENT T`, then b. After `/compact`, `STALLED` is expected | 3 → `unfinished` |
| `WAIT-ERROR` (timeout or herdr error) | `wait_error` | `wait AGENT T` once, then b | 1 → `unfinished` |
| It stopped: nothing addressed to you, no new outbox file, no sentinel | `unfinished` | `prompt-wait AGENT "You stopped without an outbox message or a sentinel. Continue the brief at B: write your next message to the outbox, or the sentinel, then stop." T` | 2 → pause `recovery-cap` |
| Anything else | `other` | `prompt-wait AGENT "Continue the brief at B." T` | 2 → pause `recovery-cap` |

Every `prompt-wait` and `wait` above runs in the foreground (see Rules) and is followed by b.
**restart** = `restart ID`: exits the old session if alive, starts a new one in the same pane,
resuming its session when one is recorded (a fresh session if that fails), same model and flags,
brief re-rendered. It prints `RESTART-LIMIT` after 2 restarts per unit → pause `recovery-cap`.
Never restart a unit after `finish-agent`.
