---
ID: SPEC-028
Title: Sensitive data guard and zero-network local mode
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-006, ADR-007
---

# SPEC-028 — Sensitive data guard and zero-network local mode

## Context

Public testing of local coding agents found three recurring privacy failures: agents made outbound network calls by default even with local engines; one sent the user's prompt to a vendor cloud when local setup failed; and a `.env` guard on the file-read tool was trivially bypassed by `cat .env` through the shell tool because the guard existed per tool instead of per policy. Compass Agent must make these impossible by construction.

## Behavior

### SPEC-028-AC1 — Sensitive-file policy is enforced consistently across all tools

**Given** a path that matches the sensitive policy (credential dotfiles such as `.env*`, private keys, keychains, cloud CLI credential directories, browser profile stores)  
**When** any tool attempts to read, search, edit, or reference it — including `read`, `search`, `write`, `edit`, and shell commands (`bash`, including `cat`/`grep` redirection)  
**Then** the access is denied unless the user grants a one-time approval, and the denial is identical in kind regardless of which tool was used.

**Verified-By:** test

### SPEC-028-AC2 — Sandbox confinement cannot be bypassed by the shell

**Given** an approved shell command  
**When** it runs inside the generated Seatbelt profile  
**Then** it cannot read files outside the workspace and required system/toolchain paths, cannot reach the network unless explicitly approved for that invocation, and the profile's deny rules cover sensitive locations even inside the workspace.

**Verified-By:** test

### SPEC-028-AC3 — Zero outbound network with the local provider

**Given** the local provider selected and telemetry disabled  
**When** the app launches and completes a full multi-turn tool session  
**Then** no outbound network connection is attempted, verified by a network-denied test harness; model files already cached load fully offline.

**Verified-By:** test

### SPEC-028-AC4 — No silent cloud fallback

**Given** a local model that fails to load, is missing, or errors during generation  
**When** the failure occurs  
**Then** the user sees an actionable local error and the prompt is never sent to any remote endpoint unless the conversation was explicitly configured for a remote provider.

**Verified-By:** test

### SPEC-028-AC5 — No leftover background processes

**Given** any tool execution or app termination  
**When** the command or session ends  
**Then** no child processes or helper daemons remain running, verified by a process-table assertion after each test.

**Verified-By:** test

## Out of scope

- Enterprise DLP integration, remote secret scanning services, or cloud key rotation.
- Preventing the user from manually copying secrets out of the app.

## Notes

The sensitive policy is one pure, table-driven function consumed by `ToolExecutor`, `ProcessSandbox`, and the shell argument analyzer — never duplicated per tool. Tests for `read`, `search`, and `bash` must share one expectation table so a bypasse cannot exist in only one tool.
