# Compass Agent Roadmap

> Current version: **0.1.0** (bootstrap) · Target for GA: **1.0.0**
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
| **0.3.0** | **Rock-solid agent core** | **008** write/edit, **009** search, **010** guided tool calls, **011** conversation auto-save, **027** run budgets & loop breaker, **029** context ledger | Guided tool loop drives `read`/`write`/`edit`/`search`; duplicate calls & no-progress stop deterministically; compaction preserves ledger & pinned rules; scripted multi-tool harness green |
| **0.4.0** | **Safe by default & daily driver** | **012** sandboxed shell, **013** risk-based approvals, **014** workspace picker, **015** history sidebar, **028** sensitive-data guard & zero-network, **031** scope guard & diff review | Contained shell auto-runs in sandbox when toggled; elevated prompts explain risk; `.env`/secret policy identical across every tool; zero outbound connections tested; batch approvals; scope guard + evidence checks |
| **0.5.0** | **Beta polish & distribution** | **016** signing/notarization, **017** trace viewer, **018** accessibility & keyboard | Signed/notarized/stapled DMG matching `VERSION`; redacted trace export; VoiceOver + shortcuts + WCAG AA |
| **0.6.0** | **Context & interoperability** | **019** remote BYO provider, **020** project instructions & compaction, **021** MCP client | Remote provider same loop (Keychain keys); `AGENTS.md`/`COMPASS.md` + pinned rules; MCP tools through the same policy engine |
| **0.7.0** | **Trust & memory** | **022** checkpoints & turn undo, **024** privacy telemetry, **026** curated project memory | Undo restores turn snapshots with non-revertible warnings; telemetry opt-in offline-by-default; explicit notes only |
| **0.8.0** | **Beta hardening & dogfooding** | No new scope — only P1/P2 bug-fix ACs and external dogfooding fixes | Daily-driver dogfooding; all P0 green; zero runaway loops in harness; baselines burned down |
| **0.9.0** | **Release candidate** | Hardening only | All P0/P1 specs green; coverage ≥ 90%; benchmarks within budget; docs complete |
| **1.0.0** | **General availability** | GA gate | Notarized release, stable conversation/ledger format, zero open P0/P1 defects, full gate green |

## 1.0 success metrics

- **Speed:** TTFT < 1.0 s, decode ≥ 25 tok/s on the reference 16 GB Apple Silicon machine in Release (SPEC-023).
- **Resource safety:** peak RSS within budget in a 20-turn tool session; no load accepted that would exceed headroom (SPEC-030).
- **Loop safety:** 0 runaway loops per 1,000 tool runs; duplicate/no-progress/empty/budget breakers deterministic (SPEC-027).
- **Approval UX:** routine contained workflow requires 0 prompts with session toggle on; elevated commands always prompt with risk summary; batch review (SPEC-013).
- **Privacy:** 0 outbound connections with local provider + telemetry off; 0 secret-path bypasses across all tools (SPEC-028).
- **Agent quality:** ≥ 95% scripted harness success; real-weight nightly smoke passes; evidence-checked summaries (SPEC-023, 031).
- **Process:** 100% green AC traceability; coverage ≥ 90%; dead-code baseline empty; no stubs (SPEC-000).

## How the roadmap runs on GitHub

1. `vX.Y` milestones; each spec is an issue (`[SPEC-NNN] Title`) with an AC checklist, labeled `spec`, `priority:Pn`, `status:*`; epics `[Epic] vX.Y — Theme` link spec issues as real sub-issues.
2. Work lands test-first: spec `Status: red` + failing tests → implementation → `Status: green`; PR carries `Spec: SPEC-NNN` and `Closes #N`.
3. `./Scripts/sync-issues.sh` mirrors specs → labels/milestones/epics/issues (idempotent).
4. Milestone complete → `./Scripts/release.sh minor|patch|major` bumps `VERSION`/`MARKETING_VERSION`/`CHANGELOG`, tags `vX.Y.Z`, Release workflow publishes the GitHub Release.

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Guided tool calling slower/unreliable than expected on 4B | Timeboxed 0.2.0 spike before UI work; benchmark + validity thresholds; optional remote provider same loop (SPEC-019) |
| 16 GB memory pressure / OOM | Resource Governor with headroom refusal, cache caps, RSS ceiling, release benchmarks (SPEC-030, 023) |
| Approval UX still too noisy or too lax | Shared PolicyEngine + risk summary + batch review + audit; tests assert 0 prompts for routine contained workflow and always-prompt for elevated (SPEC-013) |
| Scope creep toward feature list / IDE | Non-goals; every spec needs Priority + Target-Version; 0.8.0 milestone is hardening-only |
| Local model capability ceiling | Lean prompt ≤ 2.5k tokens; guided decoding; ledger caching; remote fallback is explicit only (never silent) |
| macOS 27-only audience | Deliberate (ADR-002); portable pieces documented if revisited |
