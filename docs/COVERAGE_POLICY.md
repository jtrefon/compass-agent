# Coverage Policy

Coverage is a **ratchet**, not a vanity number. It is measured on the app target source files (`Sources/**`) from the `.xcresult` produced by `./Scripts/coverage.sh`. It never includes third-party package code (MLX, swift-syntax, swift-numerics).

## Rules

1. **No file may lose coverage.** For every existing file, `covered / executable` may not drop below the committed baseline, and uncovered executable lines may not increase.
2. **New files must meet their class floor immediately:**
   - **Pure logic** (`Sources/Domain`, `Sources/Engine`, `Sources/Tools`, `Sources/Support`): **95%**.
   - **Inference / UI / App** (`Sources/Inference`, `Sources/UI`, `Sources/App`): **60%**.
3. **Overall coverage may never drop** and must stay at or above the phase floor:

   | Phase | Scope | Overall floor | Pure-logic target |
   |---|---|---|---|
   | M0 (current bootstrap) | scaffold + specs + CI | 55% | 95% for new/changed files |
   | M1 (Phase 1 vertical slice) | MLX provider + read tool | 75% | 100% for files added in M1 |
   | M2 (Phase 2 core loop) | full MVP scope | 90% | 100% |

   To promote a phase, update `PHASE_FLOOR` in `Scripts/coverage_report.py` and this table in the same PR with a spec.
4. **`cov:ignore` annotations are debt.** Syntax: `// cov:ignore: <reason> SPEC-NNN|ADR-NNN`. The total count is recorded in `coverage-baseline.json` and may not increase. `guardrails.sh` rejects annotations without a reason and reference.
5. **Coverage is for behavior, not lines.** Tests must assert observable outcomes through the public contract. `outskirts` and clone detection stop test-only "touch the line" padding from passing as real coverage.

## What counts as covered

- `Domain` / `Engine` / `Tools` / `Support`: exercised by weight-free Swift Testing suites (scripted providers, temp workspaces, fake tools).
- `Inference`: `MLXModelProvider` request/event mapping and error paths are testable via injected scripted containers; weight-loading paths live in gated integration tests and are excluded from the unit floor via `cov:ignore` with a spec reference.
- `UI` / `App`: view logic and view models are tested where practical; the 60% floor acknowledges SwiftUI rendering is exercised by the gated UI/integration target, not unit tests.
- `README` / docs / scripts: not measured.

## Updating the baseline

```sh
./Scripts/coverage.sh --update-baseline   # runs tests, rewrites coverage-baseline.json
./Scripts/coverage.sh --no-run            # verify against the committed baseline using last export
```

`--update-baseline` exists for deliberate changes (new code with tests, planned deletions). A baseline update that lowers any file's ratio or raises the `cov:ignore` count should be rejected in review unless the linked spec explains the deletion.
