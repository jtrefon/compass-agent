---
ID: SPEC-003
Title: Single agent loop
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.1.0
Priority: P0
ADRs: ADR-004, ADR-008
---

# SPEC-003 — Single agent loop

## Context

The engine is one bounded loop: stream model events, commit assistant output, execute requested tools, append results, repeat until the model answers without tool calls. No phase state machine, graph runner, classifier, or stall recovery.

## Behavior

### SPEC-003-AC1 — Tool calls execute in order and the loop finishes on a tool-free answer

**Given** a provider that emits one tool call on the first stream and plain text on the second  
**When** `AgentLoop.run(messages:signal:)` runs  
**Then** the returned transcript is `[user, assistant(toolCalls), tool(result), assistant(finalText)]`, with tool results populated from the executor.

**Verified-By:** test

### SPEC-003-AC2 — The iteration cap is enforced

**Given** a provider that always emits a tool call  
**When** the loop reaches `maxIterations` without a tool-free answer  
**Then** `ToolError.executionFailed` describing the iteration cap is thrown.

**Verified-By:** test

### SPEC-003-AC3 — Cancellation stops the loop before further model or tool work

**Given** a signal cancelled before or during a run  
**When** the loop observes cancellation  
**Then** it throws `ToolError.cancelled` and performs no additional provider stream or tool execution.

**Verified-By:** test

### SPEC-003-AC4 — Iteration count is clamped to the hard maximum

**Given** an initializer asking for more than `AgentLoop.hardMaxIterations` iterations  
**When** the loop runs  
**Then** at most `hardMaxIterations` iterations occur.

**Verified-By:** test

## Out of scope

- Multi-agent orchestration, plan execution, or working memory.
- Retry/correction prompts inside the loop (provider-level concern).

## Notes

`onUpdate` is invoked on the main actor after each committed message so UI state follows the transcript deterministically.
