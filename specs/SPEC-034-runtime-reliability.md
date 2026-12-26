---
ID: SPEC-034
Title: Runtime reliability
Status: green
Owner: "@jack"
Created: 2026-12-26
Verified: 2026-12-26
Target-Version: 0.2.1
Priority: P0
ADRs: ADR-004, ADR-014
---

# SPEC-034 — Runtime reliability

## Behavior

### SPEC-034-AC1 — Validate declarations

**Given** a tool schema\
**When** the executor validates arguments\
**Then** reject null, invalid enums, unknown types and unrepresentable integers, even with extra keys allowed.

**Verified-By:** test

### SPEC-034-AC2 — Bound file reads

**Given** a workspace path\
**When** read runs\
**Then** only regular UTF-8 files are read, in cancellable chunks up to 1 MiB scanned and 64 KiB returned including header, with explicit range guidance on overflow.

**Verified-By:** test

### SPEC-034-AC3 — Stop pending work

**Given** a stream or approval\
**When** Stop is pressed\
**Then** withdraw approval, cancel the task, preserve partial text and prevent execution after cancellation and classify provider cancellation as cancelled in diagnostics.

**Verified-By:** test

### SPEC-034-AC4 — FIFO by arrival

**Given** a held slot\
**When** two waiters enqueue in confirmed order\
**Then** release them in that order without timing assumptions.

**Verified-By:** test

### SPEC-034-AC5 — Release provenance

**Given** benchmark data\
**When** the gate runs\
**Then** require a clean matching Git revision, Release configuration and positive finite core metrics.

**Verified-By:** script:Scripts/benchmark.sh

### SPEC-034-AC6 — Representative measurements

**Given** the installed model\
**When** the gated benchmark runs\
**Then** verify a real read call, distinguish answer latency, sample footprint during generation and replay 20 turns with actual assistant and tool history.

**Verified-By:** script:Scripts/benchmark.sh

## Out of scope

Computer control and additional agent loops.
