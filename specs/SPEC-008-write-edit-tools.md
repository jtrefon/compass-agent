---
ID: SPEC-008
Title: Workspace write and edit tools
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-006, ADR-009
---

# SPEC-008 — Workspace write and edit tools

## Context

The agent needs controlled file mutation: atomic writes, exact-match edits that refuse ambiguity, per-path serialization, and hard caps against accidental large or binary writes.

## Behavior

### SPEC-008-AC1 — `write` creates or replaces a file atomically

**Given** a workspace-relative path inside the workspace  
**When** `write` executes  
**Then** the file is written via temp file + atomic rename and the result reports the relative path and bytes written.

**Verified-By:** test

### SPEC-008-AC2 — `edit` requires a unique exact match

**Given** `old_text` occurs exactly once in the target file  
**When** `edit` runs  
**Then** it replaces that occurrence and reports the change; when `old_text` is missing or occurs multiple times, it returns an error and leaves the file byte-identical.

**Verified-By:** test

### SPEC-008-AC3 — Concurrent writes to one path are serialized

**Given** two concurrent write/edit calls for the same normalized path  
**When** they execute  
**Then** they run in a deterministic order with no interleaved or lost update.

**Verified-By:** test

### SPEC-008-AC4 — Oversized and binary targets are rejected

**Given** a target file above the size cap or containing NUL bytes  
**When** `write` or `edit` runs  
**Then** the tool returns an error without modifying the file.

**Verified-By:** test

## Out of scope

- Patch-set proposal workflows, staging UIs, or multi-file diff application.
- Shell redirection (see SPEC-012).

## Notes

All paths pass `PathContainment` in `ToolExecutor` before the tool runs; tools do not reimplement validation.
