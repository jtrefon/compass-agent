---
ID: SPEC-010
Title: Guided structured tool calling
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-27
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-004
---

# SPEC-010 — Guided structured tool calling

## Context

Tool calls must be produced as validated structured values, not parsed out of free text. Upstream `MLXGuidedGeneration` constrains decoding to the tool schema; this replaces Compass IDE's seven markdown parsers and markup stripper.

## Behavior

### SPEC-010-AC1 — Tool schemas compile into the guided-decoding grammar

**Given** the registered `ToolDefinition` list  
**When** a provider request is prepared with tools enabled  
**Then** each tool name and argument schema is compiled into the generation constraints so emitted tool calls validate against `JSONSchema`.

**Verified-By:** test

### SPEC-010-AC2 — Only declared tools and valid arguments reach the executor

**Given** a model attempt to call an undeclared tool or emit arguments violating the schema  
**When** the turn is processed  
**Then** the call is rejected as an error result before `ToolExecutor` executes anything.

**Verified-By:** test

### SPEC-010-AC3 — No free-text tool-call parser exists in the codebase

**Given** the source tree  
**When** the guardrail scan runs  
**Then** no tool-markup parser or alias registry exists, and a tool-capable model that cannot be guided is reported as unsupported rather than falling back to text parsing.

**Verified-By:** script:Scripts/guardrails.sh

### SPEC-010-AC4 — Tool-call format is selected per model

**Given** a model catalog entry declaring its tool-call format  
**When** the provider prepares the session  
**Then** the matching `ToolCallFormat`/guided configuration is used and recorded in diagnostics.

**Verified-By:** test

## Out of scope

- Legacy model formats without structured tool-calling support.
- Parallel tool-call batches in one generation (deferred, see SPEC-025).

## Notes

Tool results are appended as structured tool messages so upstream `ChatSession` templates render them correctly.
