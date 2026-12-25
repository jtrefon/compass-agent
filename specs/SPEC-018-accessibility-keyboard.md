---
ID: SPEC-018
Title: Accessibility and keyboard-first UX
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.5.0
Priority: P1
ADRs: ADR-008
---

# SPEC-018 — Accessibility and keyboard-first UX

## Context

A single-window agent is used heavily by keyboard. VoiceOver support, documented shortcuts, and system accessibility settings are baseline quality, not polish.

## Behavior

### SPEC-018-AC1 — Interactive controls expose accessibility labels and identifiers

**Given** the chat window and approval sheet  
**When** inspected with VoiceOver  
**Then** every interactive control has a label and stable accessibility identifier and focus order follows visual order.

**Verified-By:** test

### SPEC-018-AC2 — Core keyboard shortcuts work and are documented

**Given** the main window focused  
**When** the user presses the documented shortcuts for send, stop, new conversation, focus composer, and approve/deny  
**Then** each action fires and the same shortcuts appear in the app menu with their key equivalents.

**Verified-By:** test

### SPEC-018-AC3 — System accessibility settings are respected

**Given** Reduce Motion or Increase Contrast enabled  
**When** the UI renders  
**Then** animations are removed or reduced and contrast-adjusted tokens are used.

**Verified-By:** test

### SPEC-018-AC4 — Text and status colors meet WCAG AA

**Given** the design token palette in light and dark appearance  
**When** contrast ratios are computed  
**Then** body text and status indicators meet at least 4.5:1 and 3:1 respectively.

**Verified-By:** test

## Out of scope

- Full screen-reader narration of streaming tokens (streaming announcements may be throttled).
- Localization beyond English.

## Notes

Token contrast tests are pure math over `DesignTokens`; no screenshot dependency.
