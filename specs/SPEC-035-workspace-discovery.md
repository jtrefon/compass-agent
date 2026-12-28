---
ID: SPEC-035
Title: Workspace discovery
Status: green
Owner: "@jack"
Created: 2026-12-26
Verified: 2026-12-27
Target-Version: 0.3.0
Priority: P0
ADRs: ADR-004, ADR-014
---

# SPEC-035 — Workspace discovery

## Behavior

### SPEC-035-AC1 — List

**Given** a selected workspace\
**When** list is called\
**Then** return bounded sorted relative entries with pagination and containment.

**Verified-By:** test

### SPEC-035-AC2 — Capabilities

**Given** a registered tool set\
**When** chat opens\
**Then** offer only supported suggestions and prompt guidance.

**Verified-By:** test

### SPEC-035-AC3 — Evidence

**Given** an unfamiliar fixture\
**When** asked to explain its structure\
**Then** discover and cite verified paths and say when evidence is missing.

**Verified-By:** test

## Out of scope

Computer control and additional agent loops.

Pages contain at most 50 entries sorted by name with an integer offset. Hide excluded build, metadata and sensitive entries and skip symlinks. Folder selection is explicit. Chat starts with no registered workspace tools.
