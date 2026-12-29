---
ID: SPEC-041
Title: Inference responsiveness
Status: green
Owner: "@jack"
Created: 2026-12-27
Verified: 2026-12-29
Target-Version: 0.5.0
Priority: P1
ADRs: ADR-004, ADR-010, ADR-013
---

# SPEC-041 — Inference responsiveness

## Behavior

### SPEC-041-AC1 — Separate latency

**Given** short, recall and dependent tool prompts
**When** profiling local inference
**Then** report cold load, warm reload, prompt evaluation, first reasoning, first visible answer, time to correct result and p50 and p95 on repeated runs.

**Verified-By:** test

### SPEC-041-AC2 — Thinking budgets

**Given** the model supports native thinking controls
**When** a smaller budget is evaluated
**Then** measure answer starvation, reasoning tokens and accuracy and reject configurations that regress tool success or truncate answers.

**Verified-By:** test

### SPEC-041-AC3 — Cache isolation

**Given** a repeated conversation prefix
**When** evaluating KV reuse
**Then** measure cache hits, prefill and continuation latency, invalidate on model, tools, workspace or prompt changes and preserve the RSS ceiling.

**Verified-By:** test

### SPEC-041-AC4 — Model qualification

**Given** a candidate checkpoint
**When** running SPEC-036 tasks
**Then** compare accuracy, throughput, memory, cancellation and evidence against the pinned model before promotion.

**Verified-By:** test

## Out of scope

Autonomous capture, computer control and cloud fallback.
