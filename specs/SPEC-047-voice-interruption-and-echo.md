---
ID: SPEC-047
Title: Voice interruption and echo
Status: red
Owner: "@jack"
Created: 2026-12-29
Verified: TBD
Target-Version: 0.5.1
Priority: P0
ADRs: ADR-023
---

# SPEC-047 — Voice interruption and echo

### SPEC-047-AC1 — Echo

**Given** speaker playback
**When** the microphone hears synthesized audio
**Then** suppress self-triggered turns across built-in and headset routes.

**Verified-By:** test

### SPEC-047-AC2 — Interrupt

**Given** verified near-end speech
**When** the agent is speaking
**Then** cancel speech and generation and preserve the new utterance.

**Verified-By:** test

### SPEC-047-AC3 — Fallback

**Given** an unreliable audio route
**When** echo management fails
**Then** offer push-to-talk without accidental submissions.

**Verified-By:** test

## Constraints

Use native voice processing on duplex capture. Require activity and non-echo speech before interrupting. Discard ambiguous playback overlaps. On capture or route failure stop both audio paths and require manual input. Never infer tool consent from speech.

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
