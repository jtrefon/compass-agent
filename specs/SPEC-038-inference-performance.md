---
ID: SPEC-038
Title: Inference memory and comparable release benchmarks
Status: red
Owner: "@jack"
Created: 2026-12-26
Verified: TBD
Target-Version: 0.2.1
Priority: P0
ADRs: ADR-010, ADR-013
---

# SPEC-038 — Inference memory and comparable release benchmarks

## Behavior

### SPEC-038-AC1 — Bound reusable MLX allocations

**Given** a local model load
**When** the live loader prepares inference
**Then** MLX retains at most a 192 MiB allocator cache budget without raising an existing lower limit. Preserve KV context, output budgets, sampling and tool schemas.

**Verified-By:** test

### SPEC-038-AC2 — Preserve both workloads

**Given** the original v0.2.0 three prompts without tools and the SPEC-034 three prompts with a real tool schema
**When** a release is qualified
**Then** retain the original four thresholds and additionally gate schema-enabled first delta against the same harness on v0.2.0. Apply the throughput floor and sampled peak ceiling to both workloads. Require an actual valid call and successful 20-turn replay.

**Verified-By:** script:Scripts/benchmark.sh

### SPEC-038-AC3 — Measure warm reload separately

**Given** an initially unloaded model
**When** measuring the documented warm-cache budget
**Then** report initial load separately, unload the engine, time a complete reload with weights and tokenizer and require both values to be finite and positive.

**Verified-By:** script:Scripts/benchmark.sh

## Out of scope

Model changes, threshold waivers, prompt shortening and bypassing release checks.
