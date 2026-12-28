---
ID: SPEC-042
Title: Self-contained workspace search and MLX linkage
Status: green
Owner: "@jack"
Created: 2026-12-28
Verified: 2026-12-28
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-020
---

# SPEC-042 — Self-contained workspace search and MLX linkage

## Behavior

### SPEC-042-AC1 — Bundle the sandboxed helper

**Given** a built Apple Silicon app
**When** a user searches without Homebrew
**Then** execute only the signed bundled ripgrep with bundled runtime dependencies and include their licenses. Fail closed if unavailable. No Homebrew directory is granted by the search sandbox.

**Verified-By:** script:Scripts/runtime-check.sh

### SPEC-042-AC2 — Single MLX runtime

**Given** an app with its hosted test bundle
**When** tests start
**Then** no duplicate MLX class definitions are reported. Check Debug coverage and Release benchmarks without suppressing runtime warnings.

**Verified-By:** script:Scripts/runtime-check.sh

### SPEC-042-AC3 — Release performance

**Given** the existing benchmark baseline
**When** qualifying the guided tool path
**Then** preserve the measured prompts, schemas, generation parameters, load boundaries and all SPEC-038 gates.

**Verified-By:** script:Scripts/benchmark.sh

## Out of scope

Model changes and threshold changes.

## Qualification

The Release run on `38e0a2b` passed the unchanged gate and the 20-turn fixture on 2026-12-28. Initial load took 720 ms and full reload took 319 ms. The original and schema-enabled means were 213 ms and 449 ms to first delta. The slower decode mean was 32.01 tokens/s and sampled peak was 2,866 MB. The individual tool prompt reached its first delta in 908 ms. The original candidate missed guided latency and decode. The intermediate candidate also missed reload. No waivers were used.
