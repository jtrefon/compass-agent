---
ID: SPEC-033
Title: Rich markdown rendering for assistant replies
Status: green
Owner: "@jack"
Created: 2026-12-26
Verified: 2026-12-26
Target-Version: 0.2.0
Priority: P2
ADRs: ADR-019
---

# SPEC-033 — Rich markdown rendering for assistant replies

## Context

Assistant replies are model-authored markdown: headings, lists, tables, fenced code, image links. SPEC-007-AC6/AC7 fixed line structure and literal markers with an in-house renderer, but the product needs richer presentation: syntax-highlighted code, media, and styled tables — the baseline of a local coding assistant's chat UI. A hand-rolled highlighter plus media pipeline is a project in itself; ADR-019 adopts Textual (MIT, Swift 6, macOS 15+, Foundation-parser-based block views, Prism highlighting, attachment images), the actively maintained successor to MarkdownUI.

## Behavior

### SPEC-033-AC1 — Block-structured rendering

**Given** an assistant reply containing headings, nested lists, blockquotes, and tables  
**When** the reply is rendered in the transcript  
**Then** each block type renders as its own styled view (heading hierarchy, nested markers, quote bar, table grid) and no block content glues into one paragraph.

**Verified-By:** test

### SPEC-033-AC2 — Syntax-highlighted code blocks

**Given** a fenced code block with a language hint  
**When** it is rendered  
**Then** tokens are highlighted per the app theme, the block is monospaced and selectable, and an unknown or missing language degrades to plain monospace without error.

**Verified-By:** test

### SPEC-033-AC3 — Media attachments are https-only

**Given** image links in a reply  
**When** the reply is rendered  
**Then** https images load inline with alt-text fallback on failure, while non-https URLs (http, file, relative) are rewritten to their alt text before rendering; model output is untrusted, so no markdown-triggered local or cleartext fetches occur.

**Verified-By:** test

### SPEC-033-AC4 — Streaming degradation

**Given** a mid-stream reply with an unclosed fence or truncated markdown  
**When** it is rendered per delta  
**Then** rendering is best-effort: incomplete syntax degrades to inline or plain text, no crash or stuck UI occurs, and the committed reply renders fully.

**Verified-By:** test

## Out of scope

- User-authored bubbles (they stay plain text).
- Video or audio playback; static and animated images only.
- Custom user themes beyond the app theme.
- Local-filesystem images from markdown (privacy and path containment).

## Notes

- Adopts the Textual dependency (ADR-019); pinned via the Xcode package reference and deps-check. Transitive runtime deps: swift-concurrency-extras and swiftui-math; snapshot-testing is test-only and never linked into the app.
- Replaces `ChatMarkdown` and its tests in the same change (dead-code invariant 13); coverage ratchet watched in preflight.
- Streaming re-parses the whole reply per delta; a view-level debounce is a follow-up AC only if profiling shows cost.
- Theme colors are explicit palette constants (not system accent) so rendering is deterministic in tests; accessibility scaling cross-references SPEC-018 and is not re-tested here.
- Textual's text layout does not flatten offscreen (ImageRenderer yields a placeholder for `StructuredText`), so unit tests verify the preparation pipeline, the highlighter theme configuration, and a render-wiring smoke; visual verification of blocks, highlighting, and media happens in the app.
