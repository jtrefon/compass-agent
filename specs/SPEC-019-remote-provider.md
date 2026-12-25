---
ID: SPEC-019
Title: Remote OpenAI-compatible model provider
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.6.0
Priority: P1
ADRs: ADR-004, ADR-008
---

# SPEC-019 — Remote OpenAI-compatible model provider

## Context

Local MLX is the default and always available. Users may additionally bring their own OpenAI-compatible endpoint and key; the provider conforms to the same `ModelProvider` protocol so `AgentLoop` is unchanged.

## Behavior

### SPEC-019-AC1 — Remote provider streams text and tool calls through ModelProvider

**Given** a configured OpenAI-compatible endpoint and model  
**When** `stream(messages:tools:signal:)` runs  
**Then** SSE deltas map to `.textDelta`, tool calls map to `.toolCalls` with schema-validated arguments, and completion emits `.completed` usage.

**Verified-By:** test

### SPEC-019-AC2 — API keys live in Keychain only

**Given** a user-supplied API key  
**When** it is saved and used  
**Then** it is stored in Keychain, never written to `UserDefaults`, traces, logs, or conversation files.

**Verified-By:** test

### SPEC-019-AC3 — Provider choice is per conversation and offline-safe

**Given** a conversation configured for remote inference  
**When** the network is unavailable  
**Then** the failure is reported clearly and the local provider remains selectable without corrupting history.

**Verified-By:** test

### SPEC-019-AC4 — Transport errors and cancellation are handled

**Given** HTTP 401/429/5xx or a cancelled signal  
**When** the request is in flight  
**Then** cancellation aborts the task promptly and errors map to typed `ModelProviderError` values with retry guidance.

**Verified-By:** test

## Out of scope

- Provider-specific SDKs or non-OpenAI-compatible APIs.
- OAuth flows or team billing.

## Notes

The provider reuses the existing `AgentLoop`; no second loop or tool executor is introduced.
