---
ID: SPEC-004
Title: Append-only JSONL conversation persistence
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.1.0
Priority: P0
ADRs: ADR-007
---

# SPEC-004 — Append-only JSONL conversation persistence

## Context

Conversations live in Application Support as one JSONL file per conversation: a header record followed by message records. Writes are appended through a single file descriptor with `O_APPEND | O_DSYNC`. No SQLite, no sidecars, no project-directory state.

## Behavior

### SPEC-004-AC1 — Creating a conversation writes a header record

**Given** a store directory and a workspace path  
**When** `createConversation(workspaceRoot:modelID:)` is called  
**Then** a `<uuid>.jsonl` file exists whose first line decodes as a `Header` with matching workspace and model ID.

**Verified-By:** test

### SPEC-004-AC2 — Messages append and reload losslessly in order

**Given** an active conversation  
**When** messages are appended and the store is reopened  
**Then** `load(_:)` returns the same messages in the same order.

**Verified-By:** test

### SPEC-004-AC3 — Files without a valid header are rejected

**Given** a JSONL file that does not start with a valid `Header`  
**When** `load(_:)` is called  
**Then** `ConversationStore.StoreError.unreadableHeader` is thrown.

**Verified-By:** test

## Out of scope

- Conversation search, archival, or multi-window synchronization.
- Encryption at rest (revisit in a security spec).

## Notes

`createConversation` closes any previously open descriptor before starting a new file.
