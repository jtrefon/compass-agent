# Bootstrap Prompt

Paste the block below into a fresh AI coding session in `~/Projects/compass-agent` to implement the MVP. It is self-contained; the repo docs provide the detail.

---

> You are implementing **Compass Agent**, a new single-window, local-first agentic chat app for macOS 27+. This is a fresh repository — do **not** import architecture from `~/Projects/osx/osx-ide` (Compass IDE). Read `AGENTS.md` and `docs/CONTEXT.md` first; they are the contract. Then read the target spec and the ADRs it cites.
>
> **Environment:** macOS 27.3+, Xcode 27.3+, Swift 6.4, Apple Silicon. Dependencies are already resolved in the Xcode project: upstream `mlx-swift 0.33.1` and `mlx-swift-lm 3.33.0` (no vendored fork). All gates: `./Scripts/preflight.sh`. Fast gates: `./Scripts/preflight.sh --fast`. Run `./Scripts/install-hooks.sh` first.
>
> **SDLC rules (enforced by CI):** every behavior change starts with a spec in `specs/SPEC-NNN-*.md` containing Given/When/Then ACs (`SPEC-NNN-ACk`) and `**Verified-By:** test`. The first commit(s) add the spec (`Status: red`) and failing tests annotated `// spec: SPEC-NNN-ACk`; the next commit(s) implement until green and update the spec to `Status: green` with today's `Verified:` date. Conventional commit subjects; `feat:`/`fix:` need a `Spec: SPEC-NNN` trailer. Regenerate `docs/TRACEABILITY.md` (`./Scripts/spec-check.sh --write`) and `docs/CONTEXT.md` (`./Scripts/context-pack.sh --write`). No new dead code (outskirts), no clones (PMD CPD), no `cov:ignore` without reason+SPEC/ADR, no `outskirts:ignore`, no baselines added silently.
>
> **Build order follows the versioned roadmap.** Start with **v0.2.0 — Local inference you can trust**: SPEC-005 (real MLX provider via `ChatSession` + `MLXGuidedGeneration`), SPEC-006 (catalog/downloads), SPEC-023 (Release benchmark budgets), SPEC-030 (resource governor), SPEC-007 (streaming UI). Then v0.3.0 (SPEC-008/009/010/011/027/029) and v0.4.0 (SPEC-012/013/014/015/028/031). No stubs: implement each spec completely with tests in the same change; `Scripts/stub-allowlist.txt` may only shrink. Do not skip ahead to out-of-scope features (no subagents, no RAG/vector store, no editor).
>
> **Phase 1 — vertical slice**
> 1. `Sources/App/CompassAgentApp.swift` + `AppContainer.swift`: single `WindowGroup` window, one `AppContainer`, explicit injection via `@Environment`. No singletons, no global `EventBus`.
> 2. `Sources/Domain/`: `ChatMessage` (user/assistant/toolCall/toolResult), `ToolCall`, `ToolResult`, `PermissionTier`, `AgentSignal` (cooperative cancellation), and the `Tool` + `ModelProvider` protocols exactly as specified in `docs/ARCHITECTURE.md` (adapt only with a documented ADR update).
> 3. `Sources/Inference/MLXModelProvider.swift`: implement using upstream `MLXLMCommon.ChatSession` and `ModelConfiguration` / `LLMModelFactory`. Pin one default chat model in `ModelCatalog.swift` (a 4B-class tool-capable MLX 4-bit checkpoint). Download on demand into `~/Library/Application Support/Compass Agent/models/`. Stream text deltas and structured `toolCalls` via `MLXGuidedGeneration` — **no regex or text tool-call parsing**. Unload on `DispatchSource.makeMemoryPressureSource(.warning)`; never unload on user Stop.
> 4. `Sources/Tools/ReadFileTool.swift` + `PathContainment.swift`: canonical path containment with symlink resolution, bounded line-range reads, relative paths in output.
> 5. `Sources/UI/`: single `ChatView` with message list, composer, Stop button, and visible tool-call/result rows. Use `DesignTokens.swift`; no AppKit hacks.
> 6. `./Scripts/build.sh` succeeds cleanly; `./Scripts/test.sh` passes with `PathContainmentTests` and a `MLXScriptedLM`-based test of `ModelProvider` argument decoding (zero weight downloads).
>
> **Phase 2 — single agent loop**
> 1. `Sources/Engine/AgentLoop.swift`: one `for iteration in 0..<12` loop calling `ModelProvider.stream`, committing assistant + tool messages, dispatching through `ToolExecutor`, stopping on no tool calls / cap / cancellation. No phases, graph, classifier, stall heuristics, or plan nodes.
> 2. `Sources/Engine/ToolRegistry.swift` + `ToolExecutor.swift`: single choke point for JSON Schema validation, path containment, permission check, timeout via stored deadline, and result formatting. Serialize writes per normalized path.
> 3. Implement `WriteFileTool`, `EditFileTool`, `SearchFilesTool` (bounded `rg -F`, relative paths, size/binary caps), and `RunCommandTool` (Phase 3 sandbox, stub until then).
> 4. `Sources/Engine/ConversationStore.swift`: append-only JSONL in `Application Support/Compass Agent/conversations/`; atomic single-fd `O_APPEND | O_DSYNC`.
> 5. `Prompts/system.md` + `tool-guidance.md`: keep total under 2,500 tokens; no per-phase variants, no legacy tool names.
> 6. Weight-free Swift Testing suite using `MLXScriptedLM` that drives a 3-tool turn and asserts the resulting files on disk. Add `./Scripts/check-invariants.sh` enforcing the guardrails in `AGENTS.md`.
>
> **Rules for every change**
> - Strict Swift 6 concurrency; no `@unchecked Sendable`; `actor` or `@MainActor` for all mutable state.
> - Zero `static ... shared`, zero global event bus, zero `.ide/` writes, zero macOS < 27 branches.
> - Every tool conforms to `Tool` and declares its own `JSONSchema` and `PermissionTier`; generated schema and runtime validation come from the same definition.
> - No RAG, index, FAISS, editor, file tree, terminals UI, multi-provider settings, MCP, subagents, or tool-call text parsers.
> - Update `AGENTS.md` and `docs/DECISIONS.md` in the same commit if you deviate from the architecture.
> - Keep `./Scripts/build.sh` and `./Scripts/test.sh` green at every step; prefer small verifiable commits.
>
> Verified upstream API starting points in `mlx-swift-lm 3.33.0`: `ChatSession.streamDetails(to: [Chat.Message]) -> AsyncThrowingStream<Generation, Error>` emits `.chunk(String)`, `.reasoning(String)`, `.toolCall(ToolCall)`, and `.completed`; `MLXGuidedGeneration` provides grammar-constrained decoding. If you need to build MLX from source on a fresh Mac, install the Metal Toolchain first: `xcodebuild -downloadComponent MetalToolchain`.
>
> Implement Phase 1 step by step, keeping `./Scripts/build.sh` and `./Scripts/test.sh` green. Ask before adding any dependency beyond the two already declared in the Xcode project.
