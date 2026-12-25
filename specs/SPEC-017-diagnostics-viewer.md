---
ID: SPEC-017
Title: Trace and diagnostics viewer
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.5.0
Priority: P2
ADRs: ADR-014
---

# SPEC-017 — Trace and diagnostics viewer

## Context

`Diagnostics` writes an append-only NDJSON trace in Application Support. Users and bug reports need a safe way to inspect and export it without leaking secrets or private file contents.

## Behavior

### SPEC-017-AC1 — Viewer lists recent trace events with filters

**Given** a trace file with recorded events  
**When** the diagnostics view opens  
**Then** the most recent events are listed with timestamp, kind, and summary and can be filtered by kind or tool name.

**Verified-By:** test

### SPEC-017-AC2 — Export produces a redacted bundle

**Given** trace records containing file paths and command arguments  
**When** the user exports diagnostics  
**Then** workspace paths are shortened to relative paths and secret-like values are redacted before writing the bundle.

**Verified-By:** test

### SPEC-017-AC3 — Trace storage is bounded

**Given** a long-running installation whose trace exceeds the size cap  
**When** a new event is recorded  
**Then** the trace rotates or truncates so total storage stays under the documented cap.

**Verified-By:** test

## Out of scope

- Remote crash reporting (see SPEC-024).
- Log streaming from MLX internals.

## Notes

Redaction logic is a pure function and must be covered by table-driven tests.
