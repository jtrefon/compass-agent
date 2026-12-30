---
ID: SPEC-043
Title: Agent-initiated screenshots
Status: green
Owner: "@jack"
Created: 2026-12-29
Verified: 2026-12-29
Target-Version: 0.4.0
Priority: P1
ADRs: ADR-021
---

# SPEC-043 — Agent-initiated screenshots

### SPEC-043-AC1 — One approval per frame

**Given** a workspace and a structured take_screenshot call
**When** ToolExecutor validates the empty argument schema
**Then** require fresh approval before listing targets or capturing, deny by default and prevent the model from choosing a target.

**Verified-By:** test

### SPEC-043-AC2 — Explicit scope

**Given** approval and macOS permission
**When** the user chooses a window, display or bounded region of a display
**Then** capture just one frame with ScreenCaptureKit, fail closed on cancellation or invalid scope and never broaden the target.

**Verified-By:** test

### SPEC-043-AC3 — Ephemeral observation

**Given** a captured frame
**When** the loop consumes the tool result
**Then** pass normalized pixels to local vision as untrusted input and exclude image data from JSONL and traces.

**Verified-By:** test

## Out of scope

Continuous recording, remote transmission, keyboard and pointer control.
