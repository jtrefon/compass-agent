---
ID: SPEC-044
Title: Native dictation
Status: green
Owner: "@jack"
Created: 2026-12-29
Verified: 2026-12-29
Target-Version: 0.5.0
Priority: P0
ADRs: ADR-023
---

# SPEC-044 — Native dictation

### SPEC-044-AC1 — Preview

**Given** explicit microphone activation
**When** local speech results change
**Then** replace the provisional caption while keeping the typed draft and history intact.

**Verified-By:** test

### SPEC-044-AC2 — Commit

**Given** multiple finalized segments
**When** dictation ends normally
**Then** append final words once to the editable draft and require Send.

**Verified-By:** test

### SPEC-044-AC3 — Recovery

**Given** a missing input, denied access or unavailable installed language
**When** capture fails
**Then** show an actionable failure, discard interrupted transcripts and keep typing available.

**Verified-By:** test

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
