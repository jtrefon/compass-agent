# Anti-Slop Policy

AI-generated code fails in predictable ways: duplicated implementations with renamed symbols, dead helpers, unused imports/parameters, bloated prose in prompts, and tests written to assert whatever the code happens to do. Every gate below targets one of those failures and fails closed.

## Gate matrix

| Failure mode | Gate | Threshold / rule | Where |
|---|---|---|---|
| Duplicate logic (copy-paste with renames) | PMD CPD, Swift grammar | Sources: ≥ 40 normalized tokens (identifiers + literals ignored). Tests: ≥ 80 tokens (literals ignored). | `Scripts/clone-check.sh` |
| Dead declarations / imports / conformances | outskirts (maintained Periphery fork) | `strict: true` + `strict_baseline: true`. New finding fails. Baseline entries must be pruned when fixed. | `.outskirts.yml`, `Scripts/dead-code.sh` |
| Assign-only properties, unused parameters | outskirts built-in rules | Same as above; protocol-mandated parameters are tracked in the baseline until the protocol consumer exists. Any `// outskirts:ignore` must cite a `SPEC-NNN`/`ADR-NNN` on the same line. | `.outskirts.yml`, `Scripts/guardrails.sh` |
| Lint / style / complexity | SwiftLint `--strict` | Zero warnings. Complexity ≤ 12, function ≤ 60 lines, file ≤ 400 lines, type ≤ 250 lines, nesting ≤ 2, no force cast/try/unwrap, no TODO. | `.swiftlint.yml` |
| Formatting drift | SwiftFormat `--lint` | Zero diffs. | `.swiftformat` |
| Compiler warnings | xcodebuild | `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`, Swift 6 strict concurrency | `project.pbxproj` |
| Crash-prone / unsound Swift | `guardrails.sh` | Banned: `@unchecked Sendable`, `nonisolated(unsafe)`, `unsafeBitCast`, `unsafeDowncast`, pointer APIs, `Task.detached` | `Scripts/guardrails.sh` |
| Architecture erosion | `guardrails.sh` | Layering (Domain ↛ SwiftUI/AppKit/MLX, Engine ↛ UI/MLX, …), no singletons, no EventBus, no `.ide/`, `Process()` only in `RunCommandTool` / `SearchFilesTool` | `Scripts/guardrails.sh` |
| Legacy resurrection | `guardrails.sh` | Banned identifiers: `OrchestrationGraph`, `ToolLoopHandler`, `ToolAliasRegistry`, `RequestClassifier`, `MissionControl`, `ToolMarkupStripper`, `FAISS`, `VectorStore` | `Scripts/guardrails.sh` |
| Spec/test drift | `spec-check.sh` | Every AC verified; every `// spec:` valid; `docs/TRACEABILITY.md` byte-exact | `Scripts/spec_check.py` |
| Stale context/docs | `context-pack.sh --check` | `docs/CONTEXT.md` byte-exact | `Scripts/context_pack.py` |
| Orphan prompts | `guardrails.sh` | Every `Prompts/*.md` referenced from `Sources/` | `Scripts/guardrails.sh` |
| Unjustified coverage holes | coverage ratchet | See `docs/COVERAGE_POLICY.md`; `cov:ignore` needs reason + SPEC/ADR | `Scripts/coverage.sh` |
| Dependency creep | `deps-check.sh` | SPM roots limited to mlx-swift, mlx-swift-lm, swift-numerics, swift-syntax; `Vendor/` must stay empty | `Scripts/deps-check.sh` |
| Secrets / personal keys | gitleaks | Default rules + repo config; zero findings | `Scripts/deps-check.sh` |
| Stub / placeholder implementations | `guardrails.sh` | `not implemented` placeholders banned outside shrink-only `Scripts/stub-allowlist.txt`; stale entries fail | `Scripts/guardrails.sh` |
| Unbounded files | `guardrails.sh` | Source files > 400 lines fail | `Scripts/guardrails.sh` |
| Test-first violation | `red-green.sh` | First Tests/specs commit precedes first Sources commit for feat/fix ranges | `Scripts/red-green.sh` |

## Baseline discipline (bounded debt)

Two committed baselines exist, both ratchets:

- `coverage-baseline.json` — generated only via `./Scripts/coverage.sh --update-baseline`. Represents the **maximum** uncovered lines and **minimum** ratio per file. CI fails if any metric moves the wrong way.
- `.outskirts-baseline.json` — generated only via `outskirts scan … --write-baseline`. With `strict_baseline: true`, stale entries fail CI and must be pruned. Never add entries silently; a PR that adds findings must instead fix them or justify a spec change.

## What we deliberately do not gate (yet)

- **Mutation testing** — no mature Swift 6.4/MLX toolchain integration; revisit after M2.
- **Diff-coverage line mapping** — xcresult coverage archives expose per-file counts, not per-line hit maps as stable JSON; the per-file ratchet plus new-file floors approximate it. Revisit if Apple adds a supported export.
- **Style/philosophy heuristics** (comment density, naming opinions) — false-positive generators; review handles these.
- **Prompt token budgets** — checked by review and a future benchmark spec.
