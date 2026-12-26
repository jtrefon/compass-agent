---
ID: SPEC-032
Title: Local trace wiring for agent lifecycle events
Status: draft
Owner: "@jack"
Created: 2026-12-26
Verified: TBD
Target-Version: 0.3.0
Priority: P2
ADRs: ADR-014
---

# SPEC-032 — Local trace wiring for agent lifecycle events

## Context

`Diagnostics` writes an append-only NDJSON trace in Application Support, but nothing calls it: the agent loop, tool executor, and approval controller run silently, so "what happened in that run?" cannot be answered from disk. SPEC-017 covers the viewer and redacted export; SPEC-024 covers opt-in remote telemetry (0.7.0). This spec wires the recording call sites and fixes the event schema, local-only.

## Behavior

### SPEC-032-AC1 — Run lifecycle events are recorded

**Given** a completed, cancelled, or failed agent run  
**When** the run ends  
**Then** a trace event records the outcome, iteration count, and token usage — never prompt or response text.

**Verified-By:** test

### SPEC-032-AC2 — Tool events record decisions, not arguments

**Given** a tool call that runs, is approved, denied, or fails  
**When** the executor completes it  
**Then** a trace event records tool name, permission tier, approval decision, duration, and result status — never arguments, file contents, or output.

**Verified-By:** test

### SPEC-032-AC3 — Generation timing is recorded

**Given** a streamed generation  
**When** the provider emits its first delta and when it completes  
**Then** a trace event records time-to-first-token and total duration with the token counts.

**Verified-By:** test

### SPEC-032-AC4 — Trace fields stay local and content-free

**Given** any recorded event  
**When** the trace file is read  
**Then** every field is from the fixed schema (timestamp, kind, message summary, tool name, approval flag, durations, counters), message summaries contain no workspace paths, prompts, or secrets, and no network request accompanies recording.

**Verified-By:** test

## Out of scope

- The diagnostics viewer UI and export redaction (SPEC-017).
- Remote or opt-in telemetry payloads (SPEC-024).
- Trace rotation and size caps (SPEC-017-AC3).

## Notes

- `Diagnostics` is injected explicitly through `AppContainer` (composition-root invariant); the recording seams are `AgentLoop` (run lifecycle plus per-stream generation timing, so every provider — real or scripted — is covered) and `ToolExecutor` (tool decisions), which receive it rather than reaching for a global.
- Message summaries are fixed-format strings built from counters and names only; a test asserts no event message contains a workspace path or a prompt fragment.
