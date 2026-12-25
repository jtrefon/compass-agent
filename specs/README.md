# Specs

Every behavior change starts here. A spec is small (one behavior area, 3–8 acceptance criteria), versioned in git, and mechanically linked to tests.

## Rules

1. File name: `specs/SPEC-NNN-short-slug.md` (zero-padded, never renumbered, never reused).
2. Front matter fields are mandatory:
   - `ID: SPEC-NNN`
   - `Status:` one of `draft | red | green | deprecated`
   - `Owner:` GitHub handle
   - `Created:` / `Verified:` ISO dates
   - `ADRs:` comma-separated ADR IDs or `none`
3. Every acceptance criterion has a stable ID `SPEC-NNN-ACk` and a **Given / When / Then** sentence.
4. Each AC is implemented by at least one test annotated with `// spec: SPEC-NNN-ACk` immediately above the test declaration. Process-only ACs use `Verified-By: script:<path>` instead.
5. A test may reference at most one primary AC via `// spec:`; helper assertions are not separately tagged.
6. `Status: green` means every AC has a passing test at the recorded `Verified:` commit. `Status: red` means the tests exist and fail (the test-first commit).
7. Changing code covered by a green spec requires updating or re-verifying that spec in the same change. `Scripts/spec-check.sh` enforces traceability and freshness; `docs/TRACEABILITY.md` is generated and committed.
8. Process specs (`SPEC-000`) are verified by scripts, not tests.

## Workflow

```
SPEC (draft) ─► write ACs + failing tests (status: red) ─► implement ─► tests green (status: green)
             └► docs/TRACEABILITY.md regenerated via ./Scripts/spec-check.sh --write
```

See `docs/WORKFLOW.md` for the full SDLC and `specs/TEMPLATE.md` for a starter file.
