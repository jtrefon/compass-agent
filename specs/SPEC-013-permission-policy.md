---
ID: SPEC-013
Title: Permission policy and approval UI
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-006, ADR-008
---

# SPEC-013 — Permission policy and approval UI

## Context

Permission tiers exist in the domain and executor, but the policy surface (session toggles, approval presentation, audit records) is not yet defined end to end.

## Behavior

### SPEC-013-AC1 — Tier policy is enforced centrally

**Given** any tool call  
**When** `ApprovalController` evaluates it  
**Then** `.readOnly` auto-approves, `.workspaceWrite` follows the session setting, and `.shell` always requires an explicit interactive approval.

**Verified-By:** test

### SPEC-013-AC2 — Approval UI shows exact intent with safe defaults

**Given** a pending approval  
**When** the sheet appears  
**Then** it shows tool name, tier, and exact arguments/command; dismissing it denies, and Deny is the default focused action.

**Verified-By:** test

### SPEC-013-AC3 — Every approval decision is audited

**Given** an approval or denial  
**When** the decision is made  
**Then** an NDJSON trace record captures timestamp, tool name, tier, decision, and duration with secrets redacted.

**Verified-By:** test

### SPEC-013-AC4 — Workspace-write toggle is scoped and reset

**Given** the session setting allowing workspace writes without prompts  
**When** the conversation ends or the app relaunches  
**Then** the toggle resets to approval-required and never affects shell-tier calls.

**Verified-By:** test

## Out of scope

- Persistent per-tool allowlists across launches.
- OS App Sandbox migration.

## Notes

`ApprovalRequest` gains only the fields the UI actually reads; no speculative metadata.
