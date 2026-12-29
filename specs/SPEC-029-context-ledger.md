---
ID: SPEC-029
Title: Context ledger and working set
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-017, ADR-022
---

# SPEC-029 — Context ledger and working set

## Context

Context loss is architectural: compaction evicts facts the model still needs, so agents re-read the same files, re-search the same patterns, and loop — one Codex user reported repeating compactions for two hours without making a single edit. Compass Agent keeps a structured working set outside the transcript so compaction never causes re-fetching, and instruction rules are never evicted.

## Behavior

### SPEC-029-AC1 — The ledger tracks the working set explicitly

**Given** a conversation with tool activity  
**When** tools read, search, write, or edit files  
**Then** a structured ledger records each touched path with its content hash, line ranges already read, mutations made, pinned rules, and open plan/decisions — as value types, not free-text memory.

**Verified-By:** test

### SPEC-029-AC2 — Redundant re-reads are detected and short-circuited

**Given** a ledger entry showing a file was already read for the same hash and line range  
**When** the model requests the identical read again without the file changing  
**Then** the executor returns the cached read result, increments a duplicate-read counter, and the loop's breaker (SPEC-027) treats repeated redundant requests as no-progress.

**Verified-By:** test

### SPEC-029-AC3 — Compaction preserves rules and ledger facts

**Given** a transcript at the compaction threshold with pinned rules and ledger entries  
**When** compaction replaces older turns with a summary  
**Then** pinned rules and ledger entries are retained byte-for-byte, the summary references ledger ids rather than restating file contents, and no tool call/result pair is split.

**Verified-By:** test

### SPEC-029-AC4 — The ledger persists and replays deterministically

**Given** a conversation that used the ledger and was compacted  
**When** the conversation is reloaded from JSONL  
**Then** the restored ledger produces the identical prompt and context budget accounting as before restart.

**Verified-By:** test

### SPEC-029-AC5 — Context budget is visible and enforced

**Given** a conversation approaching the model context limit  
**When** the transcript + ledger + prompt size is computed  
**Then** the context meter reports used vs available tokens and the loop triggers compaction at the deterministic threshold before the model request would overflow.

**Verified-By:** test

## Out of scope

- Vector/RAG retrieval or ingestion of tool output into embeddings (ADR-005).
- Semantic compression by a second LLM call inside a normal turn (tool success is preserved via ledger ids).

## Notes

The ledger is persisted as its own record type in the conversation JSONL; hashing is SHA-256 over normalized UTF-8 content. No heuristic "summarize and hope" eviction.
