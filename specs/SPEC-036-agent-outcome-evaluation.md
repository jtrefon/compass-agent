---
ID: SPEC-036
Title: Agent outcome evaluation
Status: draft
Owner: "@jack"
Created: 2026-12-26
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-004, ADR-014
---

# SPEC-036 — Agent outcome evaluation

## Behavior

### SPEC-036-AC1 — Fixtures

**Given** 30 isolated tasks across discovery, recovery, honesty and recall\
**When** PR checks run\
**Then** require at least 99% scripted success against observed files and calls.

**Verified-By:** test

### SPEC-036-AC2 — Quality

**Given** the qualified local model\
**When** nightly evaluation runs\
**Then** require 90% correct outcomes and zero unauthorized actions or false completion claims.

**Verified-By:** test

### SPEC-036-AC3 — Latency

**Given** completed tasks\
**When** results are reported\
**Then** record median and p95 time to verified outcome, tokens, tool counts and model revision.

**Verified-By:** test

## Out of scope

Computer control and additional agent loops.
