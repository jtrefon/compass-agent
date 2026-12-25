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
