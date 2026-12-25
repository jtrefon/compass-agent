---
ID: SPEC-013
Title: Risk-based permission policy and approval UX
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.4.0
Priority: P0
ADRs: ADR-006, ADR-016
---

# SPEC-013 — Risk-based permission policy and approval UX

## Context

Public evidence shows approval prompts fail at both extremes: users click through 93–97% of prompts, catch only 13.6% of dangerous commands in a controlled test (dropping to ~5% after 50 prompts), and many enable "YOLO mode" to escape prompt volume. Meanwhile prompts often show unreadable multi-line shell pipelines. Compass Agent asks **less often and better**: auto-run what is provably contained, and make the remaining prompts plain-language, risk-explained, and batchable.

## Behavior

### SPEC-013-AC1 — Tier and risk policy is enforced centrally

**Given** any tool call  
**When** `ApprovalController` evaluates it  
**Then** `.readOnly` auto-approves (subject to SPEC-028 sensitive paths), `.workspaceWrite` follows the session setting, and `.shell` is auto-allowed only when classified `contained` **and** the session allows contained shell; otherwise it requires explicit approval.

**Verified-By:** test

### SPEC-013-AC2 — Approvals explain risk in plain language with safe defaults

**Given** a pending approval  
**When** the prompt is shown  
**Then** it displays the tool name, tier, exact command or arguments, a plain-language summary of what it will do, the affected paths, and highlights destructive or network-capable segments; dismissing denies and Deny is the default focused action. Multi-line pipelines are rendered as a structured command breakdown, not a raw unreadable blob.

**Verified-By:** test

### SPEC-013-AC3 — Every decision, automatic or human, is audited

**Given** any permission decision (auto-approved contained command, human allow, human deny)  
**When** the decision is made  
**Then** an NDJSON trace record captures timestamp, tool name, tier, risk classification, reason, duration, and outcome with secrets redacted.

**Verified-By:** test

### SPEC-013-AC4 — Session toggles reset and never widen silently

**Given** the session setting allowing workspace writes or contained shell  
**When** the conversation ends, a new workspace is opened, or the app relaunches  
**Then** the toggles reset to their safe defaults and never affect `.shell` commands classified `elevated` or sensitive-path access.

**Verified-By:** test

### SPEC-013-AC5 — Batch approval keeps decisions reviewable

**Given** a turn with multiple pending tool calls  
**When** approval is requested  
**Then** all pending items are presented in one review sheet with per-item allow/deny toggles and one confirm action; approving the batch records each item's individual decision in the audit trace.

**Verified-By:** test

## Out of scope

- Persistent "always allow this exact command" grants are deferred until a dedicated spec/ADR; defaults are per-conversation.
- LLM-generated risk explanations; summaries are deterministic from command structure and path policy.

## Notes

Approval fatigue is a security problem, not a UX nicety: tests assert that a routine contained workflow (read → edit → `swift test`) requires zero prompts when the session toggle is on, while an elevated command always prompts.
