# Versioning and Release Process

Compass Agent follows [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html): `MAJOR.MINOR.PATCH`. The version is part of the contract, not a marketing label.

## Source of truth

Every version appears consistently in:

| Artifact | Field |
|---|---|
| `VERSION` | bare `X.Y.Z` (source of truth) |
| `compass-agent.xcodeproj` | `MARKETING_VERSION = X.Y.Z` (Debug + Release target configs) |
| `CHANGELOG.md` | `## [X.Y.Z] - YYYY-MM-DD` section (Keep a Changelog) |
| Git tag | annotated `vX.Y.Z` |
| GitHub Release | generated from the CHANGELOG section for the tag |
| GitHub Milestone | `vX.Y.Z`, grouping the spec issues targeted at that version |

`./Scripts/version.sh check` (run in preflight and CI) fails when these drift.

## What each number means

| Bump | Contract for this project |
|---|---|
| **MAJOR** (`X.0.0`) | Breaking change to a user-visible or external contract: removal or incompatible change of a green acceptance criterion, incompatible `ConversationStore` JSONL format, change to `Tool`/`ModelProvider` protocols, a security-tier semantics change, or dropping a supported macOS major version. Requires an ADR and a migration note in `CHANGELOG.md`. |
| **MINOR** (`0.X.0`) | New capability shipped as green spec(s) targeted at this version — new tools, provider, UI surface, context feature — without breaking existing green ACs. This is the normal release cadence while pre-1.0. |
| **PATCH** (`0.0.X`) | Backwards-compatible failure fixes, performance improvements, dependency patch updates, docs/tooling. A patch may add ACs to an existing spec (regression coverage) but introduces no new spec-backed capability. |

### Pre-1.0 policy

Versions are `0.MINOR.PATCH` until the MVP gate (`1.0.0`). Per SemVer, 0.x may include breaking changes; in this project that is rare and must be recorded under **Changed** with an ADR. `0.1.0` is the bootstrap; `1.0.0` is defined by `ROADMAP.md` (all P0/P1 specs green, coverage ≥ 90%, performance budgets met, notarized build).

## Spec ↔ version linkage

Specs carry two extra front-matter fields:

- `Target-Version: X.Y.Z` — the release where the AC first ships green.
- `Priority: P0 | P1 | P2 | P3` — `P0` blocks its milestone, `P1` is expected for 1.0, `P2`/`P3` are refinements.

A GitHub issue is created per spec via `./Scripts/sync-issues.sh`, labeled `spec` + `priority:Pn`, assigned to the milestone matching `Target-Version`, and linked as a sub-issue of that version's epic issue. PRs close the issue with `Closes #N` and carry the `Spec: SPEC-NNN` trailer. The milestone is complete when every issue in it is closed.

## Release workflow

```sh
# 1. Ensure CHANGELOG [Unreleased] has the release notes, spec issues in the milestone are closed.
./Scripts/release.sh patch    # or minor / major
```

`release.sh` runs full `preflight.sh`, bumps `VERSION` + `MARKETING_VERSION` + `CHANGELOG`, regenerates `docs/CONTEXT.md`, commits `chore(release): vX.Y.Z`, tags `vX.Y.Z`, pushes `main` and the tag. The tag push triggers `.github/workflows/release.yml`, which verifies `version.sh check`, reruns static gates + tests, and publishes a GitHub Release using the CHANGELOG section as notes.

Manual dry run without pushing:

```sh
./Scripts/version.sh bump minor
./Scripts/version.sh check
./Scripts/changelog_section.py "$(./Scripts/version.sh show)"
```

## Milestones and cadence

Milestones are named `vX.Y.Z` (`v0.2.0` … `v0.9.0`, `v1.0.0`) with the roadmap scope in `ROADMAP.md`. There is no date-based release train until 1.0; a version ships when its P0 specs are green and `preflight.sh` passes. `0.Y.0` releases may include any number of green MINOR-targeted specs; fixes afterwards increment PATCH.
