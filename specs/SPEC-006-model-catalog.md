---
ID: SPEC-006
Title: Local model catalog and downloads
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.2.0
Priority: P0
ADRs: ADR-003, ADR-007
---

# SPEC-006 — Local model catalog and downloads

## Context

Model weights are multi-GB and must be downloaded on demand into Application Support, never bundled or written into a workspace. `ModelCatalog` currently exposes a single pinned default.

## Behavior

### SPEC-006-AC1 — The default model spec is pinned and validated

**Given** a fresh install  
**When** the catalog is read  
**Then** it exposes exactly one default model spec with id, display name, context length, and tool-call format, and a malformed spec fails fast at startup.

**Verified-By:** test

### SPEC-006-AC2 — Missing model files are downloaded with progress

**Given** the pinned model is absent  
**When** `ensureModelAvailable` runs  
**Then** files download into `Application Support/Compass Agent/models/` and progress events are reported to the caller.

**Verified-By:** test

### SPEC-006-AC3 — Cached model works offline and corrupt files are re-fetched

**Given** a complete model cache and no network connection  
**When** the model is loaded  
**Then** loading succeeds offline without network requests.

**Given** a truncated weight file in the cache  
**When** the model is loaded  
**Then** the downloader detects the mismatch, re-fetches that file, and surfaces download errors without crashing.

**Verified-By:** test

### SPEC-006-AC4 — Model storage never touches the workspace

**Given** any download or cache operation  
**When** paths are resolved  
**Then** all writes stay under Application Support and no file is created inside the open workspace.

**Verified-By:** test

## Out of scope

- Model marketplace, user-supplied model ids, or fine-tuning.
- Bundling weights in the app binary.

## Notes

Download concurrency and retry policy are implementation details bounded by a single in-flight task per file. Available-memory validation before claiming a model is available belongs to SPEC-030.
