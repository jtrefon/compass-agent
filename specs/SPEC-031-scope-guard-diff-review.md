---
ID: SPEC-031
Title: Minimal-change scope guard and diff review
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P1
ADRs: ADR-006, ADR-008
---

# SPEC-031 — Minimal-change scope guard and diff review

## Context

Public complaint analyses show scope overreach (≈9–10% of agent failures are "expands scope beyond what was requested") and unwanted aggressive changes as top trust destroyers, alongside unreadable approval prompts. Agents also overstate success. Compass Agent makes changes reviewable and keeps the model honest about what it actually did and verified.

## Behavior

### SPEC-031-AC1 — Every mutating turn produces a reviewable diff summary

**Given** a turn that modified files  
**When** the turn commits  
**Then** the transcript includes a per-file unified diff summary (additions/deletions and changed hunks) generated from actual before/after snapshots, grouped in one review card in the UI.

**Verified-By:** test

### SPEC-031-AC2 — Out-of-scope file changes require confirmation

**Given** a turn whose declared intent (user request + approved plan files) names a set of paths  
**When** the model attempts to write or edit a path outside that set  
**Then** the executor requests explicit approval naming the new path and reason before the mutation runs; within-scope writes follow the normal permission policy.

**Verified-By:** test

### SPEC-031-AC3 — Change claims are verified against evidence

**Given** a model final answer that claims files changed or tests passed  
**When** the answer is committed  
**Then** the committed summary is checked against tool-result evidence: claims of test success require an executed command with exit code 0, and file-change claims must match the actual diff ledger; unverifiable claims are flagged in the transcript rather than silently accepted.

**Verified-By:** test

### SPEC-031-AC4 — One review surface handles approval and diff evidence

**Given** pending approvals and completed file changes in a turn  
**When** the user reviews the turn  
**Then** they can inspect all pending approvals in one batch with per-item toggles, see the exact command/path and risk summary, and confirm or deny the whole batch with one action.

**Verified-By:** test

## Out of scope

- Automatic reverting of out-of-scope changes (undo is SPEC-022).
- LLM-as-judge verification of code correctness.

## Notes

Scope is computed deterministically from the user prompt's referenced paths plus paths in the approved plan; when no paths are named, the session's workspace-write permission policy governs and this guard is a no-op. Evidence checks are pure functions over tool results and the ledger.
