# Architecture

## One sentence

A single SwiftUI window drives one `AgentLoop` over one `ModelProvider` and one `ToolExecutor`; all state is owned by `AppContainer` and persisted as JSONL in Application Support.

## Data flow

```
User prompt ──► ChatView ──► ConversationViewModel
                                  │
                                  ▼
                           AppContainer.agentLoop.run(messages, tools)
                                  │
              ┌───────────────────┴────────────────────┐
              ▼                                        ▼
     ModelProvider.stream(...)                  ToolExecutor.execute(...)
     (MLXModelProvider via                       (schema → path containment
      MLXLMCommon.ChatSession +                   → approval → timeout → result)
      MLXGuidedGeneration)                                │
              │                                           ▼
              └──── tool calls ◄────────────────── concrete Tool in Tools/
                                  │
                                  ▼
                   append assistant + tool messages
                                  │
                                  ▼
                  ConversationStore (append-only JSONL)
                                  │
                                  ▼
                        ChatView streams updates
```

## Layers and ownership

| Layer | Responsibility | Never does |
|---|---|---|
| `App/` | Process lifetime, `AppContainer`, single `NSWindow` / `WindowGroup`, environment injection | Business logic, global state |
| `Domain/` | Value types (`ChatMessage`, `ToolCall`, `ToolResult`, `PermissionTier`), `Tool` protocol | I/O, concurrency, UI |
| `Engine/` | `AgentLoop`, `ToolRegistry`, `ToolExecutor`, `ConversationStore`, `ModelProvider` | Know a specific model, provider SDK, or SwiftUI view |
| `Inference/` | `MLXModelProvider`, `ModelCatalog`, `ModelDownloader`, prompt assembly | Tool execution, file I/O outside model cache |
| `Tools/` | Concrete tools (`read`, `write`, `edit`, `search`, `bash`) + `PathContainment` | Approval decisions, raw shell invocation without sandbox |
| `UI/` | SwiftUI views, `DesignTokens`, `ChatViewModel` | Direct I/O, direct service singletons |
| `Support/` | `ApprovalController`, `ProcessSandbox`, `Diagnostics` | Model or tool semantics |

## Core contracts (defined in `Sources/Domain` and `Sources/Engine`)

```swift
protocol ModelProvider: Sendable {
    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error>
}

enum ModelEvent: Sendable {
    case textDelta(String)
    case reasoningDelta(String)
    case toolCalls([ToolCall])
    case completed(usage: TokenUsage)
}

protocol Tool: Sendable {
    static var name: String { get }
    static var description: String { get }
    static var tier: PermissionTier { get }
    static var schema: JSONSchema { get }
    static var timeout: Duration { get }
    func run(arguments: [String: JSONValue], signal: AgentSignal) async throws -> ToolResultPayload
}

enum PermissionTier: String, Sendable {
    case readOnly       // auto-approved
    case workspaceWrite // confined to workspaceRoot; auto or setting-gated
    case shell          // explicit approval + sandbox-exec every invocation
}
```

`JSONSchema` and `JSONValue` are small local value types — no external JSONSchema dependency in MVP. Tool definitions are generated from the same `schema` used to validate arguments, so prompt and runtime can never diverge.

## AgentLoop (the only loop)

```
for iteration in 0..<maxIterations:          // default 12, hard cap 24
    let events = provider.stream(messages, definitions, signal)
    accumulate text deltas into one assistant message
    if toolCalls.isEmpty: commit assistant; return
    commit assistant (with toolCalls)
    for call in toolCalls:
        let result = try await executor.execute(call, signal: signal)
        commit tool result
    continue
throw AgentLoopError.iterationCap
```

Properties:
- **Cancellation is cooperative and checked at every await boundary.** Stop cancels the `AgentSignal` and, if a shell is running, terminates the child process group.
- **History is append-only and immutable** once committed. No hidden control messages, no late rewriting of tool results.
- **No response classification.** Every user turn enters the same loop. There is no "fast path", "researcher phase", or "PM node".

## Inference

Upstream `mlx-swift-lm` 3.33.0 provides capabilities that replace several Compass subsystems:

| Compass hand-rolled code | Upstream replacement |
|---|---|
| `NativeMLXGenerator` custom token loop + `IncrementalStreamingDetokenizer` | `MLXLMCommon.ChatSession.streamDetails(to:) -> AsyncThrowingStream<Generation, Error>` yielding `.chunk`, `.reasoning`, `.toolCall`, `.completed` — map directly to `ModelEvent` |
| 7 `StreamingPipeline` parsers + `ToolMarkupStripper` (384 LOC) | `MLXGuidedGeneration` (grammar-constrained decoding) + `MLXLMCommon.ToolCallFormat` / `ToolCall` |
| Custom `ConversationKVCache` persistence | `ChatSession` KV cache + `savePromptCache` / `restore` |
| Custom model downloader and file store | `ModelConfiguration` + `MLXHuggingFace` / `LLMModelFactory` |
| Tests requiring 3.5 GB HF weights | `MLXScriptedLM` deterministic models |

MLX weights are downloaded on demand into `Application Support/Compass Agent/models/`. Model selection is a single pinned default in `ModelCatalog` for MVP; no model marketplace.

## Persistence

`ConversationStore` writes append-only JSONL files under `Application Support/Compass Agent/conversations/<uuid>.jsonl`:
- line 1: conversation header (id, workspaceRoot path, createdAt, modelId)
- subsequent lines: `message` records (assistant, user, toolCall, toolResult) with stable ids

Atomic append with `O_APPEND | O_DSYNC` on a single file descriptor per store instance. No sidecar files, no id-mapping corruption modes, no SQLite required for MVP.

## Concurrency

- `AgentLoop`: `actor`, owns the in-flight turn and `AgentSignal`.
- `ToolExecutor`: `actor`, serializes writes per normalized path and enforces timeouts via `Task` + deadline (never a removal-on-expiry countdown).
- `ConversationStore`: `actor`.
- `ChatViewModel`: `@MainActor ObservableObject`, subscribes to loop events and updates SwiftUI state.
- `MLXModelProvider`: `actor`, owns one loaded `ModelContainer` and one `MLXInferenceLock`; unload on memory pressure via `DispatchSource.makeMemoryPressureSource(.warning)`, never on user Stop.

No `@unchecked Sendable` in MVP. If one becomes unavoidable, document why in `docs/DECISIONS.md`.
