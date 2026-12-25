---
ID: SPEC-012
Title: Sandboxed shell tool
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-006
---

# SPEC-012 — Sandboxed shell tool

## Context

The agent needs terminal commands, but shell execution is the highest-risk capability. Every invocation requires explicit approval and executes inside a generated Seatbelt profile with a clean environment and process-group termination.

## Behavior

### SPEC-012-AC1 — Unapproved shell calls never spawn a process

**Given** a `bash` tool call and no approval handler (or a denial)  
**When** `ToolExecutor` runs  
**Then** no child process is created and an error result states the call was rejected.

**Verified-By:** test

### SPEC-012-AC2 — Approved commands run under a generated sandbox profile

**Given** an approved `bash` call with a workspace root  
**When** the process launches  
**Then** it is wrapped in `sandbox-exec` with a profile granting read/write under the workspace and denying network access by default.

**Verified-By:** test

### SPEC-012-AC3 — Host secrets are stripped from the child environment

**Given** the app environment containing tokens/SSH/Docker variables  
**When** a shell command starts  
**Then** the child receives only the allowlisted keys (`PATH`, `HOME`, `TERM`, `LANG`, `LC_ALL`, `TMPDIR`).

**Verified-By:** test

### SPEC-012-AC4 — Timeout and cancel kill the whole process group

**Given** a long-running command  
**When** the declared timeout elapses or the signal is cancelled  
**Then** the process group is terminated and an error result describes the cause; captured output is bounded.

**Verified-By:** test

### SPEC-012-AC5 — Non-zero exit returns structured failure

**Given** a command exiting non-zero  
**When** it completes  
**Then** the result is marked as an error and includes the exit code plus truncated stdout/stderr.

**Verified-By:** test

## Out of scope

- Interactive terminal emulation or persistent shells.
- Network-enabled shell mode (requires a separate spec/ADR).

## Notes

`Process()` lives only in `Sources/Tools/RunCommandTool.swift`; `ProcessSandbox.profile` already generates the Seatbelt profile and must be unit-tested here.
