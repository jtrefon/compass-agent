# Borrowing from Compass IDE

Source project: `~/Projects/osx/osx-ide` (to be rebranded `compass-ide` as the IDE product).

Rule: **port modules, never architecture.** Copy a file only into the matching layer, strip its `DependencyContainer` / `AppState` / `EventBus` / `AIMode` / `ToolTaxonomy` dependencies, and add a test before moving on. Do not copy a directory wholesale.

## Worth porting (ordered by value)

| # | Compass path | Target | Notes / prerequisites |
|---|---|---|---|
| 1 | `Compass/Services/LocalModels/EngineMemoryMonitor.swift`, `MemoryPressurePolicy.swift`, `ProcessMemoryLock.swift` | `Sources/Inference/` | M-series memory engineering; replace `NSMemoryWarningNotification` with `DispatchSource.makeMemoryPressureSource(.warning)` per PRODUCTION_READINESS H8. Check whether upstream `ChatSession.memory()` (3.33.0) supersedes parts of this. |
| 2 | `Compass/Core/MLXInferenceLock.swift` | `Sources/Inference/` | FIFO actor serializing MLX allocator access; small and valuable if more than one model is ever loaded. |
| 3 | `Compass/Services/PathValidator.swift` | `Sources/Tools/PathContainment.swift` | Path containment + symlink handling. Fix the documented prefix-check / sibling-escape issues (`TECH_DEBT.md` §1.1) before porting; do not port `PreWritePreventionEngine.resolve`. |
| 4 | `Compass/Services/Tools/ReadFileTool.swift`, `WriteFileTool.swift` | `Sources/Tools/` | Borrow logic for bounded line-range reads and atomic writes; rewrap in the local `Tool` protocol with `JSONSchema` and `PermissionTier`. Drop `mode=propose` staging and `PatchSetStore` (no production consumer). |
| 5 | `Compass/Services/Index/CodebaseIndex+TextSearch.swift` | `Sources/Tools/SearchFilesTool.swift` | Only the bounded `rg` invocation pattern (literal `-F`, size/binary caps, deterministic relative paths). Drop the SQLite index, symbol extractor, and FAISS bridge. |
| 6 | `CompassHarnessTests/HARNESS_RULES.md`, `HarnessRuntime.swift` | `Tests/` | **Methodology only**: real DI, no mocks, assert observable outcomes. Do not port `bridgeProviderApiKeys` (reads personal keys from UserDefaults). |
| 7 | `Compass/Services/AppConstants*.swift`, `Compass/Components/GlassStyle.swift` | `Sources/UI/DesignTokens.swift` | Condense 10 files into one token namespace; keep design consistency without the 374-call-site sprawl. |
| 8 | `Compass/Components/MessageListView.swift`, `ChatInputView.swift`, `MarkdownView.swift` | `Sources/UI/` | Only after Phase 1 works; decouple entirely from `AppState` and the 7 provider stores. Use `AttributedString(markdown:)` before adding a Markdown package. |

## Consider, then likely replace with upstream

| Compass path | Why |
|---|---|
| `Compass/Services/LocalModels/NativeMLXGenerator.swift` (1,343 LOC) | Valuable perf lessons (compiled attention, q4 KV, direct `TokenIterator`), but upstream `mlx-swift-lm` 3.33.0 now ships compiled decode, quantized-KV fused SDPA, reasoning channels, and `ChatSession`. Port specific optimizations only if benchmarks demand them. |
| `Compass/Services/LocalModels/ConversationKVCache.swift` | Upstream `ChatSession` supports `savePromptCache` / `restore` and `fork(history:)`. Re-evaluate after Phase 1. |
| `Compass/Services/Tools/TerminalTools.swift` (696 LOC) | Reimplement ~150 LOC with approval + `sandbox-exec` + clean env. Do not port the dangerous-command regex list as a security boundary. |
| `Compass/Services/AIToolExecutor+Timeout.swift` | Borrow the deadline-driven watchdog concept (not the old removal-on-expiry race). Rewrite cleanly in `ToolExecutor`. |

## Do not port

- `AgentLoop.swift`, `Planning/`, `MissionControl/`, `WorkingMemory/`, `CloudPipeline/`, `OpenRouterAI/`, `OpenAICompatibleChatService.swift`, `StreamingPipeline/` (all 7 parsers), `ToolMarkupStripper.swift`, `ToolAliasRegistry.swift`, `PromptRepository.swift` + 27 prompt files
- `Compass/Services/Index/` (except the `rg` pattern above), `Compass/Services/VectorStore/`, `libfaiss_full.a`, `EmbeddingModels/`
- `Vendor/mlx-swift-lm` (use upstream SPM)
- All IDE UI: editor stack, file tree, overlays, status bar, `CoreCommandRegistrar`, `UIRegistry`, plugin layer, 7 provider stores
- `SessionManager.swift`, `Session/`, multi-conversation tab/archive coordinators
- `TECH_DEBT.md`, `PRODUCTION_READINESS.md`, `Documentation/`, `plans/`, `web/`, `sandbox/`, `.build*`

## Known defects to fix before borrowing anything

From `PRODUCTION_READINESS.md` and `TECH_DEBT.md` (verify each against HEAD before copying):
- `TerminalTools.swift`: shell injection via `/bin/zsh -lc`, inherited host env, no OS sandbox
- `PatchFileToolAdapter.swift` / `PreWritePreventionEngine.resolve`: path traversal
- `MemoryPressureObserver.swift`: `NSMemoryWarningNotification` never fires on macOS
- FIM and chat containers loading concurrently with no serialization; Stop unloading the whole model
- `VectorStoreService.swift` non-atomic multi-file persistence and FAISS double-free
