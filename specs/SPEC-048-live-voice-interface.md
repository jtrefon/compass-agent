---
ID: SPEC-048
Title: Live voice interface
Status: red
Owner: "@jack"
Created: 2026-12-29
Verified: TBD
Target-Version: 0.5.1
Priority: P1
ADRs: ADR-023
---

# SPEC-048 — Live voice interface

### SPEC-048-AC1 — Presence

**Given** live mode
**When** activity changes
**Then** show a glass waveform, captions and distinct listening, thinking, speaking and tool states in the chat window.

**Verified-By:** test

### SPEC-048-AC2 — Access

**Given** keyboard navigation or reduced motion
**When** controls activate
**Then** support a configurable shortcut, VoiceOver labels and static status alternatives.

**Verified-By:** test

### SPEC-048-AC3 — Review

**Given** a pending approval
**When** the agent pauses
**Then** show an amber visual review state and require explicit interaction.

**Verified-By:** test

## Constraints

Provide an in-window control, accessible listening level, caption review, interruption and exit. Offer a choice of keyboard shortcuts. Escape in a permission sheet denies the request.

## Out of scope

Cloud speech, wake words, voice approvals and desktop control.
