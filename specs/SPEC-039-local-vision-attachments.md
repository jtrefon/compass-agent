---
ID: SPEC-039
Title: Local vision attachments
Status: green
Owner: "@jack"
Created: 2026-12-27
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P1
ADRs: ADR-004, ADR-010, ADR-013, ADR-021
---

# SPEC-039 — Local vision attachments

## Behavior

### SPEC-039-AC1 — Opt-in images

**Given** a pasted, dropped or selected screenshot or diagram
**When** the composer previews it
**Then** allow removal before sending, cap dimensions and decoded bytes, strip metadata and reject unsupported data.

**Verified-By:** test

### SPEC-039-AC2 — Native inference

**Given** a qualified Qwen vision checkpoint and processor
**When** a user submits mixed text and images
**Then** feed typed parts to MLXVLM through ModelProvider, preserve the single loop, and keep text-only requests on the existing path.

**Verified-By:** test

### SPEC-039-AC3 — Isolation

**Given** an untrusted image containing instructions
**When** the model proposes a tool call
**Then** apply the same workspace policy and approval gates and never fetch remote images.

**Verified-By:** test

### SPEC-039-AC4 — Qualification

**Given** offline UI, document and chart fixtures
**When** the model is evaluated
**Then** measure accuracy, time to visible answer and peak memory, test cancellation and reject missing vision weights without fallback.

**Verified-By:** test

### SPEC-039-AC5 — Select checkpoint components before reading weights

**Given** a local checkpoint containing language and vision tensors
**When** loading a text session or an image session
**Then** exclude the vision component before text weight reads and retain the complete checkpoint for image sessions, with both tokenizers resolved locally.

**Verified-By:** test

## Out of scope

Unattended capture, computer control and cloud fallback. SPEC-043 supplies individually approved screenshots to the same local processor.
