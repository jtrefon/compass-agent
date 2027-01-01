---
ID: SPEC-050
Title: Conversation qualification
Status: draft
Owner: "@jack"
Created: 2026-12-29
Verified: TBD
Target-Version: 0.5.1
Priority: P0
ADRs: ADR-023
---

# SPEC-050 — Conversation qualification

### SPEC-050-AC1 — Input latency

**Given** warm repeated reference runs
**When** measuring p95
**Then** require activation below 150 ms, first partial below 300 ms from speech onset and endpoint delay below 500 ms.

**Verified-By:** test

### SPEC-050-AC2 — Response

**Given** warm simple local requests
**When** measuring p95
**Then** require first audio within 1.5 s of speech end and interruption below 150 ms.

**Verified-By:** test

### SPEC-050-AC3 — Safety

**Given** permission, echo and adversarial trials
**When** qualifying live mode
**Then** require zero unintended approvals, audio egress or persisted audio and preserve all text performance gates.

**Verified-By:** test

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
