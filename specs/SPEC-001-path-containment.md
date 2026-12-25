---
ID: SPEC-001
Title: Path containment for all workspace file access
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.1.0
Priority: P0
ADRs: ADR-006, ADR-007
---

# SPEC-001 — Path containment for all workspace file access

## Context

Every tool that touches the filesystem must be unable to read or write outside the user-selected workspace. `PathContainment` is the single validator; no tool reimplements path checks. See `docs/SECURITY.md`.

## Behavior

### SPEC-001-AC1 — Workspace-relative paths resolve inside the workspace

**Given** a workspace root and a relative path without traversal  
**When** `PathContainment.resolve(_:)` is called  
**Then** it returns the canonical URL inside the workspace and `relativePath(for:)` returns the workspace-relative path.

**Verified-By:** test

### SPEC-001-AC2 — Absolute paths, parent traversal, and empty paths are rejected

**Given** a workspace root  
**When** resolving `/etc/passwd`, `../../etc/passwd`, or an empty path  
**Then** `ToolError.pathEscapesWorkspace` is thrown.

**Verified-By:** test

### SPEC-001-AC3 — Symlinks escaping the workspace are rejected

**Given** a symlink inside the workspace whose target is outside the workspace  
**When** resolving the symlink's path  
**Then** `ToolError.pathEscapesWorkspace` is thrown.

**Verified-By:** test

## Out of scope

- Per-directory allowlists or read-only subtrees.
- Windows path semantics.

## Notes

Path containment runs before schema-level side effects and before any file I/O in `ToolExecutor.execute`.
