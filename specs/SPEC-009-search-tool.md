---
ID: SPEC-009
Title: Workspace search tool
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-27
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-005, ADR-006
---

# SPEC-009 — Workspace search tool

## Context

MVP search is a bounded literal `rg` invocation — no index, no embeddings, no RAG. Output must be deterministic, relative, and capped so it cannot blow the model context.

## Behavior

### SPEC-009-AC1 — Literal search returns bounded relative results

**Given** a pattern present in workspace files  
**When** `search` runs with default options  
**Then** it invokes `rg -F` from the workspace root and returns relative paths with line numbers, capped at the declared maximum matches.

**Verified-By:** test

### SPEC-009-AC2 — Regex mode is explicit and invalid patterns return errors

**Given** `regex: true` and a valid regular expression  
**When** the search runs  
**Then** matching uses regex semantics instead of literal matching.

**Given** `regex: true` and an invalid regular expression  
**When** the search runs  
**Then** it returns an error result without crashing and without spawning a failing search.

**Verified-By:** test

### SPEC-009-AC3 — Noise directories and binary/long lines are excluded

**Given** a workspace containing `.git`, `node_modules`, `.build`, binary files, and very long lines  
**When** searching  
**Then** excluded directories are skipped, binary matches are omitted, and individual output lines are truncated.

**Verified-By:** test

### SPEC-009-AC4 — Timeout and cancellation terminate the search process

**Given** a long-running search  
**When** it exceeds its timeout or the signal is cancelled  
**Then** the `rg` process is terminated and an error result is returned.

**Verified-By:** test

## Out of scope

- Semantic/RAG search or symbol indexes.
- Pagination beyond a single bounded result set.

## Notes

`RunCommandTool` is not required for search; the tool owns its single `Process` invocation, the only allowed `Process()` site alongside the shell tool.

Return at most 50 matching lines, 320 characters each. Use a fixed Homebrew or bundled ripgrep, never a workspace executable.
