---
ID: SPEC-024
Title: Privacy-preserving telemetry
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.7.0
Priority: P1
ADRs: ADR-007, ADR-014
---

# SPEC-024 — Privacy-preserving telemetry

## Context

The product promise is local-first and private. Any telemetry must be opt-in, contain no user content, and be verifiably inert when disabled.

## Behavior

### SPEC-024-AC1 — Telemetry is off by default and opt-in is explicit

**Given** a fresh install  
**When** the app launches  
**Then** no telemetry network request is made and the setting explains exactly which counters would be sent before the user can enable it.

**Verified-By:** test

### SPEC-024-AC2 — Telemetry events contain no content or identifiers

**Given** an enabled telemetry session  
**When** events are recorded  
**Then** payloads contain only event category, counters, durations, app version, and OS version — never prompts, file contents, paths, tool arguments, or keys.

**Verified-By:** test

### SPEC-024-AC3 — Local trace works fully offline

**Given** telemetry disabled and no network  
**When** the user exports diagnostics  
**Then** local NDJSON trace export succeeds with paths and secrets redacted per SPEC-017.

**Verified-By:** test

### SPEC-024-AC4 — Disabling telemetry removes queued data and stops traffic

**Given** telemetry was enabled and has queued events  
**When** the user disables it  
**Then** queued events are deleted and no further network requests occur, verified by a network-denied test harness.

**Verified-By:** test

## Out of scope

- Crash reporting vendor selection (requires its own ADR before implementation).
- Usage analytics dashboards.

## Notes

A single `TelemetrySink` protocol with a no-op default keeps testing deterministic; no third-party SDK is added without an ADR.
