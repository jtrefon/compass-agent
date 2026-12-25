# Feature List & Competitive Position

> Status legend: ✅ shipped · 📋 draft spec · 💡 deferred (no spec yet)
> Priority: **P0** blocks its target version · **P1** expected by 1.0 · **P2** advanced · **P3** opportunistic

Competitors referenced generically: **Codex** (OpenAI desktop/CLI agent), **Claude Code / Claude Desktop**, **Cursor**, **Windsurf**, **Cline / Roo Code**, **Zed**, **Goose**. We track capability categories, not marketing claims.

## Pillar 1 — Built-in local inference (our wedge)

| Feature | Status | Priority | Version | Spec | Notes vs market |
|---|---|---|---|---|---|
| In-process MLX chat model (ChatSession streaming, reasoning channel, tool calls) | 📋 | P0 | 0.2.0 | SPEC-005 | Codex/Claude/Cursor are cloud-first; local is our default |
| Pinned model catalog + on-demand download with integrity check | 📋 | P0 | 0.2.0 | SPEC-006 | Zero config beyond first download; offline afterwards |
| Memory-pressure unload + transparent reload | 📋 | P0 | 0.2.0 | SPEC-005 | Hard requirement on 16 GB Macs |
| Streaming chat UX: live text, separate reasoning, stop, retry | 📋 | P1 | 0.2.0 | SPEC-007 | Table-stakes UX |
| Release performance budgets (TTFT, tok/s, RSS) | 📋 | P0 | 0.2.0 | SPEC-023 | Measured from the first inference milestone; published gate |
| Resource governor: headroom check, bounded KV/prompt caches, RSS cap, single inference lock | 📋 | P0 | 0.2.0 | SPEC-030 | Prevents the OOM freezes/panics reported with local agents on Apple Silicon |
| Model picker / multiple local models | 💡 | P3 | post-1.0 | — | Deliberately single pinned model until benchmarks justify more |
| Inline code completion / FIM | 💡 | — | not planned | — | Compass IDE's job; not this product |

## Pillar 2 — Reliable agentic tool loop

| Feature | Status | Priority | Version | Spec | Notes vs market |
|---|---|---|---|---|---|
| Single bounded loop (no graph/phase machinery) | ✅ | P0 | 0.1.0 | SPEC-003 | Directly fixes Compass IDE's collapse mode |
| Tool executor choke point: schema validation, containment, approval, deadline timeout | ✅ | P0 | 0.1.0 | SPEC-002 | |
| Path containment (symlink-safe) | ✅ | P0 | 0.1.0 | SPEC-001 | |
| Guided structured tool calling (grammar-constrained decoding) | 📋 | P0 | 0.3.0 | SPEC-010 | **Differentiator:** no text tool-markup parsers or repair heuristics; real-model round-trip tests |
| Run budgets & loop circuit breaker (duplicate calls, no-progress, empty turns, compaction guard) | 📋 | P0 | 0.3.0 | SPEC-027 | **Differentiator:** deterministic stop before Cursor/Codex-style runaway loops burn quota |
| Context ledger / working set (file hashes, read ranges, mutations, pinned rules) | 📋 | P0 | 0.3.0 | SPEC-029 | **Differentiator:** compaction without amnesia; redundant reads short-circuited |
| `read` tool (bounded line ranges) | ✅ | P0 | 0.1.0 | SPEC-001, 002 | |
| `write` / `edit` tools (atomic, unique-match, serialized, size/binary caps) | 📋 | P0 | 0.3.0 | SPEC-008 | |
| `search` tool (bounded `rg -F`, regex opt-in, excludes) | 📋 | P0 | 0.3.0 | SPEC-009 | No index/RAG in MVP |
| Sandboxed `bash` tool (Seatbelt profile, clean env, process-group kill, risk classification) | 📋 | P0 | 0.4.0 | SPEC-012 | Sandbox first; elevated commands always prompt |
| Turn checkpoint & undo with non-revertible side-effect warning | 📋 | P0 | 0.7.0 | SPEC-022 | Explicit about shell limits |
| Minimal-change scope guard + diff review cards + evidence-checked claims | 📋 | P1 | 0.4.0 | SPEC-031 | Prevents scope overreach and "tests pass" claims without a run |
| Subagents / parallel agent orchestration | 🚫 | — | not planned | ADR-015 | Removed from scope by product decision |
| Multi-file patch proposals / staging UI | 💡 | P3 | post-1.0 | — | |

## Pillar 3 — Safety, permissions, and auditability

| Feature | Status | Priority | Version | Spec | Notes vs market |
|---|---|---|---|---|---|
| Permission tiers (`readOnly`, `workspaceWrite`, `shell`) enforced centrally | ✅ | P0 | 0.1.0 | SPEC-002 | |
| Risk-based shell policy: contained auto-runs in sandbox when enabled; elevated always prompts | 📋 | P0 | 0.4.0 | SPEC-012, 013 | Fixes approval fatigue (93–97% click-through) without YOLO mode |
| Approval UI: plain-language risk breakdown, batch review, deny default | 📋 | P0 | 0.4.0 | SPEC-013 | Unreadable pipeline prompts rendered structurally |
| Sensitive-data guard across ALL tools (`.env`, keys, credential dirs) + sandbox confinement | 📋 | P0 | 0.4.0 | SPEC-028 | Closes the read-tool-guarded/`cat .env`-bypass hole |
| Zero-network local mode + no silent cloud fallback + no leftover processes | 📋 | P0 | 0.4.0 | SPEC-028 | Verified by network-denied test harness |
| Session-scoped workspace-write / contained-shell toggles (reset; never affect elevated shell) | 📋 | P0 | 0.4.0 | SPEC-013 | |
| NDJSON audit trace for tool calls and approval decisions | 📋 | P0 | 0.4.0 | SPEC-013, 017 | Local-first, redacted export |
| Trace & diagnostics viewer with redacted export | 📋 | P2 | 0.5.0 | SPEC-017 | |
| Opt-in privacy-preserving telemetry (no content, offline by default) | 📋 | P1 | 0.7.0 | SPEC-024 | |
| Secrets in Keychain only; gitleaks in CI | ✅/📋 | P0 | 0.1.0 / 0.6.0 | SPEC-019 | gitleaks gate live now |

## Pillar 4 — Context, memory, and interoperability

| Feature | Status | Priority | Version | Spec | Notes vs market |
|---|---|---|---|---|---|
| Project instructions (`AGENTS.md` / `COMPASS.md`) + pinned rules | 📋 | P0 | 0.6.0 | SPEC-020 | Parity with Claude Code / Codex instruction files |
| Context compaction for long conversations (tool-pair safe, ledger + pinned rules preserved) | 📋 | P0 | 0.6.0 | SPEC-020, 029 | Compaction never evicts rules or causes re-read storms |
| MCP client (stdio servers, tool discovery, permission mapping) | 📋 | P0 | 0.6.0 | SPEC-021 | Parity; same permission model as native tools |
| Remote OpenAI-compatible provider (BYO key in Keychain) | 📋 | P1 | 0.6.0 | SPEC-019 | Optional; local stays default |
| Curated project memory (explicit notes, no RAG ingestion) | 📋 | P2 | 0.7.0 | SPEC-026 | Deliberately not an embedding pipeline |
| RAG / vector index / symbol index | 💡 | — | not planned | — | Measured need only; see ADR-005 |
| Anthropic-native / other provider SDKs | 💡 | P3 | post-1.0 | — | OpenAI-compatible covers most |

## Pillar 5 — Native macOS product quality

| Feature | Status | Priority | Version | Spec | Notes vs market |
|---|---|---|---|---|---|
| Single-window SwiftUI app, `AppContainer` DI, no singletons/global bus | ✅ | P0 | 0.1.0 | ADR-008 | |
| Workspace picker + recent workspaces | 📋 | P1 | 0.4.0 | SPEC-014 | |
| Conversation auto-save/restore (JSONL in App Support) | ✅/📋 | P1 | 0.1.0 / 0.3.0 | SPEC-004, 011 | State never in workspace |
| Conversation history sidebar | 📋 | P2 | 0.4.0 | SPEC-015 | |
| Menu bar / keyboard-first shortcuts | 📋 | P1 | 0.5.0 | SPEC-018 | |
| Accessibility (VoiceOver, contrast, reduced motion) | 📋 | P1 | 0.5.0 | SPEC-018 | |
| Signed, notarized, stapled DMG | 📋 | P1 | 0.5.0 | SPEC-016 | CI gate with `Scripts/release_check.sh` |
| Auto-update (Sparkle) | 💡 | P2 | post-1.0 | — | |
| Multi-window / Workspaces | 💡 | P3 | post-1.0 | — | |
| Plugin / hooks API | 💡 | P3 | post-1.0 | — | MCP covers tool extension first |
| Localization | 💡 | P3 | post-1.0 | — | English first |

## Pillar 6 — Engineering quality (meta-features that make the above credible)

| Capability | Status | Version | Where |
|---|---|---|---|
| Spec-driven SDLC with traceable ACs | ✅ | 0.1.0 | `specs/`, `docs/WORKFLOW.md`, `SPEC-000` |
| Anti-slop CI: clone detection, dead-code scan, strict lint, gitleaks | ✅ | 0.1.0 | `docs/ANTI_SLOP.md`, `.github/workflows/ci.yml` |
| Coverage ratchet with per-file floors | ✅ | 0.1.0 | `docs/COVERAGE_POLICY.md`, `coverage-baseline.json` |
| Generated context pack for humans + AI agents | ✅ | 0.1.0 | `docs/CONTEXT.md`, `docs/CONTEXT_CONTRACT.md` |
| SemVer release automation tied to GitHub milestones/releases | ✅ | 0.1.0 | `docs/VERSIONING.md`, `Scripts/release.sh`, `.github/workflows/release.yml` |
| Reproducible benchmarks + regression gate | 📋 | 0.2.0 | SPEC-023 |
| Signed release artifact verification | 📋 | 0.5.0 | SPEC-016 |

## Post-1.0 candidates (unspecified — collect feedback before speccing)

- Remote/team MCP servers, shared project memory
- Additional local model sizes with automatic selection by available RAM
- Image/screenshot input to local VLM (upstream mlx-swift-lm already supports VLMs)
- Scriptable hooks around tool execution
- Conversation import/export and sharing
- Linux/Windows port (only with a new ADR revisiting ADR-002)
