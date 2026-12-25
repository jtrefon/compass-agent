---
ID: SPEC-012
Title: Sandboxed shell tool
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-006, ADR-016
---

# SPEC-012 — Sandboxed shell tool

## Context

The agent needs terminal commands, but shell execution is the highest-risk capability. Asking for approval on every trivial command causes approval fatigue (users approve 93–97% of prompts and miss most injected dangerous commands), while regex blocklists are not a security boundary. The design is **sandbox first, approval by risk**: containment comes from the OS sandbox, and prompts are reserved for invocations that cannot be safely contained or are provably destructive.

## Behavior

### SPEC-012-AC1 — Shell invocations are classified before spawn and denials never execute

**Given** a `bash` call  
**When** the executor evaluates it  
**Then** a deterministic policy classifies it as `contained` (workspace-confined, network-denied, non-destructive, no sensitive-path access) or `elevated`; `elevated` requires explicit approval, a denied call never spawns a process, and an error result states why.

**Verified-By:** test

### SPEC-012-AC2 — Every shell command runs under a workspace-confined sandbox profile

**Given** an approved or auto-allowed contained `bash` call with a workspace root  
**When** the process launches  
**Then** it runs inside `sandbox-exec` with a generated profile that allows read/write only under the workspace (plus required system/toolchain read paths), denies network by default, and denies sensitive locations per SPEC-028.

**Verified-By:** test

### SPEC-012-AC3 — Host secrets are stripped from the child environment

**Given** the app environment containing tokens, SSH agent sockets, Docker config, and cloud credentials  
**When** a shell command starts  
**Then** the child receives only the allowlisted keys (`PATH`, `HOME`, `TERM`, `LANG`, `LC_ALL`, `TMPDIR`) and no inherited secret variables.

**Verified-By:** test

### SPEC-012-AC4 — Timeout and cancel kill the whole process group

**Given** a long-running command  
**When** the declared timeout elapses or the signal is cancelled  
**Then** the process group is terminated (no orphaned children), an error result describes the cause, and captured output is bounded.

**Verified-By:** test

### SPEC-012-AC5 — Non-zero exit returns structured failure

**Given** a command exiting non-zero  
**When** it completes  
**Then** the result is marked as an error and includes the exit code plus truncated stdout/stderr.

**Verified-By:** test

## Out of scope

- Interactive terminal emulation or persistent shells.
- Network-enabled shell mode (requires a separate spec/ADR and explicit approval per invocation).
- Treating command-text blocklists as a security boundary.

## Notes

`Process()` lives only in `Sources/Tools/RunCommandTool.swift`; `ProcessSandbox.profile` generates the Seatbelt profile and is unit-tested here. The risk classifier may only *raise* requirements; containment is enforced by the sandbox regardless of classification.
