---
ID: SPEC-005
Title: Local MLX model provider
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.2.0
Priority: P0
ADRs: ADR-003, ADR-004, ADR-010
---

# SPEC-005 — Local MLX model provider

## Context

`MLXModelProvider` is currently a stub that throws `notImplemented`. Phase 1 makes it the real inference path using upstream `mlx-swift-lm` 3.33.0 (`ChatSession`, `ModelConfiguration`, `MLXGuidedGeneration`).

## Behavior

### SPEC-005-AC1 — Load the pinned model into a ChatSession

**Given** the pinned model files exist in the local models directory  
**When** the first request arrives  
**Then** the provider loads the pinned model from its local directory without network access (`ChatSession`/`LLMModelFactory` from upstream `mlx-swift-lm`) and reuses the loaded model container across subsequent turns without reloading weights.

**Verified-By:** test

### SPEC-005-AC2 — Stream upstream generation events as ModelEvents

**Given** a loaded session  
**When** `stream(messages:tools:signal:)` runs  
**Then** `Generation.chunk` maps to `.textDelta`, `Generation.reasoning` maps to `.reasoningDelta`, tool calls map to `.toolCalls`, and completion emits `.completed` with token usage.

**Verified-By:** test

### SPEC-005-AC3 — Stop cancels generation but keeps the model loaded

**Given** a generation in progress  
**When** the caller cancels the `AgentSignal`  
**Then** the stream terminates with cancellation and the next request does not reload model weights.

**Verified-By:** test

### SPEC-005-AC4 — Memory pressure unloads the model and reloads transparently

**Given** a loaded model and a `.warning` memory-pressure event  
**When** the provider receives the event  
**Then** it releases the container (while conversation state is owned by the caller and remains intact) and the next request reloads it after the headroom check passes, without user intervention.

**Verified-By:** test

## Out of scope

- Remote providers (see SPEC-019).
- Multiple concurrent local models.
- Custom tool-call text parsing (see SPEC-010).

## Notes

Use `MLXScriptedLM` for weight-free unit tests; real-weight integration tests belong to the gated benchmark suite (SPEC-023). Loading and memory limits are governed by SPEC-030 (Resource Governor); provider and governor are tested together so a model that cannot fit is refused before allocation.
