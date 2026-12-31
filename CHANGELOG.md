# Changelog

All notable changes to Compass Agent are documented here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Version rules: `docs/VERSIONING.md`.

## [Unreleased]

## [0.5.0] - 2026-12-31

### Added

- Dictate on device into an editable draft with ⌥⌘D. Opt into spoken replies separately. Audio stops on cancellation, approval or app deactivation.
- Verify pinned local model downloads and repair installations from the model menu.
- Qualify a separate Qwen MTP head with paired Release benchmarks and live safety and outcome tests. Standard decoding remains the app default. The optional head is external to this release.

### Fixed

- Preserve user-provided identifiers in recall prompts and record first-delta timing for tool-only responses.
- Await sandboxed search helper exit without blocking concurrent searches.

## [0.4.0] - 2026-12-30

### Added

- Interpret local image attachments and individually approved screenshots with Qwen vision. Capture a selected window, display or region through ScreenCaptureKit.
- Resume workspace chats, recover truncated JSONL tails, pin instructions and inspect estimated context use in History.
- Limit repeated calls, elapsed time, token estimates, tool counts and result bytes. Retain read and search evidence across compaction.
- Evaluate 30 offline scenarios using scripted providers in preflight and installed weights with `./Scripts/outcomes.sh`.

### Changed

- Skip vision tensors when loading the local model for text-only conversations.

## [0.3.0] - 2026-12-28

### Added

- Choose a folder and investigate it with paginated listings, sandboxed ripgrep search and bounded reads. Sensitive paths require one-time approval. Changing folders resets the chat.
- Constrain local Qwen tool calls using registered schemas and record guidance metadata in local traces. Disable remote Markdown attachment loading.

### Runtime

- Include ripgrep and PCRE2 in the app with their licenses. Search runs without a Homebrew installation.
- Remove duplicate MLX runtime linkage. Overlap fresh tokenizer setup with model construction and reuse grammar vocabulary across turns.

## [0.2.1] - 2026-12-26

### Fixed

- Local inference caps reusable MLX buffers at 64 MiB and validates the chat template while loading weights. The release gate measures the original prompts and the real tool workload separately (SPEC-038).

- Stop withdraws pending approvals and cancels streaming. Cancelled tools cannot proceed after authorization.
- Read scans at most 1 MiB plus a one-byte overflow probe and returns at most 64 KiB from regular files. Declared argument types, enums and integer ranges are checked.
- The inference queue test confirms arrival order. Release benchmarks verify tool use, sample memory during generation, exercise 20 live turns and require current-revision results (SPEC-034).

## [0.2.0] - 2026-12-26

### Added

- **Rich markdown rendering (SPEC-033, ADR-019):** assistant replies render through Textual `StructuredText` — block views for headings, lists, quotes, and tables; Prism syntax highlighting with an app-palette `HighlighterTheme`; https-only image policy (model output is untrusted); soft-break promotion outside fenced code so the model's line structure survives rendering.
- **Transcript scroll-follow and composer sizing (SPEC-007):** the transcript follows the newest streamed output, and the composer starts single-line-sized and grows only for multiline input, clamped 34–140pt.
- **Local inference (SPEC-005):** `MLXChatEngine` runs upstream `ChatSession` in-process with the pinned Qwen3.5-4B model; `MLXModelProvider` streams text, reasoning, tool calls, and usage through `ChatSession.streamDetails`, keeps the loaded model across Stop, and forwards cancellation.
- **Model catalog & storage (SPEC-006):** pinned `ModelSpec` with required-file minimums, `ModelStore` downloads with progress and one retry on truncated files, verified offline cache, all files under `Application Support/Compass Agent/models`.
- **Resource governor (SPEC-030):** load headroom authorization, bounded KV cache + prefill chunking from `InferenceSettings`, RSS ceiling abort, FIFO single-inference slot, OS memory-pressure unload with transparent reload, and a hard reasoning-token budget so answers are never starved.
- **Streaming UI (SPEC-007):** live draft assistant messages in `AgentLoop`, separate `reasoning` field on `ChatMessage`, Stop preserving partial output as incomplete, recoverable inline errors, and a macOS 27 Liquid Glass single-window interface with header pills, tool-call chips, approval card, and offscreen render tests.
- `swift-transformers 1.4.0` added as the app-supplied `TokenizerLoader` required by upstream `mlx-swift-lm 3.33.0` (ADR-003 updated, dependency allowlist extended).
- Gated real-weight smoke tests (`Scripts/mlx-smoke.sh`) proving local text generation and structured tool calls against the downloaded Qwen3.5-4B model.
- **Performance budgets and benchmarks (SPEC-023):** gated Release benchmark harness (`Scripts/benchmark.sh` + `Tests/LocalBenchmarkTests.swift`) records model load time, TTFT, decode tok/s, and peak RSS to `.build/benchmark-results.json`; the committed `BENCHMARKS.md` baseline and the >10% regression gate (`Scripts/benchmark_check.py`) are wired into `release.sh`.
- Stub allowlist emptied; `notImplemented` placeholder removed.

### Fixed

- **Markdown line structure (SPEC-007-AC6/AC7):** assistant replies no longer render as one glued paragraph; markdown block markers render explicitly; dark-mode inline code chips and fenced code blocks adapt to the color scheme instead of painting broken dark boxes.
- **Release launch crash:** ad-hoc-signed Release apps refused to load embedded MLX frameworks (dyld Team-ID mismatch under hardened runtime). `ENABLE_HARDENED_RUNTIME` is now off in every configuration (ADR-018); Release builds launch like Debug.

### Changed

- Retired the in-house `ChatMarkdown` renderer in favor of Textual (ADR-019); the dependency allowlist gained `textual` and its transitive runtime deps (`swift-concurrency-extras`, `swiftui-math`).

## [0.1.0] - 2026-12-25

### Added

- Bootstrap of the single-window macOS 27+ agent app (SwiftUI, Swift 6 strict concurrency, upstream `mlx-swift 0.33.1` / `mlx-swift-lm 3.33.0`).
- Domain contracts (`ChatMessage`, `ToolCall`, `ToolResult`, `JSONValue`/`JSONSchema`, `PermissionTier`, `AgentSignal`, `Tool`, `ModelProvider`).
- Single bounded `AgentLoop`, `ToolRegistry`, `ToolExecutor` (schema validation, path containment, approval, deadline timeout), append-only JSONL `ConversationStore`, `ReadFileTool`, `PathContainment`.
- Spec-driven SDLC: specs with traceable acceptance criteria (`SPEC-000`–`SPEC-004`), generated `docs/TRACEABILITY.md` and `docs/CONTEXT.md`, ADR-001–ADR-014.
- Anti-AI-slop CI on `xcode-27`: guardrails, SwiftLint/SwiftFormat, PMD CPD clone detection, outskirts dead-code scan with strict baseline, gitleaks, coverage ratchet, test-first history check, red→green workflow.
- MIT license, roadmap, versioning and release automation.
