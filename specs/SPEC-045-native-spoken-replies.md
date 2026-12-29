---
ID: SPEC-045
Title: Native spoken replies
Status: green
Owner: "@jack"
Created: 2026-12-29
Verified: 2026-12-29
Target-Version: 0.5.0
Priority: P0
ADRs: ADR-023
---

# SPEC-045 — Native spoken replies

### SPEC-045-AC1 — Streaming

**Given** enabled playback
**When** assistant prose grows
**Then** queue complete sentences once in order and flush the remainder on success.

**Verified-By:** test

### SPEC-045-AC2 — Stop

**Given** pending speech
**When** the user stops or disables speech
**Then** interrupt immediately and suppress the remainder of that reply.

**Verified-By:** test

### SPEC-045-AC3 — Opt in

**Given** a fresh chat
**When** a reply arrives
**Then** remain silent unless explicitly enabled.

**Verified-By:** test

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
