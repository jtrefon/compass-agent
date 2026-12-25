---
ID: SPEC-025
Title: Parallel tool execution and subagents
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.8.0
Priority: P2
ADRs: ADR-008
---

# SPEC-025 — Parallel tool execution and subagents

## Context

Exploration tasks benefit from bounded parallelism, and complex tasks can delegate to subagents. This must not weaken permission boundaries, tool serialization, or budget limits.

## Behavior

### SPEC-025-AC1 — Read-only tools may execute concurrently up to a cap

**Given** a model turn issuing multiple `.readOnly` tool calls  
**When** they are executed  
**Then** at most the configured cap run concurrently and results are appended in the original call order.

**Verified-By:** test

### SPEC-025-AC2 — Mutating tools remain serialized per path

**Given** concurrent calls that write the same normalized path  
**When** executed  
**Then** writes remain serialized and no lost update occurs.

**Verified-By:** test

### SPEC-025-AC3 — Subagent permissions only narrow

**Given** a subagent task started from a conversation  
**When** it requests a tool  
**Then** its effective permission tier is the intersection of the parent's tier and its own declaration; it can never obtain shell approval on its own.

**Verified-By:** test

### SPEC-025-AC4 — Shared budgets are enforced

**Given** a parent run with subagents  
**When** total iterations or token usage reach the run budget  
**Then** all subagent tasks are cancelled and the parent loop terminates with a budget error.

**Verified-By:** test

## Out of scope

- Persistent background agents or scheduled runs.
- Cross-machine agent delegation.

## Notes

Subagents use the same `AgentLoop` with a narrower toolset and inherited `AgentSignal`; no separate orchestration graph.
