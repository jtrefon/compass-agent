# Compass Agent Roadmap

> Current version: **0.1.0** (bootstrap) · Target for GA: **1.0.0**
> Versioning & release rules: [docs/VERSIONING.md](docs/VERSIONING.md) · Feature detail: [docs/FEATURES.md](docs/FEATURES.md)

## North star

**The fastest, most trustworthy local-first agent for macOS.** One window, built-in on-device inference, explicit permissions, and an audit trail — with optional BYO cloud models when you want them. No Electron, no IDE, no data leaving your Mac unless you ask.

## Where we win (and where we merely reach parity)

| Dimension | Market baseline (2026 agents) | Compass Agent position |
|---|---|---|
| **Built-in inference** | Codex/Claude/Cursor are cloud-first; local models are bring-your-own server or IDE plugin | **Win:** in-process MLX, Apple Silicon-native, zero setup beyond a one-time model download; works offline |
| **Privacy / data locality** | Prompts and repo context sent to vendor by default | **Win:** local model default, explicit remote opt-in, keys in Keychain, redacted local traces |
| **Tool-call reliability** | Free-text tool markup parsed with regex/repair heuristics | **Win:** grammar-constrained structured decoding (`MLXGuidedGeneration`); invalid calls rejected before execution — no parser heuristics |
| **Safety model** | Varies; often allow-all shell or coarse ask/auto modes | **Win:** 3-tier permissions + Seatbelt-sandboxed shell + clean environment + per-call audit trail from day one |
| **Spec-driven quality / auditability** | Opaque vendor releases; regressions common | **Win:** every behavior traced to a spec AC and a test; public CI gates against dead code, clones, coverage regression |
| **MCP** | Expected parity feature | **Parity by 0.6.0** mapped into the same permission tiers and executor |
| **Undo / checkpoints** | Some editors offer turn-level revert | **Parity by 0.7.0** with explicit non-revertible shell side-effect reporting |
| **Context & memory** | Project instruction files; RAG/embeddings in IDEs | **Parity by 0.6.0** deterministic instructions + compaction; curated notes by 0.8.0 (deliberately no RAG ingestion) |
| **Native macOS performance** | Electron webviews dominate | **Win:** SwiftUI + AppKit where needed, Release benchmarks gate releases |
| **Open source / extensibility** | Mostly closed; some open cores | **Win:** MIT, forkable, scripts + specs in the open |

Deliberate non-goals: being a code editor/IDE, RAG/vector databases as a core requirement, Windows/Linux, cross-platform frameworks, a model marketplace, multi-agent orchestration frameworks.

## Version plan

Each version maps to a **GitHub milestone `vX.Y.Z`**, its issues are the specs in `specs/` tagged with `Target-Version: X.Y.Z`, and the tag produces the GitHub Release (CHANGELOG section). Priorities: **P0** blocks the milestone, **P1** expected by 1.0, **P2** advanced, **P3** opportunistic.

| Version | Theme | Specs (target) | Exit criteria |
|---|---|---|---|
| **0.1.0** ✅ | Bootstrap | SPEC-000, 001, 002, 003, 004 | Contracts compile; specs traceable; CI gates green; app builds |
| **0.2.0** | Vertical slice — real local inference streams in the window | SPEC-005, 006, 007 | Pinned local model loads/streams; tool call round-trip in UI; Stop works; weight-free tests via `MLXScriptedLM` |
| **0.3.0** | Agentic core — full MVP tool set | SPEC-008, 009, 010, 011 | Guided tool calls drive `read`/`write`/`edit`/`search`; conversations auto-save and restore; 3-tool scripted harness green |
| **0.4.0** | Safety & daily driver | SPEC-012, 013, 014, 015 | Approval-gated sandboxed shell; permission policy + audit; workspace picker; conversation history |
| **0.5.0** | Beta polish & distribution | SPEC-016, 017, 018 | Signed/notarized DMG matching `VERSION`; trace viewer; accessibility + keyboard parity |
| **0.6.0** | Context + interoperability | SPEC-019, 020, 021 | Remote BYO provider; project instructions + compaction; MCP client under same permission model |
| **0.7.0** | Trust & performance | SPEC-022, 023, 024 | Turn undo/checkpoints; release benchmark budgets; opt-in privacy telemetry offline by default |
| **0.8.0** | Power features | SPEC-025, 026 | Bounded parallel read-only tools/subagents; curated project memory |
| **0.9.0** | Release candidate | (hardening: only P0/P1 bug-fix ACs; no new scope) | All P0/P1 specs green; coverage ≥ 90%; benchmarks within budget; docs complete |
| **1.0.0** | General availability | GA gate | Notarized release, stable conversation format, MCP/remote/instructions shipped, no open P0/P1 defects, `preflight.sh` and release workflow green |

### What "market leading" means at 1.0.0 (success metrics)

- **Speed:** first token < 1 s and decode ≥ 25 tok/s on the reference 16 GB Apple Silicon machine in Release (SPEC-023 budget).
- **Reliability:** ≥ 95% of scripted harness turns complete without manual recovery; zero raw tool markup ever committed (guaranteed by guided decoding).
- **Safety:** 100% of shell invocations approved and sandboxed; zero writes outside the workspace in test suite; every tool action audited.
- **Quality:** every green AC traced to a test; no coverage regression; dead-code and clone baselines shrinking.
- **Privacy:** zero network requests with the local provider and telemetry disabled (verified by test).

## How the roadmap runs on GitHub

1. Each `vX.Y` is a **milestone**; the milestone description mirrors this table's scope.
2. Each draft spec becomes one **issue** (`[SPEC-NNN] Title`), labeled `spec` + `priority:Pn` + `status:planned`, assigned to its milestone, and linked as a sub-issue of that version's **epic issue** (`[Epic] vX.Y — Theme`).
3. Work lands test-first: the PR references `Spec: SPEC-NNN` and `Closes #<issue>`; the issue closes on merge and the spec flips to `green` in the same change.
4. When a milestone has no open P0 issues, run `./Scripts/release.sh minor` (or `patch`/`major`). The script bumps `VERSION`, `MARKETING_VERSION`, `CHANGELOG.md`, regenerates context, tags `vX.Y.Z`, and the release workflow publishes the GitHub Release from the CHANGELOG section.
5. Run `./Scripts/sync-issues.sh` after editing specs or roadmap targets to create missing labels/milestones/epics/issues and refresh bodies (idempotent).

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Local 4B-class model is weak at complex tool use | Guided generation + tiny toolset + harness benchmarks; optional remote provider (SPEC-019) same loop |
| 16 GB memory pressure | Single model container, memory-pressure unload (SPEC-005), RSS budgets (SPEC-023) |
| Scope creep back toward an IDE | Non-goals above; specs require Priority + Target-Version; "no spec, no code" |
| macOS 27-only shrinks audience | Deliberate (ADR-002); stack stays portable if a future ADR revisits it |
| MLX upstream churn | Pin + update via ADR, `deps-check.sh` allowlist, vendor overlay policy |
