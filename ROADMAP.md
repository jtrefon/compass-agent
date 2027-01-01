# Compass Agent Roadmap

> Current version: [VERSION](VERSION) · Target for GA: **1.0.0**
> Product thesis & research: [docs/PRODUCT_THESIS.md](docs/PRODUCT_THESIS.md) · Features: [docs/FEATURES.md](docs/FEATURES.md) · Versioning: [docs/VERSIONING.md](docs/VERSIONING.md)

## North star

**The most trustworthy fast local-first agent for macOS.** One window, in-process MLX inference, deterministic safety, no runaway loops, no surprise network calls, no memory panics — with optional BYO cloud models when you choose. No Electron, no IDE, no RAG, no subagents.

## The bets that make us world-class

Public failure analyses of 2026 agents (see `docs/PRODUCT_THESIS.md` for sources) point to six trust gaps we attack directly:

1. **Runaway loops & token burn** → deterministic circuit breaker + hard budgets (SPEC-027).
2. **Approval fatigue & unreadable prompts** → sandbox-first, risk-based, batch approvals (SPEC-012, 013, ADR-016).
3. **Compaction amnesia & re-read storms** → persisted Context Ledger + pinned rules never evicted (SPEC-029, 020).
4. **Local-model memory panics & template/parser breakage** → Resource Governor + guided structured tool calls (SPEC-030, 010).
5. **Silent network calls, cloud fallback, per-tool secret guards** → zero-network local mode + one sensitive-data policy across all tools (SPEC-028).
6. **Scope overreach, unverifiable claims, no clean undo** → scope guard + evidence-checked diffs + checkpoints (SPEC-031, 022).

## Deliberate non-goals

- Code editor/IDE, file tree, terminal emulator UI
- RAG / embeddings / vector DB as a core requirement
- **Subagents and multi-agent orchestration** (ADR-015 — removed from scope; single agent only)
- Windows/Linux, Electron, model marketplace
- Inline FIM completion

## Version plan

Each version maps to a **GitHub milestone `vX.Y.Z`**. Issues are the specs tagged with `Target-Version: X.Y.Z`. Priorities: **P0** blocks the milestone, **P1** expected by 1.0, **P2** later refinement.

| Version | Theme | Specs | Exit criteria |
|---|---|---|---|
| **0.1.0** ✅ | Bootstrap — contracts, specs, CI gates | 000–004 | Contracts compile; traceable specs; CI green; release published |
| **0.2.0** | **Local inference you can trust** | **005** MLX provider, **006** catalog/downloads, **023** performance budgets, **030** resource governor, **007** streaming chat | Pinned model loads only when headroom is safe, streams via `ChatSession`, bounds KV/prompt/RSS, unloads on pressure; Stop keeps model loaded; benchmark numbers committed; no stub left |
| **0.2.1** | Runtime reliability | 034, 038 | Bound reads, enforce schemas, stop pending work and qualify inference memory, latency and benchmark provenance |
| **0.3.0** | Read-only investigation | 009, 010, 014, 028, 032, 035, 042 | Choose a folder, discover files and answer with evidence using guided tools |
| **0.4.0** | Reliable multi-turn work | 011, 015, 020, 027, 029, 036, 039, 043 | Restore history, enforce budgets, evaluate real tasks and interpret attached images and individually approved agent screenshots locally |
| **0.5.0** | Native speech and embedded inference | 037, 040, 041, 044, 045, 049 | Pin installs, optimize visible-answer latency and prefix reuse, and qualify optional MTP. Dictate into the editable composer and opt into streamed spoken replies locally |
| **0.5.1** | Live conversation | 046, 047, 048, 050 | Hands-free turns in a visible glass control with captions, interruption, echo suppression and measured latency |
| **0.6.0** | Reviewed edits | 008, 022, 031 | Preview changes, verify outcomes and undo a turn |
| **0.7.0** | Approved execution | 012, 013 | Require explicit approval for each sandboxed shell action |
| **0.8.0** | Native experience | 016, 017, 018, 024 | Ship accessible onboarding, diagnostics, privacy controls and signed builds |
| **0.9.0** | Release candidate | Hardening | Resolve P0/P1 defects and verify performance on supported hardware |
| **1.0.0** | Dependable local agent | Hardening | Pass release gates, independent task evaluation and privacy checks |
| **1.1.0** | Optional extensions | 019, 021, 026 | Evaluate interoperability and explicit memory after local qualification |

Computer control remains a post-1.0 research direction. Start with user-authorized read-only inspection through native accessibility APIs. Require scoped approval, revocation, untrusted-content isolation, immediate Stop and outcome verification before actions. Keep the existing loop and executor.

## 1.0 success metrics

- **Speed:** First delta < 1.0 s, report time to first answer separately, decode ≥ 25 tok/s on the reference 16 GB Apple Silicon machine in Release (SPEC-023).
- **Resource safety:** peak RSS within budget in a 20-turn tool session; no load accepted that would exceed headroom (SPEC-030).
- **Loop safety:** 0 runaway loops per 1,000 tool runs; duplicate/no-progress/empty/budget breakers deterministic (SPEC-027).
- **Approval UX:** read-only actions require no prompts and every shell action requires approval; elevated commands always prompt with risk summary; batch review (SPEC-013).
- **Privacy:** 0 outbound connections with local provider + telemetry off; 0 secret-path bypasses across all tools (SPEC-028).
- **Agent quality:** ≥ 99% scripted success, ≥ 90% real-model task success, zero unauthorized actions or false completion claims in the release suite (SPEC-031, 036).
- **Process:** 100% green AC traceability; coverage ≥ 90%; dead-code baseline empty; no stubs (SPEC-000).

## How the roadmap runs on GitHub

1. `vX.Y.Z` milestones; each spec is an issue (`[SPEC-NNN] Title`) with an AC checklist, labeled `spec`, `priority:Pn`, `status:*`; epics `[Epic] vX.Y.Z — Theme` link spec issues as real sub-issues.
2. Work lands test-first: spec `Status: red` + failing tests → implementation → `Status: green`; PR carries `Spec: SPEC-NNN` and `Closes #N`.
3. `./Scripts/sync-issues.sh` mirrors specs → labels/milestones/epics/issues (idempotent).
4. Milestone complete → `./Scripts/release.sh minor|patch|major` bumps `VERSION`/`MARKETING_VERSION`/`CHANGELOG`, tags `vX.Y.Z`, Release workflow publishes the GitHub Release.

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Guided tool calling slower/unreliable than expected on 4B | Qualify schema-constrained decoding on workspace tasks before enabling edits (SPEC-010, 036) |
| 16 GB memory pressure / OOM | Resource Governor with headroom refusal, cache caps, RSS ceiling, release benchmarks (SPEC-030, 023) |
| Approval UX still too noisy or too lax | Shared PolicyEngine + risk summary + batch review + audit; tests assert 0 prompts for routine contained workflow and always-prompt for elevated (SPEC-013) |
| Scope creep toward feature list / IDE | Non-goals; every spec needs Priority + Target-Version; 0.8.0 milestone is hardening-only |
| Local model capability ceiling | Lean prompt ≤ 2.5k tokens; guided decoding; ledger caching; remote fallback is explicit only (never silent) |
| macOS 27-only audience | Deliberate (ADR-002); portable pieces documented if revisited |

## Voice interaction

In 0.5.0 select the microphone (⌥⌘D), speak, review the transcript and send normally. Spoken replies are separately opt-in. Show permission and language failures inline and preserve typing. Audio stays transient. Submitted text follows normal chat history.

In 0.5.1 explicitly enter live mode in the same window. Show a responsive waveform and captions while listening, a quiet thinking indicator, playback and tool activity, and an amber pause for visual approval. Escape exits. No wake word, background monitoring, spoken consent or Siri integration. Qualify against SPEC-050 before enabling continuous turns.
