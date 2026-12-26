---
ID: SPEC-023
Title: Performance budgets and benchmarks
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-26
Target-Version: 0.2.0
Priority: P0
ADRs: ADR-010, ADR-013
---

# SPEC-023 — Performance budgets and benchmarks

## Context

Compass Agent's promise is native, local-first speed. Budgets must be measured in Release builds on reference hardware, published, and used as release gates rather than guessed.

## Behavior

### SPEC-023-AC1 — A Release benchmark run records the core metrics

**Given** a benchmark script and a fixed prompt set  
**When** `benchmark-local` runs in Release configuration  
**Then** it records model load time, time to first token, decode tokens/second, and peak RSS to a results file.

**Verified-By:** script:Scripts/benchmark.sh

### SPEC-023-AC2 — Published budgets are reproducible

**Given** the committed `BENCHMARKS.md`  
**When** a benchmark runs on the documented reference machine and model  
**Then** results can be compared against the recorded baseline with the same configuration.

**Verified-By:** script:Scripts/benchmark.sh

### SPEC-023-AC3 — Regressions block release

**Given** a candidate release  
**When** any core metric regresses more than 10% versus the committed baseline  
**Then** the release gate fails until the regression is fixed or waived by a recorded ADR.

**Verified-By:** script:Scripts/benchmark.sh

### SPEC-023-AC4 — Memory guard holds under load

**Given** a multi-turn tool session  
**When** peak RSS is monitored  
**Then** it stays below the configured ceiling and memory-pressure handling unloads the model as specified in SPEC-005.

**Verified-By:** script:Scripts/benchmark.sh

## Out of scope

- Cross-device leaderboards or cloud benchmark infrastructure.
- UI frame-rate benchmarks (covered by UI performance work later).

## Notes

Real-weight benchmarks run outside the PR gate (gated workflow); weight-free suites never download models. Measurement starts in 0.2.0 so budgets shape architecture, not document it after the fact; SPEC-030 enforces the runtime governor using the same metrics.
