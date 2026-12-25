# Vendor

Intentionally empty.

Dependencies come from upstream SPM (see `Package.swift`): `mlx-swift 0.33.1` and `mlx-swift-lm 3.33.0`.

Only add a vendored copy here if upstream cannot supply a required capability or fix. If that happens:
1. Record the exact upstream tag and the reason in `docs/DECISIONS.md`.
2. Keep the diff minimal and document it in `Vendor/PATCHES.md`.
3. Never vendor build artifacts (`.build/`, `.xcframework`, prebuilt `.a` blobs).

Do not copy `Vendor/mlx-swift-lm` from Compass IDE — that fork is based on the 0.31.x era and predates upstream `ChatSession`, `MLXGuidedGeneration`, reasoning channels, and `MLXScriptedLM`.
