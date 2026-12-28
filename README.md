# Compass Agent

[![CI](https://github.com/jtrefon/compass-agent/actions/workflows/ci.yml/badge.svg)](https://github.com/jtrefon/compass-agent/actions/workflows/ci.yml)
[![Release](https://github.com/jtrefon/compass-agent/actions/workflows/release.yml/badge.svg)](https://github.com/jtrefon/compass-agent/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A single-window, local-first agentic chat app for macOS 27+. No editor, no IDE, no RAG, no legacy compatibility.

Choose a folder to enable local list, search and read tools. Switching folders starts a fresh conversation. Sensitive reads need approval each time.

## Shape of the product

- One window, one conversation, one tool loop.
- Built-in inference via upstream `mlx-swift` / `mlx-swift-lm` (in-process MLX, Apple Silicon).
- Tool-calling via `MLXGuidedGeneration` (grammar-constrained) — no custom tool-markup parsers.
- Read-only workspace tools with sandboxed search. Shell execution is deferred.
- App state lives in `Application Support`, never inside the user's project directory.

## Requirements

| | |
|---|---|
| macOS | 27.0+ |
| Xcode | 27.3+ |
| Swift | 6.4 (Swift 6 language mode, strict concurrency) |
| Hardware | Apple Silicon (MLX / Metal) |
| Dependencies | `mlx-swift` 0.33.1, `mlx-swift-lm` 3.33.0 — upstream SPM, no vendored fork |
| Build inputs | `brew install ripgrep pcre2` under `/opt/homebrew`. Xcode bundles the search executable, library and licenses. No Homebrew runtime required. |
| First-time setup | `xcodebuild -downloadComponent MetalToolchain` (required to compile MLX Metal shaders) |

## Build and workflow

```sh
./Scripts/install-hooks.sh   # enable pre-commit (fast gates) + commit-msg checks
./Scripts/preflight.sh       # all gates: lint, spec, context, deps, clones, build, coverage, dead code
./Scripts/preflight.sh --fast
./Scripts/build.sh           # xcodebuild (Debug)
./Scripts/coverage.sh        # tests + coverage ratchet
./Scripts/offline-smoke.sh   # optional after coverage, requires cached weights and denies outbound IP
./Scripts/spec-check.sh --write   # regenerate docs/TRACEABILITY.md
./Scripts/context-pack.sh --write # regenerate docs/CONTEXT.md
```

Verified on macOS 27.3.1 / Xcode 27.3 / Swift 6.4.4.

## Start here

0. [docs/PRODUCT_THESIS.md](docs/PRODUCT_THESIS.md) — what makes a world-class agent: 2026 public pain points → root cause → our spec · [ROADMAP.md](ROADMAP.md) · [docs/FEATURES.md](docs/FEATURES.md)
1. [AGENTS.md](AGENTS.md) — invariants and workflow entry point
2. [docs/CONTEXT.md](docs/CONTEXT.md) — generated single-file context pack (start every AI/human session here)
3. [docs/WORKFLOW.md](docs/WORKFLOW.md) — spec → red → green → harden → ship SDLC
4. [docs/ANTI_SLOP.md](docs/ANTI_SLOP.md) — every CI gate, threshold, and rationale
5. [docs/COVERAGE_POLICY.md](docs/COVERAGE_POLICY.md) — coverage ratchet and floors
6. [specs/](specs/) — behavior specs and acceptance criteria; [docs/TRACEABILITY.md](docs/TRACEABILITY.md) is their generated matrix
7. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · [docs/MVP_SCOPE.md](docs/MVP_SCOPE.md) · [docs/DECISIONS.md](docs/DECISIONS.md) · [docs/SECURITY.md](docs/SECURITY.md)
8. [docs/BORROW_FROM_COMPASS.md](docs/BORROW_FROM_COMPASS.md) — what (not) to port from `~/Projects/osx/osx-ide`
9. [docs/VERSIONING.md](docs/VERSIONING.md) — SemVer rules, release process, GitHub milestone/issue linkage
10. [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md) — ready-to-run prompt for Phase 1

## Relationship to Compass IDE

This is a fresh repository, not a fork. `~/Projects/osx/osx-ide` (to be rebranded `compass-ide`) remains the source of reusable MLX and tooling insights, but none of its IDE architecture is inherited. See [docs/BORROW_FROM_COMPASS.md](docs/BORROW_FROM_COMPASS.md).

## License

[MIT](LICENSE) © Jack Trefon
