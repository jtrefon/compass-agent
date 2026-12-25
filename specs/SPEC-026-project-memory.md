---
ID: SPEC-026
Title: Curated project memory
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.7.0
Priority: P2
ADRs: ADR-005
---

# SPEC-026 — Curated project memory

## Context

Compass IDE's worst retrieval failure came from ingesting every tool output into a vector store. Memory here is explicit and curated: a small set of user-visible notes per workspace, never raw transcript ingestion.

## Behavior

### SPEC-026-AC1 — Users and the model can save a note explicitly

**Given** a workspace and an explicit memory action (UI or `note` tool with a clear rationale)  
**When** a note is saved  
**Then** it is stored under Application Support for that workspace with a title, body, and timestamp and appears in the memory list.

**Verified-By:** test

### SPEC-026-AC2 — Only selected notes enter the prompt

**Given** stored notes for a workspace  
**When** a prompt is assembled  
**Then** only notes explicitly pinned (or selected by a deterministic rule) are injected, with a documented size cap, and the injected note ids are recorded in diagnostics.

**Verified-By:** test

### SPEC-026-AC3 — Notes are editable, deletable, and local-only

**Given** existing notes  
**When** the user edits or deletes one  
**Then** the change persists immediately, deletion removes the note from future prompts, and no note is ever written inside the workspace or sent anywhere without an explicit remote-provider turn.

**Verified-By:** test

## Out of scope

- Embeddings, vector search, or automatic ingestion of tool results.
- Cross-workspace or team-shared memory.

## Notes

`note` is an opt-in tool registered only when memory is enabled, with a read/write allowance documented in its schema.
