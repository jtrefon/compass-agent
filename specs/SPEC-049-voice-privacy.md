---
ID: SPEC-049
Title: Voice privacy
Status: green
Owner: "@jack"
Created: 2026-12-29
Verified: 2026-12-29
Target-Version: 0.5.0
Priority: P0
ADRs: ADR-023
---

# SPEC-049 — Voice privacy

### SPEC-049-AC1 — Capture

**Given** a fresh session
**When** microphone access is needed
**Then** request only on activation and use installed on-device speech assets without recording audio to disk.

**Verified-By:** test

### SPEC-049-AC2 — Approval

**Given** speech or recognition in progress
**When** approval opens or the surface becomes inactive
**Then** stop audio and discard late transcripts without granting permission. Finishing before startup must not start capture.

**Verified-By:** test

### SPEC-049-AC3 — Output

**Given** model events
**When** speech is enabled
**Then** exclude reasoning, structured arguments, raw tool results and detected credential-bearing text from playback.

**Verified-By:** test

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
