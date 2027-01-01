# Architecture Decision Records

## ADR-001 — Fresh repository, not a fork of Compass IDE

**Status:** Accepted (2026-12-25)

Compass IDE is ~52.8k LOC of Swift with two AI pipelines, an 8-phase flattened orchestration loop, ~20.8k LOC of IDE UI, 35 singletons, 81 `@MainActor` services, and stale architecture docs. Carving out a Codex-style agent requires deleting ~70% of it while untangling the rest. A fresh app reaches a vertical slice faster and avoids inheriting three generations of engine sediment. Modules are borrowed surgically (see `BORROW_FROM_COMPASS.md`).

## ADR-002 — macOS 27.0+ and Apple Silicon only

**Status:** Accepted

Target the current OS, not the lowest common denominator. macOS 27 unlocks the upstream `mlx-swift-lm` `FoundationModelsIntegration` trait and native SwiftUI materials without `#available` branches. Deployment target is 27.0, `EXCLUDED_ARCHS = x86_64`, Swift 6.4 / Swift 6 language mode. No compatibility shims.

## ADR-003 — Upstream SPM MLX, no vendored fork

**Status:** Accepted

Pin `mlx-swift 0.33.1` (traits: `[]` to omit JACCL) and `mlx-swift-lm 3.33.0`. Compass vendors a modified `mlx-swift-lm` from the 0.31.x era to work around missing tokenizer bridging, `ChatSession` features, reasoning channels, guided generation, and `MLXScriptedLM` — all now upstream. If a future patch is needed, add a `Vendor/` overlay with a recorded diff instead of copying the whole upstream tree.

**Update (0.2.0):** upstream `mlx-swift-lm` 3.33.0 no longer bundles a tokenizer implementation and requires the app to supply a `TokenizerLoader`. We therefore add upstream `swift-transformers 1.4.0` (which registers `Qwen3_5Tokenizer`) plus its transitive stack (`swift-huggingface`, `swift-jinja`, `swift-collections`, `swift-crypto`, `swift-asn1`, `yyjson`, `eventsource`). These are pinned and checked by `Scripts/deps-check.sh`.

## ADR-004 — Structured tool calls via guided generation

**Status:** Accepted

Compass maintains 7 streaming tool-call parsers, 23 legacy tool aliases, and a 384-line `ToolMarkupStripper` because models emit inconsistent text formats. Upstream `MLXGuidedGeneration` constrains decoding to a validated tool schema at the token level. MVP supports only models compatible with structured tool calling; this removes an entire class of failure modes and ~1.5k LOC of parser debt.

## ADR-005 — No RAG or codebase index in MVP

**Status:** Accepted

Compass spends ~6k LOC and a 27 MB static FAISS library plus a 64 MB CoreML embedder on retrieval whose continuous ingestion and dimension validation had production blockers. MVP search is `rg` via a single `search` tool with path containment and bounded output. Revisit semantic retrieval only when a measured benchmark shows `rg` is insufficient.

## ADR-006 — Permission tiers and sandboxed shell from day one

**Status:** Accepted

Compass has no per-tool approval UI, disables App Sandbox, and relies on 12 dangerous-command regexes. A single-window general agent must be safe before it is powerful. Three tiers (`readOnly`, `workspaceWrite`, `shell`) with explicit approval for shell commands run inside a generated `sandbox-exec` profile, clean environment, and process-group termination on cancel.

## ADR-007 — Application Support, never project-directory state

**Status:** Accepted

Compass writes `.ide/` into every project, leaking agent state into repositories and bypassing its own `IDE_DIR_NAME` override in several call sites. All MVP state (conversations, traces, model weights) lives under `~/Library/Application Support/Compass Agent/`. Only explicit tool calls modify files in the workspace.

## ADR-008 — Single composition root, no singletons or global EventBus

**Status:** Accepted

Compass's 35 `shared` singletons, `@MainActor ObservableObject` god context (`AppState`, 393 LOC), and 32-subscriber / 71-publisher `EventBus` make slicing and testing costly. MVP uses one `AppContainer` injected into SwiftUI via `@Environment`, direct async streams for UI updates, and `actor` isolation for stateful services.

## ADR-009 — No `@unchecked Sendable` in MVP

**Status:** Accepted

Strict Swift 6 concurrency from the start. `@unchecked Sendable` is permitted only with a written justification added to this file.

## ADR-010 — Metal Toolchain is a build prerequisite

**Status:** Accepted (2026-12-25)

Building upstream `mlx-swift` from SPM compiles Metal shaders and requires Xcode's Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`, ~839 MB). Verified at `macOS 27.3.1 / Xcode 27.3 / Swift 6.4.4` with `mlx-swift 0.33.1` and `mlx-swift-lm 3.33.0`. This replaces Compass's pattern of shipping prebuilt `.xcframework` artifacts in `.build/`.

## ADR-011 — Spec-driven development with mechanical traceability

**Status:** Accepted (2026-12-25)

Every behavior change starts with a small spec in `specs/SPEC-NNN-*.md` whose acceptance criteria carry stable IDs (`SPEC-NNN-ACk`) and Given/When/Then statements. Tests reference their AC with `// spec: SPEC-NNN-ACk`; process criteria reference a verifier script. `Scripts/spec-check.sh` fails on untraceable ACs, unknown annotations, or stale `docs/TRACEABILITY.md`. This directly addresses Compass IDE's failure mode where docs and tests were green while the architecture drifted.

## ADR-012 — Anti-AI-slop static gate stack

**Status:** Accepted

Tool choices, verified current on macOS 27.3 / Xcode 27.3 (Dec 2026):

| Gate | Tool | Why |
|---|---|---|
| Style + quality lint | SwiftLint 0.65.1 `--strict`, SwiftFormat 0.64.8 `--lint` | Native, fast, zero-config CI; strict mode means zero warnings |
| Copy-paste / structural clones | PMD CPD 7.30.0 Swift grammar | Maintained; supports Swift; token-level detection tolerates renames |
| Dead code | **outskirts 3.35.0** (community fork of Periphery; archived Aug 2026) | Actively maintained, Xcode 27 support, rules for unused declarations/imports/params/conformances, baselines with strict pruning |
| Secrets | gitleaks 8.30.1 | Standard, offline-capable |
| Architecture/concurrency invariants | `Scripts/guardrails.sh` | Project-specific rules no off-the-shelf tool covers |
| Coverage ratchet | `Scripts/coverage_report.py` over `xcresulttool export coverage` | No third-party dependency; first-class Xcode data |

Periphery itself is archived (Homebrew formula deprecated) and was rejected. `outskirts` reads `.outskirts.yml` and keeps `periphery` compatibility if ever needed.

## ADR-013 — Coverage policy is a ratchet, not a one-off number

**Status:** Accepted

Blanket 100% line coverage on a UI + MLX app rewards trivial tests and `cov:ignore` abuse. Instead: (1) every pure-logic file (`Domain`, `Engine`, `Tools`, `Support`) must reach 100% via AC tests as it changes; new files require 95% pure / 60% other immediately; (2) existing files may never lose coverage or gain uncovered executable lines — the committed `coverage-baseline.json` is the ceiling on debt; (3) overall coverage must never drop and must climb through phase floors (M0 55%, M1 75%, M2 90%); (4) `cov:ignore` annotations need a reason + SPEC/ADR and their count can never increase silently. Coverage is measured from the app target only via `xcrun xcresulttool export coverage`.

## ADR-014 — Generated context pack and fail-closed baselines

**Status:** Accepted

`docs/CONTEXT.md` is generated deterministically from `AGENTS.md`, `docs/ARCHITECTURE.md`, specs, ADRs, dependency pins, and the coverage policy snapshot. CI fails if it is stale, so an AI or human session always has a single trustworthy context entry point. The very small set of not-yet-wired bootstrap declarations is recorded in `.outskirts-baseline.json` with `strict_baseline: true`: any new dead code fails, and stale baseline entries must be pruned. Baselines never grow silently.

## ADR-015 — No subagents or parallel agent orchestration

**Status:** Accepted (2026-12-25)

Subagents were removed from the roadmap (SPEC-025 retired; number never reused). Rationale: deterministic single-agent loops are easier to audit, bound, and test; multi-agent orchestration was a top source of confusing behavior and unbounded cost in both Compass IDE's history and public agent complaints; the product's wedge is a fast, trustworthy single-window agent with explicit safety. Bounded parallelism of read-only tool calls remains allowed as an internal implementation detail of `AgentLoop` if it preserves deterministic transcript order, but no separate agent entities, delegation, or orchestration graphs exist.

## ADR-016 — Sandbox-first, risk-based approvals

**Status:** Accepted (2026-12-25)

Public evidence shows per-command approval prompts fail: users approve 93–97% of prompts, catch only ~13.6% of injected dangerous commands (≈5% after 50 prompts), and enable YOLO modes to avoid prompt volume. Regex blocklists are not a security boundary. Policy: containment comes from the OS sandbox (Seatbelt profile) and a single sensitive-path policy; all shell commands require explicit approval under ADR-006 and AGENTS.md, including contained commands, with a plain-language risk breakdown and batch review. All decisions (auto or human) are audited. No persistent "always allow" grants in MVP.

## ADR-017 — Context ledger instead of RAG or hope-based compaction

**Status:** Accepted (2026-12-25)

Compaction that evicts file contents and rules causes re-read loops and instruction loss. Compass Agent maintains a structured, persisted `ContextLedger` (working set: file hashes, line ranges read, mutations, pinned rules, open plan/decisions) that is retained byte-for-byte across compaction; summaries reference ledger ids instead of restating content; redundant reads are short-circuited; pinned rules can never be evicted. No embeddings or vector store are introduced (ADR-005).

## ADR-018 — Ad-hoc signing without hardened runtime for local builds

**Status:** Accepted (2026-12-26)

Locally built apps are ad-hoc signed ("Sign to Run Locally"). Embedded SPM frameworks (MLX and its dependencies) keep their linker/ad-hoc signature without the hardened-runtime flag, and dyld refuses to map them into a hardened-runtime process ("mapping process and mapped file (non-platform) have different Team IDs"), which crashed Release builds at launch while Debug ran unsigned-hardened. The project disables `ENABLE_HARDENED_RUNTIME` in every configuration until SPEC-016 introduces team-signed notarized builds, where embedded frameworks will carry matching signatures and Team IDs. App Sandbox stays off per the engineering invariants; child-process containment remains the generated `sandbox-exec` profiles.

## ADR-019 — Adopt Textual for assistant markdown rendering

**Status:** Accepted (2026-12-26)

SPEC-033 needs block-structured markdown with syntax highlighting and media. Apple's `AttributedString(markdown:)` plus `Text` silently drops block layout — paragraph breaks and list markers are consumed into presentation-intent attributes `Text` never lays out (the SPEC-007-AC6 root cause) — and a hand-rolled highlighter is a separate project. Adopt Textual (MIT, Swift 6, macOS 15+): Foundation-parser block views via `StructuredText`, Prism highlighting via `HighlighterTheme`, and an https-only image policy applied before rendering because model output is untrusted (SPEC-033-AC3). The in-house `ChatMarkdown` renderer retires in the same change; the dependency root and its transitive runtime deps (swift-concurrency-extras, swiftui-math) join the deps-check allowlist, pinned to Textual 0.5.x.

## ADR-020 — Bind read-only investigation to one selected folder

AppContainer owns a replaceable session. Changing folders replaces history, approvals, registry and loop together while retaining the loaded model. Without a selection the registry is empty. The executor checks both requested and resolved paths before each sensitive access. File reads refuse symlink traversal after approval. Search runs a fixed ripgrep command with a minimal environment under a read-only Seatbelt profile. Discovery excludes sensitive entries. Markdown attachment loaders use offline resources only.

The local adapter derives Qwen structural constraints from registered schemas and caches the compiled grammar. Each generation gets a fresh matcher. MLXLMCommon remains responsible for structured events. This keeps model-specific decoding outside AgentLoop (SPEC-009, SPEC-010, SPEC-014, SPEC-028, SPEC-035).

### ADR-020 packaging and inference follow-up (SPEC-042)

The build stages ripgrep and PCRE2 with notices, rewrites the helper dependency to the adjacent app Frameworks directory and signs both outputs. Search grants read access to that library and no Homebrew tree. MLXLMCommon comes through the upstream model and scripted products. Explicit additional product links duplicated runtime classes in both binaries. Coverage and benchmark runs check the hosted process logs.

The loaded model owns one background grammar vocabulary task shared across turns and cancelled on teardown. Only the tokenizer data is prepared ahead of use. Schemas still compile on demand and matchers stay per request.

### ADR-021 — Local visual observations

Normalize local attachments and approved ScreenCaptureKit frames into bounded in-memory images. Keep image bytes out of Codable state. Use the same ModelProvider, guided generation and executor for multimodal requests. Switch model graphs on demand to avoid retaining two checkpoints. The user chooses each capture target after sensitive approval. No capture is available without a workspace.

### ADR-022 — Bounded turns and workspace memory

Restore conversations only for the explicitly selected folder. Read bounded regular files without following symlinks. Project guidance is ordered AGENTS.md, COMPASS.md, then locally pinned workspace rules. Later instructions take precedence within application policy. Reserve 8,192 context tokens for system guidance, tool schemas and output. Compact at complete user-turn boundaries and retain the original messages for history. Persist the context snapshot with the assistant turn. Read facts identify the selected UTF-8 bytes and line range. Revalidate the digest after approval on every read. A run stops at the third identical consecutive call, 32 calls, 256 KiB of results, 131,072 estimated tokens or five minutes.

## ADR-023 — Foreground speech belongs to chat

Use one main-actor voice session per chat. Apple SpeechAnalyzer and CaptureInputSequenceProvider adapt microphone audio locally to the installed transcriber. AVSpeechSynthesizer speaks selected visible prose. The composer owns submission and ToolExecutor retains approval authority. Cancel both audio paths on deactivation. Dictation never submits automatically. Live mode requires separate qualification.

Live conversations use the same chat-owned NativeVoice instance and the same submission path as typed turns (SPEC-046 through SPEC-050). A bounded AVAudioEngine tap feeds SpeechAnalyzer through AnalyzerInputConverter. Sustained frame levels mark activity and silence. Duplex capture requires Apple's voice processing and a distinct transcript before interrupting playback. End capture before sending, discard stale callbacks by generation, and fail back to manually reviewed turns on a route change. Live activation opts into speech for that conversation only. No raw microphone frames, playback buffers or provisional captions enter history or diagnostics.

Automatic submission requires a passing, reviewed LiveQualification.json in the app bundle. Absent evidence leaves the explicit Finish and Send controls in place. The bundle contains no passing evidence until the two physical route trials and all safety checks succeed. See docs/LIVE_CONVERSATION.md.
