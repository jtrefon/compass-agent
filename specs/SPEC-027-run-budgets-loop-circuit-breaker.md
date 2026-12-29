---
ID: SPEC-027
Title: Run budgets and loop circuit breaker
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-004, ADR-022
---

# SPEC-027 — Run budgets and loop circuit breaker

## Context

The most damaging public failures of 2026 agents are runaway loops: an agent re-reading the same file range dozens of times, or self-triggering thousands of no-op turns after a context compaction, burning quota for hours. An iteration cap alone is not enough — a 12-iteration cap still wastes tokens and confuses the user if every iteration repeats the same call.

## Behavior

### SPEC-027-AC1 — Duplicate tool calls trip a circuit breaker

**Given** the model issues the same tool call (same tool name and arguments) N consecutive times with no intervening state change  
**When** the threshold is reached  
**Then** the run stops before executing the next duplicate, returns an error naming the repeated call, and records the trip in the trace.

**Verified-By:** test

### SPEC-027-AC2 — No-progress turns stop the run

**Given** one assistant turn that emits neither visible text nor a new tool result (including empty assistant messages)\
**When** the stream ends without a tool call\
**Then** the loop terminates deterministically instead of re-invoking the model.

**Verified-By:** test

### SPEC-027-AC3 — Hard per-run budgets are enforced

**Given** a configured per-run budget (max iterations, max input/output token estimate, max tool calls, cumulative result bytes, max wall-clock duration)\
**When** any budget is exhausted  
**Then** in-flight model streaming and tool execution are cancelled, a typed budget error is returned, and partial transcript state is committed.

**Verified-By:** test

### SPEC-027-AC4 — Compaction cannot re-trigger in a loop

**Given** a turn that has already compacted the transcript once  
**When** the transcript would immediately exceed the budget again within the same turn  
**Then** compaction does not run a second time; the run ends with a budget error that names compaction as the cause.

**Verified-By:** test

### SPEC-027-AC5 — Every run emits a structured stop report

**Given** any completed, cancelled, or failed run  
**When** the loop exits  
**Then** a record with iteration count, tool-call count, duplicate-detector state, token estimates, duration, and stop reason (completed, iteration cap, duplicate breaker, no-progress, budget, cancelled, error) is written to the trace.

**Verified-By:** test

## Out of scope

- Subagents or parallel agent orchestration (ADR-015).
- LLM-judge stopping heuristics; all breakers are deterministic.

## Notes

Thresholds are typed constants (not scattered magic numbers) and unit tests pin their exact boundaries. The breaker must never silently discard the assistant's last partial text.
