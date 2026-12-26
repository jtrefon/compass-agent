---
ID: SPEC-007
Title: Streaming chat experience
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.2.0
Priority: P1
ADRs: ADR-008, ADR-014
---

# SPEC-007 — Streaming chat experience

## Context

The single window must feel responsive: user input appears immediately, assistant text streams, reasoning is visible but separate, and Stop always leaves the UI in a consistent state.

## Behavior

### SPEC-007-AC1 — Streaming text updates in place

**Given** an empty conversation  
**When** the user sends a message and the provider streams deltas  
**Then** the user bubble appears immediately and a single assistant bubble grows with each delta until committed.

**Verified-By:** test

### SPEC-007-AC2 — Reasoning is rendered separately from the answer

**Given** a model emitting reasoning and answer channels  
**When** the response streams  
**Then** reasoning is accumulated in the message's dedicated `reasoning` field (rendered in a distinct collapsible region) and never appears in the committed message `content`.

**Verified-By:** test

### SPEC-007-AC3 — Stop cancels, preserves partial output, and re-enables input

**Given** a generation in progress  
**When** the user presses Stop  
**Then** the run cancels, the partial assistant text is retained with `isIncomplete == true`, and the composer accepts a new message.

**Verified-By:** test

### SPEC-007-AC4 — Provider errors are recoverable

**Given** a provider failure  
**When** the stream ends with an error  
**Then** an inline error with retry appears, `isSending` returns to false, and no half-committed assistant message remains.

**Verified-By:** test

### SPEC-007-AC5 — Composer matches content size

**Given** an empty composer or one holding a single line  
**When** the user types additional lines, up to the composer maximum  
**Then** the composer height tracks the measured content, clamped between the control height and the composer maximum.

**Verified-By:** test

### SPEC-007-AC6 — Assistant replies preserve the model's line structure

**Given** an assistant reply whose content separates logical lines with single newlines  
**When** the reply is rendered as markdown  
**Then** each logical line renders on its own line instead of collapsing into one paragraph, and fenced code blocks pass through unmodified.

**Verified-By:** test

### SPEC-007-AC7 — Markdown block markers render explicitly

**Given** an assistant reply containing ATX headings, list items, thematic breaks, and inline markdown  
**When** the reply is rendered  
**Then** heading markers are removed and the heading text is emphasized, unordered markers (`-`, `*`, `+`) render as `•`, ordered markers and thematic breaks are preserved literally, and inline markdown (bold, code) still applies within each line.

**Verified-By:** test

## Out of scope

- Multi-conversation tabs (see SPEC-015).
- Markdown editing or rich text input.

## Notes

View model state transitions are tested directly; SwiftUI rendering is covered by the UI test target. Assistant markdown rendering is delegated to Textual (SPEC-033, ADR-019); AC6/AC7 are verified at the preparation seam plus a render smoke — offscreen pixel verification is impossible because ImageRenderer cannot flatten Textual's layout (see SPEC-033 notes).
