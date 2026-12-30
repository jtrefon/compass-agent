---
ID: SPEC-020
Title: Project instructions and context compaction
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-014, ADR-022
---

# SPEC-020 — Project instructions and context compaction

## Context

Users expect repository-level instructions (AGENTS.md / COMPASS.md) and long sessions that do not overflow the model context window. Context handling must be deterministic and persist across relaunch.

## Behavior

### SPEC-020-AC1 — Workspace instruction files are discovered and injected deterministically

**Given** a workspace containing `AGENTS.md` and/or `COMPASS.md` at the root  
**When** the system prompt is assembled  
**Then** their contents are included in a documented order with clear precedence and the exact assembled prompt is reproducible.

**Verified-By:** test

### SPEC-020-AC2 — Pinned rules persist per workspace

**Given** rules pinned by the user in a workspace  
**When** the app relaunches or the transcript undergoes compaction  
**Then** pinned rules are restored from Application Support and included in the prompt in deterministic order, and compaction never evicts or rewrites them (see SPEC-029).

**Verified-By:** test

### SPEC-020-AC3 — Long transcripts compact without breaking tool pairs

**Given** a transcript exceeding the model context budget  
**When** compaction runs  
**Then** oldest turns are summarized into a single context record while assistant tool-call messages and their tool results remain paired and ordered.

**Verified-By:** test

### SPEC-020-AC4 — Compaction records persist and replay

**Given** a conversation that was compacted  
**When** it is reloaded from JSONL  
**Then** the persisted summary record is restored and produces the same prompt as before restart.

**Verified-By:** test

## Out of scope

- RAG, embeddings, or semantic memory (see SPEC-026 for curated project memory).
- Automatic summarization during a single streaming response.

## Notes

Compaction is pure logic over the transcript and must be tested without MLX weights.
