---
ID: SPEC-022
Title: Checkpointed edits and turn undo
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.7.0
Priority: P0
ADRs: ADR-007
---

# SPEC-022 — Checkpointed edits and turn undo

## Context

Agents make mistakes; users need a reliable "undo this turn" that restores files changed by write/edit/rm (and reports shell side effects it cannot revert).

## Behavior

### SPEC-022-AC1 — Mutating file tools snapshot affected files before changing them

**Given** a file about to be written, edited, or deleted  
**When** the tool executes  
**Then** its prior contents (or absence) are recorded in an Application Support checkpoint keyed by conversation and turn.

**Verified-By:** test

### SPEC-022-AC2 — Undo restores the workspace to the checkpoint

**Given** a completed turn that modified files  
**When** the user triggers Undo turn  
**Then** all snapshotted paths are restored atomically and the result lists restored and removed files.

**Verified-By:** test

### SPEC-022-AC3 — Snapshots are bounded and cleaned up

**Given** many turns and large files  
**When** checkpoint storage exceeds its cap or a conversation is deleted  
**Then** oldest snapshots are pruned first and deleting a conversation removes its snapshots.

**Verified-By:** test

### SPEC-022-AC4 — Shell side effects are surfaced as non-revertible

**Given** a turn that also ran an approved shell command  
**When** Undo is requested  
**Then** the UI lists the executed commands as non-revertible before restoring the tracked files.

**Verified-By:** test

## Out of scope

- Git-level reset or committing on the user's behalf.
- Undoing external changes made outside the app after the turn.

## Notes

Checkpoint format gets an ADR if it grows beyond simple file copies plus metadata.
