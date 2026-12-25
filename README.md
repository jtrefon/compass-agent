# Compass Agent

A single-window, local-first agentic chat app for macOS 27+. No editor, no IDE, no RAG, no legacy compatibility.

**Status: bootstrap** — architecture, contracts, docs, and build scaffold are in place; implementation proceeds via [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md).

## Shape of the product

- One window, one conversation, one tool loop.
- Built-in inference via upstream `mlx-swift` / `mlx-swift-lm` (in-process MLX, Apple Silicon).
- Tool-calling via `MLXGuidedGeneration` (grammar-constrained) — no custom tool-markup parsers.
- Explicit permission tiers and a sandboxed shell from day one.
- App state lives in `Application Support`, never inside the user's project directory.

## Requirements

| | |
|---|---|
| macOS | 27.0+ |
| Xcode | 27.3+ |
| Swift | 6.4 (Swift 6 language mode, strict concurrency) |
| Hardware | Apple Silicon (MLX / Metal) |
| Dependencies | `mlx-swift` 0.33.1, `mlx-swift-lm` 3.33.0 — upstream SPM, no vendored fork |
| First-time setup | `xcodebuild -downloadComponent MetalToolchain` (required to compile MLX Metal shaders) |

## Build

```sh
./Scripts/build.sh       # xcodebuild (Debug)
./Scripts/test.sh        # invariant guardrail + Swift Testing, headless, no weights required
```

Verified on macOS 27.3.1 / Xcode 27.3 / Swift 6.4.4: build succeeds and 6 weight-free tests pass.

## Start here

1. [AGENTS.md](AGENTS.md) — invariants for anyone (human or AI) working in this repo
2. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — layers, data flow, and contracts
3. [docs/MVP_SCOPE.md](docs/MVP_SCOPE.md) — what ships in MVP and what is explicitly deferred
4. [docs/DECISIONS.md](docs/DECISIONS.md) — architecture decision records
5. [docs/BORROW_FROM_COMPASS.md](docs/BORROW_FROM_COMPASS.md) — what to port from `~/Projects/osx/osx-ide` and what to leave behind
6. [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md) — ready-to-run prompt to implement Phase 1

## Relationship to Compass IDE

This is a fresh repository, not a fork. `~/Projects/osx/osx-ide` (to be rebranded `compass-ide`) remains the source of reusable MLX and tooling insights, but none of its IDE architecture is inherited. See [docs/BORROW_FROM_COMPASS.md](docs/BORROW_FROM_COMPASS.md).
