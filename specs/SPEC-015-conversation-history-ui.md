---
ID: SPEC-015
Title: Conversation history sidebar
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P2
ADRs: ADR-007
---

# SPEC-015 — Conversation history sidebar

## Context

With auto-save (SPEC-011) in place, the window needs a minimal way to browse, resume, and delete past conversations for the active workspace.

## Behavior

### SPEC-015-AC1 — Sidebar lists conversations newest first

**Given** persisted conversations for the workspace  
**When** the sidebar opens  
**Then** each row shows a title derived from its first user message and a relative updated timestamp, sorted newest first.

**Verified-By:** test

### SPEC-015-AC2 — Selecting a conversation loads its transcript

**Given** a conversation in the list  
**When** selected while idle  
**Then** its messages replace the current transcript read-only state; selecting during an active run is blocked with a clear message.

**Verified-By:** test

### SPEC-015-AC3 — Deleting a conversation requires confirmation and removes its file

**Given** a persisted conversation  
**When** the user confirms delete  
**Then** the JSONL file is removed and the list updates; cancelling leaves it untouched.

**Verified-By:** test

### SPEC-015-AC4 — Empty and error states are explicit

**Given** no conversations or an unreadable conversation file  
**When** the sidebar renders or loads  
**Then** an empty state or inline error appears without crashing.

**Verified-By:** test

## Out of scope

- Search across conversations, folders, or archive/export.
- Syncing conversation state between windows.

## Notes

Title derivation is pure logic and must be unit tested without SwiftUI.
