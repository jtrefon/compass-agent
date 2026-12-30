---
ID: SPEC-011
Title: Conversation auto-save and restore
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P1
ADRs: ADR-007
---

# SPEC-011 — Conversation auto-save and restore

## Context

`ConversationStore` and `ChatViewModel` exist but are not wired together. The single window must persist every turn without the user managing files, and reopen where the user left off.

## Behavior

### SPEC-011-AC1 — First send creates a persisted conversation

**Given** a fresh window with a selected workspace  
**When** the user sends the first message  
**Then** a conversation JSONL file is created in Application Support with a header recording conversation id, workspace path, and model id.

**Verified-By:** test

### SPEC-011-AC2 — Every committed message is appended exactly once

**Given** an active conversation spanning assistant and tool messages  
**When** messages are committed  
**Then** each is appended once in order and reloading the file reproduces the identical transcript.

**Verified-By:** test

### SPEC-011-AC3 — Relaunch restores the most recent conversation

**Given** persisted conversations  
**When** the app launches  
**Then** the most recent conversation for the current workspace is loaded; no state is written under the workspace directory.

**Verified-By:** test

### SPEC-011-AC4 — A corrupt trailing record does not lose prior history

**Given** a JSONL file whose last line is truncated  
**When** loading  
**Then** valid preceding messages are returned and the corrupt tail is reported in diagnostics.

**Verified-By:** test

## Out of scope

- Multiple simultaneous windows.
- Conversation history sidebar (see SPEC-015).

## Notes

Writes use the existing single-descriptor append path; do not add a second persistence mechanism.
