# Security Model

## Threat model

The model can be wrong, hallucinated, or prompt-injected by repository content. The agent must not be able to destroy data outside the chosen workspace, exfiltrate host credentials, or run unbounded destructive commands without explicit user consent.

## Permission tiers

| Tier | Tools | Policy |
|---|---|---|
| `.readOnly` | `read`, `search` | Auto-approved. Path contained to workspace; `search` runs `rg` with fixed literal mode by default and bounded output. |
| `.workspaceWrite` | `write`, `edit` | Path contained to workspace; symlink escapes rejected; writes are atomic (temp + rename) and serialized per path. Setting can require approval. |
| `.shell` | `bash` | **Always requires interactive approval** showing exact command and working directory. Executes inside `sandbox-exec` profile with workspace read/write, no network (unless approved), clean environment, timeout, and process-group kill on cancel. |

## Non-negotiables

1. `PathContainment` resolves symlinks and rejects any path outside the canonical workspace root. It is the only path validator; no tool duplicates it.
2. `ProcessSandbox` generates a Seatbelt profile per invocation; `bash` never runs with the host environment (strip `AWS_*`, `SSH_AUTH_SOCK`, `DOCKER_*`, tokens, etc.; pass only `PATH`, `HOME`, `TERM`, `LANG`).
3. Shell commands are passed as arguments to `/bin/zsh -c <approved-command>` **only after the user has seen and approved the literal string**. Regex blocklists are not a security boundary; the approval + sandbox are.
4. Every tool call is logged as a structured event (tool name, arguments, tier, approval decision, duration, outcome) to a local NDJSON trace in Application Support.
5. Approval is per-invocation by default, with an optional coarse "allow workspace writes for this session" toggle. Shell approval is never remembered across turns.
6. `App Sandbox` entitlement remains `false` solely to spawn sandboxed child processes; the main app itself performs no privileged operations.

## Explicitly not in MVP

macOS App Sandbox with user-selected file entitlements (would require replacing `sandbox-exec` child spawning), MCP tool hosts, network-enabled shell mode, remote providers sending workspace content off-device.
