---
ID: SPEC-014
Title: Workspace picker and recent workspaces
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-27
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-007
---

# SPEC-014 — Workspace picker and recent workspaces

## Context

The bootstrap uses the process working directory as the workspace. A real app lets the user choose a folder, remembers recent choices, and keeps every tool confined to the active workspace.

## Behavior

### SPEC-014-AC1 — Choosing a folder sets the active workspace

**Given** a running app  
**When** the user picks a folder from the workspace menu or open panel  
**Then** that canonical path becomes the workspace root and all tools are confined to it.

**Verified-By:** test

### SPEC-014-AC2 — Recent workspaces persist in Application Support

**Given** previously opened workspaces  
**When** the app relaunches  
**Then** up to 10 recent workspace paths are listed most-recent-first and entries whose folder no longer exists are shown disabled and never auto-selected.

**Verified-By:** test

### SPEC-014-AC3 — Switching workspace isolates conversations

**Given** an active conversation in workspace A  
**When** the user switches to workspace B  
**Then** a new conversation is created for B and messages from A never appear in or get appended to B's transcript.

**Verified-By:** test

## Out of scope

- Multi-window workspaces.
- Sandbox security-scoped bookmarks.

## Notes

Workspace list storage lives under `Application Support/Compass Agent/`; no state is written into the workspace itself.
