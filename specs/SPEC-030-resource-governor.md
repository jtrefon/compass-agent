---
ID: SPEC-030
Title: Resource governor for local inference
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.2.0
Priority: P0
ADRs: ADR-003, ADR-010
---

# SPEC-030 — Resource governor for local inference

## Context

Public reports of local coding agents on Apple Silicon document hard freezes and kernel panics caused by unbounded KV caches, wired memory limits, prompt caches growing to multiple GB, and models loaded that do not fit in shared unified memory. Compass Agent must degrade with a clear error, never take the machine down.

## Behavior

### SPEC-030-AC1 — Model load requires a verified memory budget

**Given** the selected model's weight footprint and the machine's available memory headroom (total RAM minus a reserved OS/app margin, respecting the wired-memory limit)  
**When** loading is requested  
**Then** the governor refuses to load when the projected peak (weights + KV/prefill headroom) exceeds the budget, returning an actionable error suggesting a smaller model or closing apps — and loads when it fits.

**Verified-By:** test

### SPEC-030-AC2 — KV and prompt caches are bounded

**Given** a long multi-turn session  
**When** generation parameters are built from the governor's policy  
**Then** KV growth is bounded by the model spec's context length (`maxKVSize == contextLength`), prefill is chunked (`prefill.stepSize == 512`), and quantization/budget settings are derived from the policy rather than left unbounded.

**Verified-By:** test

### SPEC-030-AC3 — Peak process memory is capped and surfaced

**Given** a running generation session and a configured RSS ceiling  
**When** process memory approaches the ceiling  
**Then** generation is aborted with a typed resource error before the system comes under memory pressure, and the peak RSS is recorded for diagnostics and benchmarks.

**Verified-By:** test

### SPEC-030-AC4 — One inference request at a time is guaranteed

**Given** any concurrent request (user send while a run is active, recovery prompt, title generation)  
**When** a second request attempts to use the local model  
**Then** it is rejected or queued by the single-owner model lock and never executes concurrently on the MLX allocator.

**Verified-By:** test

### SPEC-030-AC5 — Memory pressure unloads gracefully and preserves the session

**Given** a loaded model and an OS memory-pressure warning  
**When** the governor unloads the model  
**Then** conversation state, KV-independent transcript, and pending approvals remain intact and the next request reloads the model only after the headroom check passes.

**Verified-By:** test

## Out of scope

- Changing system-wide `iogpu.wired_limit_mb` from the app.
- Multi-model concurrent loading.
- FIM/inline completion models (not part of this product).

## Notes

`EngineMemoryMonitor`, `MemoryPressurePolicy`, `ProcessMemoryLock` concepts may be ported from Compass IDE per `docs/BORROW_FROM_COMPASS.md`, but reimplemented against upstream `ChatSession` memory reporting (`ModelContainer.memory()`, `KVCacheStatus.memoryBytes`) and covered by weight-free tests with injected memory readings.
