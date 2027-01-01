# AGENTS.md — Engineering Invariants

> Read this before writing code. This file is short on purpose and is the single source of truth for architecture rules. Update it in the same commit as any architectural change.
>
> **Workflow:** every behavior change starts as a spec in `specs/` (ACs `SPEC-NNN-ACk`), lands test-first (red → green), and passes `./Scripts/preflight.sh`. Full process: `docs/WORKFLOW.md`; gates: `docs/ANTI_SLOP.md`; coverage: `docs/COVERAGE_POLICY.md`; context pack: `docs/CONTEXT.md`. Commit subjects are conventional and `feat:`/`fix:` require a `Spec: SPEC-NNN` trailer.

## Product boundary

**This is a single-window agentic chat app, not an IDE.** No code editor, no file tree, no terminal emulator view, no command palette, no multi-provider settings maze, no codebase index, no RAG, no vector store, no FIM completion in MVP.

## Non-negotiable invariants

1. **One composition root.** `AppContainer` is created once in `CompassAgentApp` and injected explicitly. It replaces the entire workspace session on explicit folder selection, retaining the provider. No folder means no tools. Each screenshot needs fresh sensitive approval and user target selection. Inputs are ephemeral and stay on-device through the same provider (ADR-021). **Zero `static shared` singletons, zero global `EventBus`, zero static weak references on `NSApp`/`AppDelegate`.** Foreground speech belongs to the chat session and cannot approve tools (ADR-023). SwiftUI receives dependencies through `@Environment` or initializer injection.
2. **One agent loop.** `AgentLoop` is a single `for iteration in 0..<maxIterations` loop. No phase state machine, no graph runner, no request classifier, no dual-recovery/stall heuristics, no plan-driven sub-loops. Exit on no tool calls, iteration cap, run budgets, duplicate calls, empty answers or cancellation (ADR-022).
3. **One provider abstraction.** `ModelProvider` is the only interface `AgentLoop` knows. Local MLX is the first implementation; a remote OpenAI-compatible provider may be added later without touching the loop. Local and remote never become separate pipelines with divergent semantics.
4. **Guided tool calls, not text parsing.** The local adapter applies schema-derived MLXGuidedGeneration masks and consumes only structured MLXLMCommon tool events. Do not add regex/tool-markup parsers, tool-name alias registries, or a commit-boundary markup stripper. If a model cannot emit structured calls, that model is unsupported.
5. **Tools declare their own contract.** Every tool conforms to `Tool` with a name, JSON Schema, permission tier, and timeout. `ToolExecutor` is the single choke point for schema validation, path containment, approval, execution, and result formatting. No tool executes anything directly from model text.
6. **Permissions from day one.** `.readOnly` requires fresh approval for sensitive paths. List and search omit sensitive entries, search runs only the bundled sandboxed helper, and Markdown attachments stay offline; `.workspaceWrite` is confined to the open workspace; `.shell` requires explicit user approval and runs inside a generated `sandbox-exec` profile. `App Sandbox` stays off only so we can spawn sandboxed children. Never run a shell with inherited host credentials.
7. **State in Application Support.** Conversations, traces, and model weights live under `~/Library/Application Support/Compass Agent/`. Never write `.ide/` or any state directory into a user's project. Workspace files change only through explicit tool calls.
8. **macOS 27+ only.** No backwards-compatibility shims, no `#available` branches for older OS, no x86_64, no legacy session decoders, no tool-name aliases.
9. **Swift 6 strict concurrency.** Services that own mutable state are `actor` or `@MainActor`. No `@unchecked Sendable` escapes hatches without a written justification in [docs/DECISIONS.md](docs/DECISIONS.md).
10. **Weight-free tests by default.** Engine tests use `MLXScriptedLM` or scripted providers (deterministic, no weights). No unit test requires downloading multi-GB weights or network access. Integration tests assert observable outcomes (files on disk, tool calls made, approvals requested), never internal string snapshots.
11. **Spec first, traceable by construction.** Every behavior change gets a `specs/SPEC-NNN-*.md` with Given/When/Then ACs. Tests carry `// spec: SPEC-NNN-ACk` immediately above the test. Regenerate `docs/TRACEABILITY.md` and `docs/CONTEXT.md` with `./Scripts/spec-check.sh --write` and `./Scripts/context-pack.sh --write`. Do not edit generated docs by hand.
12. **Version is a contract.** `VERSION`, `MARKETING_VERSION` (Debug + Release), `CHANGELOG.md`, and the git tag `vX.Y.Z` move together via `./Scripts/version.sh` / `./Scripts/release.sh` (see `docs/VERSIONING.md`). Specs carry `Target-Version` and `Priority`; `./Scripts/sync-issues.sh` mirrors them to GitHub milestones/issues.
13. **No stubs, no dead scaffolding.** Do not add placeholder implementations, `notImplemented` branches, or unused types "for later". A type lands with its spec's implementation and tests. `Scripts/guardrails.sh` bans stubs outside the shrink-only `Scripts/stub-allowlist.txt` (currently empty; any entry is debt) and fails on stale entries.
14. **Untracked debt is banned.** Dead code is either deleted or listed in `.outskirts-baseline.json` (which may only shrink). Coverage is a ratchet in `coverage-baseline.json` (may only improve). No `// cov:ignore` without a reason and SPEC/ADR reference. No silent bypasses.
15. **Foreground voice only.** Share one native audio adapter per chat. Dictation edits drafts. Continuous live submission requires SPEC-050 qualification. Stop audio on approval, deactivation and workspace changes. Speech cannot resolve approvals (ADR-023).

## Layout

```
Sources/
  App/        @main, AppContainer, single window
  Domain/     value types: Message, ToolCall, ToolResult, Tool protocol, permission tiers
  Engine/     AgentLoop, ToolRegistry, ToolExecutor, ConversationStore, ModelProvider
  Inference/  MLXModelProvider, ModelCatalog, ModelDownloader
  Tools/      concrete tools + PathContainment
  UI/         ChatView and supporting SwiftUI views, DesignTokens
  Support/    ApprovalController, ProcessSandbox, Diagnostics
Tests/        Swift Testing suites (weight-free)
Prompts/      system.md + tool-guidance.md (target <= 2,500 tokens total)
Scripts/      build.sh, test.sh, check-invariants.sh
Vendor/       empty by design — see Vendor/README.md
```

## Guardrails

`./Scripts/check-invariants.sh` fails on:
- `static ... shared` singletons in `Sources/`
- legacy symbols (`OrchestrationGraph`, `ToolLoopHandler`, `EventBus`, `ToolAliasRegistry`, `FAISS`, `VectorStore`, `.ide/`, `RequestClassifier`, `MissionControl`)
- hardcoded deployment target below 27.0
- prompt files under `Prompts/` with no code reference

## When borrowing from Compass IDE

Port **modules, not architecture**. Read [docs/BORROW_FROM_COMPASS.md](docs/BORROW_FROM_COMPASS.md) first. Never import a Compass file that depends on `DependencyContainer`, `AppState`, `EventBus`, `AIMode`, or `ToolTaxonomy` until those dependencies have been replaced with local equivalents.
