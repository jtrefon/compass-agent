---
ID: SPEC-002
Title: Tool execution choke point
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.1.0
Priority: P0
ADRs: ADR-006, ADR-009
---

# SPEC-002 — Tool execution choke point

## Context

`ToolExecutor` is the only path from a model-issued `ToolCall` to a concrete `Tool`. It owns schema validation, path containment, approval, deadline timeouts, cancellation, and result formatting. Tools declare their schema and permission tier once via the `Tool` protocol.

## Behavior

### SPEC-002-AC1 — Valid calls execute and return structured results

**Given** a registered tool and a `ToolCall` whose arguments satisfy the tool's schema and path containment  
**When** `ToolExecutor.execute(_:signal:)` runs  
**Then** it returns a non-error `ToolResult` containing the tool output, linked by `toolCallID` and `toolName`.

**Verified-By:** test

### SPEC-002-AC2 — Unknown tools, missing required fields, and unexpected fields are rejected

**Given** a call naming an unregistered tool, omitting a required field, or including a field absent from the schema  
**When** executed  
**Then** a `ToolResult` with `isError == true` is returned and the tool never runs.

**Verified-By:** test

### SPEC-002-AC3 — Path arguments are contained before execution

**Given** a call whose `path` argument escapes the workspace  
**When** executed  
**Then** a `ToolResult` with `isError == true` is returned and the tool never runs.

**Verified-By:** test

### SPEC-002-AC4 — Shell-tier calls require explicit approval

**Given** a tool declaring `PermissionTier.shell` and an `ApprovalController` whose handler denies the request  
**When** executed  
**Then** the tool never runs and the result is an error stating the call was rejected.

**Verified-By:** test

### SPEC-002-AC5 — Long-running tools are cancelled at their declared timeout

**Given** a tool whose execution exceeds its declared `timeout`  
**When** executed  
**Then** the executor cancels the tool task and returns an error `ToolResult` describing the timeout.

**Verified-By:** test

### SPEC-002-AC6 — A cancelled signal prevents execution

**Given** an `AgentSignal` already cancelled  
**When** any call is executed  
**Then** the tool never runs and the result is an error `ToolResult`.

**Verified-By:** test

## Out of scope

- Argument coercion from loosely typed JSON (schemas are strict).
- Per-tool retry policies.

## Notes

Timeout enforcement uses a task-group race with `Task.sleep(for:)`; there is no countdown timer or expiry-removal race.
