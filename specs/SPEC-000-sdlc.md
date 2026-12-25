---
ID: SPEC-000
Title: Spec-driven SDLC and anti-slop CI gates
Status: green
Owner: "@jack"
Created: 2026-12-25
Verified: 2026-12-25
Target-Version: 0.1.0
Priority: P0
ADRs: ADR-011, ADR-012, ADR-013, ADR-014
---

# SPEC-000 — Spec-driven SDLC and anti-slop CI gates

## Context

Compass IDE's biggest failure mode was architectural drift: three generations of agent engine, stale `AGENTS.md`/`ARCHITECTURE.md`, duplicate planning systems, and dead compatibility layers — all while tests were green. This spec defines the process gates that prevent the same decay in Compass Agent.

## Behavior

### SPEC-000-AC1 — Every acceptance criterion is traceable to a verifier

**Given** any spec under `specs/`  
**When** `Scripts/spec-check.sh` runs  
**Then** every `SPEC-NNN-ACk` maps to at least one `// spec:` test annotation or a `Verified-By: script:<path>` verifier, and every `// spec:` annotation references an existing AC.

**Verified-By:** script:Scripts/spec-check.sh

### SPEC-000-AC2 — Generated context and traceability never drift

**Given** the repository at any commit  
**When** CI runs `Scripts/context-pack.sh --check` and `Scripts/spec-check.sh --check`  
**Then** `docs/CONTEXT.md` and `docs/TRACEABILITY.md` byte-match fresh generation, so stale documentation fails the build.

**Verified-By:** script:Scripts/context-pack.sh

### SPEC-000-AC3 — Architecture and concurrency invariants are mechanically enforced

**Given** any change under `Sources/` or `Tests/`  
**When** `Scripts/guardrails.sh` runs  
**Then** it fails on singletons, global event buses, legacy Compass symbols, project-directory state (`.ide`), `@unchecked Sendable`, `nonisolated(unsafe)`, unsafe casts, and a deployment target below macOS 27.

**Verified-By:** script:Scripts/guardrails.sh

### SPEC-000-AC4 — Duplicate code beyond the token threshold is rejected

**Given** two or more code fragments in `Sources/` or `Tests/` sharing a normalized token sequence at or above the configured threshold  
**When** `Scripts/clone-check.sh` runs PMD CPD with Swift  
**Then** the gate fails and prints the duplicate locations.

**Verified-By:** script:Scripts/clone-check.sh

### SPEC-000-AC5 — Dead code is rejected

**Given** a declaration, import, parameter, or conformance in the app target that no entry point or test reaches  
**When** `Scripts/dead-code.sh` runs `outskirts scan`  
**Then** the gate fails unless the declaration carries a justified `// outskirts:ignore` annotation.

**Verified-By:** script:Scripts/dead-code.sh

### SPEC-000-AC6 — Coverage is enforced by ratchet and per-file floors

**Given** a test run with code coverage enabled  
**When** `Scripts/coverage.sh` parses the `.xcresult` coverage report  
**Then** it fails if overall coverage is below the phase floor, if any file drops below its committed baseline, if any new source file is below its class floor, or if `cov:ignore` count increased.

**Verified-By:** script:Scripts/coverage.sh

### SPEC-000-AC7 — Behavior changes land test-first

**Given** a PR or commit range with `feat:` or `fix:` commits  
**When** `Scripts/red-green.sh` inspects the commit range  
**Then** it fails unless tests were added/changed and pass, and either the first test-touching commit fails against its parent test set (verified when compilable) or the change is structured as a test-only commit followed by an implementation commit.

**Verified-By:** script:Scripts/red-green.sh

### SPEC-000-AC8 — Secrets and dependency drift are rejected

**Given** the repository and its lockfiles  
**When** `Scripts/deps-check.sh` and `gitleaks` run  
**Then** unknown SPM dependency roots, vendored source without an ADR, and detected secrets fail the pipeline.

**Verified-By:** script:Scripts/deps-check.sh

### SPEC-000-AC9 — Local preflight mirrors CI

**Given** a developer checkout  
**When** `./Scripts/preflight.sh` runs  
**Then** it executes the same fast gates as CI in deterministic order and exits non-zero on the first failure; `./Scripts/install-hooks.sh` installs pre-commit and commit-msg hooks invoking the fast subset.

**Verified-By:** script:Scripts/preflight.sh

### SPEC-000-AC10 — No new stubs or placeholder implementations

**Given** any source file under `Sources/`  
**When** `Scripts/guardrails.sh` runs  
**Then** explicit not-implemented placeholders fail unless the file is listed in the shrink-only `Scripts/stub-allowlist.txt`, and stale allowlist entries fail so the allowlist can only get smaller.

**Verified-By:** script:Scripts/guardrails.sh

## Out of scope

- Choosing specific CI vendors beyond GitHub Actions.
- Release signing/notarization pipeline (covered by a future release spec).
- Performance budgets (covered by a future benchmark spec).

## Notes

Thresholds live in `docs/ANTI_SLOP.md` and `docs/COVERAGE_POLICY.md`; changing them requires an ADR update in `docs/DECISIONS.md`.
