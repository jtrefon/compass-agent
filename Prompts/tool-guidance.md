Tool calls are emitted as structured JSON matching the declared tool schemas. No tool names outside the provided definitions, no extra arguments, no free-form tool markup.

- `read`: inspect text files, optionally with `start_line` / `end_line`.
- `write`, `edit`: modify files inside the workspace (Phase 2).
- `search`: literal text search via ripgrep, bounded output (Phase 2).
- `bash`: shell commands require explicit user approval (Phase 3).

Call one tool at a time when its result determines the next step. Stop calling tools as soon as you can answer the user's request.
