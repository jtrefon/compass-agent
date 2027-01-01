---
ID: SPEC-046
Title: Live voice sessions
Status: draft
Owner: "@jack"
Created: 2026-12-29
Verified: TBD
Target-Version: 0.5.1
Priority: P0
ADRs: ADR-023
---

# SPEC-046 — Live voice sessions

### SPEC-046-AC1 — Start

**Given** a foreground chat
**When** live mode starts explicitly
**Then** show listening and route stable turns through the existing chat loop.

**Verified-By:** test

### SPEC-046-AC2 — Endpoint

**Given** partial speech followed by silence
**When** the endpoint is confirmed
**Then** submit one nonempty final turn and resume listening after playback.

**Verified-By:** test

### SPEC-046-AC3 — Exit

**Given** a live session
**When** Escape, focus loss or workspace change occurs
**Then** stop capture and playback and discard late events.

**Verified-By:** test

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
