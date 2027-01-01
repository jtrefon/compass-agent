# Compass Agent

[![CI](https://github.com/jtrefon/compass-agent/actions/workflows/ci.yml/badge.svg)](https://github.com/jtrefon/compass-agent/actions/workflows/ci.yml)
[![Release](https://github.com/jtrefon/compass-agent/actions/workflows/release.yml/badge.svg)](https://github.com/jtrefon/compass-agent/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A single-window, local-first agentic chat app for macOS 27+. No editor, no IDE, no RAG, no legacy compatibility.

Choose a folder to enable local list, search and read tools. Each folder has its own saved conversations. Selecting it restores the latest chat. Sensitive reads need approval each time.

## Local model

Choose **Verify or install local model** in the model menu to check the pinned files offline. Missing or damaged files download from the pinned Hugging Face revision (up to 3.1 GB). Compass checks SHA-256 digests before activating the staged directory and retains the prior directory with a .rollback suffix. Restart after repairing a loaded model to use the replacement.

## Dictation and spoken replies

Use the microphone or Option-Command-D to start dictating and again to finish. Review the finalized text in the composer before sending. Dictation requires microphone permission and an installed Apple speech model matching the Mac’s language. Compass keeps audio in memory only. Submitted text follows the same history rules as typed chat.

Turn on the speaker before sending to hear new replies. Turn it off to interrupt playback. Visible answers may contain private information even with credential filtering. Use headphones around others. Leaving the app or opening an approval stops speech. Approvals always require visual interaction.

Use the waveform or Option-Command-V for [live conversation](docs/LIVE_CONVERSATION.md). Select Finish, review the transcript and select Send. Interrupt starts a fresh turn. Escape ends the session. Hands-free submission stays gated on hardware qualification.

## Images and screenshots

Attach one image with the paperclip menu, drag a local file onto the composer, or use Paste Image (Shift-Command-V). Preview or remove it before sending. PNG, JPEG, HEIC and TIFF inputs are limited to 16 MiB and 32 megapixels. The app redraws them at up to 1,280 pixels on the longest edge and uses local Qwen vision. A text-only follow-up can refer to the prior answer. Attach the image again to inspect the pixels again.

With a folder selected, ask Compass to take a screenshot. Each request requires approval, macOS capture access and a target you select. Choose a window or display. For part of a display, enter x, y, width and height in points from its top left. Declining shares no image. A capture gives the agent no keyboard or pointer access.

Image bytes stay out of JSONL and diagnostics. Saved conversation text can include descriptions and text read from the image. Use History to start, reopen or delete a chat and manage pinned instructions. The app reads up to 8 KiB per root instruction file in AGENTS.md then COMPASS.md order. Pinned instructions take precedence within app policy.

## Shape of the product

- One window, one active conversation, one tool loop.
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
