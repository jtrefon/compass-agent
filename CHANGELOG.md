# Changelog

All notable changes to Compass Agent are documented here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Version rules: `docs/VERSIONING.md`.

## [Unreleased]

## [0.1.0] - 2026-12-25

### Added

- Bootstrap of the single-window macOS 27+ agent app (SwiftUI, Swift 6 strict concurrency, upstream `mlx-swift 0.33.1` / `mlx-swift-lm 3.33.0`).
- Domain contracts (`ChatMessage`, `ToolCall`, `ToolResult`, `JSONValue`/`JSONSchema`, `PermissionTier`, `AgentSignal`, `Tool`, `ModelProvider`).
- Single bounded `AgentLoop`, `ToolRegistry`, `ToolExecutor` (schema validation, path containment, approval, deadline timeout), append-only JSONL `ConversationStore`, `ReadFileTool`, `PathContainment`.
- Spec-driven SDLC: specs with traceable acceptance criteria (`SPEC-000`–`SPEC-004`), generated `docs/TRACEABILITY.md` and `docs/CONTEXT.md`, ADR-001–ADR-014.
- Anti-AI-slop CI on `xcode-27`: guardrails, SwiftLint/SwiftFormat, PMD CPD clone detection, outskirts dead-code scan with strict baseline, gitleaks, coverage ratchet, test-first history check, red→green workflow.
- MIT license, roadmap, versioning and release automation.
