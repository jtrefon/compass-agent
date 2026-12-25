---
ID: SPEC-021
Title: MCP client and tool integration
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.6.0
Priority: P0
ADRs: ADR-006, ADR-008
---

# SPEC-021 — MCP client and tool integration

## Context

MCP is the expected parity feature for any 2026 coding agent. Servers must be configured outside the workspace, mapped into the same `Tool`/`ToolExecutor` pipeline, and governed by the same permission tiers.

## Behavior

### SPEC-021-AC1 — Stdio MCP servers connect and expose tools

**Given** a server configured in `Application Support/Compass Agent/mcp.json`  
**When** the app starts or the user reconnects  
**Then** the server is launched, its tool list and schemas are discovered, and each tool is registered with a declared permission tier (read-only by default).

**Verified-By:** test

### SPEC-021-AC2 — MCP tool calls use the standard execution choke point

**Given** a model tool call naming an MCP tool  
**When** it executes  
**Then** argument validation, approval policy, timeout, and result formatting go through `ToolExecutor` exactly like native tools.

**Verified-By:** test

### SPEC-021-AC3 — Server failure is isolated and recoverable

**Given** a crashing or hanging MCP server  
**When** a call is made  
**Then** the call fails with a clear error within the timeout, the app stays responsive, and reconnecting recovers tool availability.

**Verified-By:** test

### SPEC-021-AC4 — Server environment is explicit and secret-safe

**Given** a server config with environment variables  
**When** it launches  
**Then** only declared variables are passed, secret values resolve from Keychain, and nothing secret is included in prompts or traces.

**Verified-By:** test

## Out of scope

- Remote/hosted MCP servers with OAuth (can be a later additive spec).
- MCP sampling or server-initiated turns.

## Notes

Config format and launch contract get an ADR before implementation.
