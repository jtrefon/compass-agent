---
ID: SPEC-037
Title: Reproducible inference
Status: green
Owner: "@jack"
Created: 2026-12-26
Verified: 2026-12-29
Target-Version: 0.5.0
Priority: P0
ADRs: ADR-004, ADR-014
---

# SPEC-037 — Reproducible inference

## Behavior

### SPEC-037-AC1 — Install

**Given** an immutable revision and digest manifest\
**When** the user selects Verify or install in the model menu\
**Then** verify each file before atomic activation and retain rollback.

**Verified-By:** test

### SPEC-037-AC2 — Reuse

**Given** sequential prompts\
**When** prefix reuse is evaluated\
**Then** compare cached tokens, latency and footprint against uncached runs and verify equivalent results.

**Verified-By:** test

### SPEC-037-AC3 — Isolation

**Given** a workspace or model change\
**When** a new session starts\
**Then** discard prior session state and verify no context crosses boundaries.

**Verified-By:** test

## Out of scope

Computer control and additional agent loops.
