# SDLC Workflow — Spec → Red → Green → Harden → Ship

This is the locked workflow for Compass Agent. Every change follows it; CI enforces the mechanical parts.

## Stages

| Stage | Artifact | Exit criterion | Enforced by |
|---|---|---|---|
| **0. Context** | `AGENTS.md` → `docs/CONTEXT.md` | Session knows invariants, architecture, active ACs, pins | `context-pack.sh --check` |
| **1. Spec** | `specs/SPEC-NNN-*.md` (`Status: red`) | 3–8 ACs with Given/When/Then, ADR refs, non-goals | `spec-check.sh` |
| **2. Red** | `Tests/*.swift` annotated `// spec: SPEC-NNN-ACk` | New tests fail for the right reason; no `Sources/` changes in these commits | `red-green.sh`, commit history |
| **3. Green** | `Sources/**` changes | All tests pass; no new dead code, clones, lint violations, or coverage debt | `preflight.sh`, CI |
| **4. Harden** | Spec `Status: green`, `Verified:` date; docs/context regenerated | Traceability/context byte-match generation; coverage ratchet respected | `spec-check.sh --write`, `context-pack.sh --write` |
| **5. Ship** | Conventional commit(s) with `Spec:` trailer | `main` green; PR required checks pass | Branch protection |

## Commit protocol

- Conventional subject: `type(scope): summary` (`feat|fix|refactor|perf|docs|test|spec|chore|build|ci`), ≤ 72 chars.
- `feat:` and `fix:` commits **require** a `Spec: SPEC-NNN` trailer (checked by `.githooks/commit-msg`).
- **Test-first history is mandatory**: for any range containing `feat:`/`fix:` commits, the first commit touching `Tests/` or `specs/` must come before the first commit touching `Sources/`. Do not squash-merge `feat`/`fix` PRs — use merge commits or rebase so history is preserved. (`refactor:`/`docs:`/`chore:`/`ci:`/`test:` are exempt from red-green but still pass every other gate.)
- One logical change per PR; keep it small enough to review in one sitting.

## Definition of Done

A change is done only when all of these hold:

1. Spec exists/updated; every AC has a test or script verifier; `docs/TRACEABILITY.md` regenerated.
2. `./Scripts/preflight.sh` passes locally.
3. `./Scripts/context-pack.sh --write` run if architecture, specs, ADRs, or pins changed.
4. No new `outskirts:ignore`, `cov:ignore`, or baseline entries (or an ADR explains why).
5. No stubs: implemented behavior only, no `notImplemented` placeholder, and `Scripts/stub-allowlist.txt` only shrinks. If an architectural decision changed, an ADR is added to `docs/DECISIONS.md` and referenced from the spec.
6. Spec front matter has `Target-Version` + `Priority`; run `./Scripts/sync-issues.sh` when specs are added or change version/priority. Releases go through `./Scripts/release.sh` (see `docs/VERSIONING.md`).

## The gate pipeline (fast → slow)

```
guardrails.sh     architecture, concurrency, banned APIs, layering, file size   ~1s
lint.sh           swiftlint --strict + swiftformat --lint                       ~2s
spec-check.sh     spec format, AC↔test traceability, traceability freshness     ~0.2s
context-pack.sh   docs/CONTEXT.md freshness                                     ~0.1s
deps-check.sh     SPM pin allowlist, Vendor empty, gitleaks secrets             ~1s
clone-check.sh    PMD CPD duplicate detection (Sources 40 tokens, Tests 80)     ~2s
build.sh          xcodebuild Debug, Swift 6 strict concurrency, warnings=error
coverage.sh       tests + coverage ratchet + per-file floors                    ~20-60s
dead-code.sh      outskirts strict scan with shrinking baseline
red-green.sh      PR-only test-first history verification
```

`./Scripts/preflight.sh` runs the fast gates plus build, coverage, and dead-code. `--fast` runs only the fast gates; the pre-commit hook uses it. CI runs the same scripts on `xcode-27`.

## Bug fixes and regressions

1. Write/extend the spec AC for the broken behavior.
2. Add the failing test first (red).
3. Fix, verify green, update `Verified:` date.
4. If a gate let the bug through, add the missing gate or rule to the same change.

## Change types and gates

| Change | red-green | spec | coverage | dead code | clones |
|---|---|---|---|---|---|
| `feat:` / `fix:` | required | required | ratchet + new-file floors | strict | yes |
| `refactor:` | exempt | spec if behavior contract changes | ratchet only | strict | yes |
| `perf:` | recommended (benchmark spec) | spec recommended | ratchet | strict | yes |
| `docs:` / `chore:` / `ci:` / `test:` / `spec:` | exempt | n/a | ratchet | strict | yes |

## Escalation / exemptions

There are no silent bypasses. Any permanent exception requires an ADR entry, a comment in code referencing it (`// guardrail:allow <thing> ADR-NNN`), and explicit review. Temporary bootstrap debt lives only in committed, shrinking baselines (`coverage-baseline.json`, `.outskirts-baseline.json`).
