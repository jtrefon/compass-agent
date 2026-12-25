---
ID: SPEC-016
Title: Packaging, signing, and notarization
Status: draft
Owner: "@jack"
Created: 2026-12-25
Verified: TBD
Target-Version: 0.5.0
Priority: P1
ADRs: ADR-010
---

# SPEC-016 — Packaging, signing, and notarization

## Context

The bootstrap only builds ad-hoc signed debug bundles. A distributable release needs a Release archive, Developer ID signing with hardened runtime, notarization/stapling, and a DMG whose version matches `VERSION`.

## Behavior

### SPEC-016-AC1 — Release archive is signed with hardened runtime

**Given** release signing credentials available in CI secrets  
**When** the release workflow archives the app  
**Then** the app is signed with Developer ID and hardened runtime and ad-hoc signing is never used as a silent fallback.

**Verified-By:** script:Scripts/release_check.sh

### SPEC-016-AC2 — Notarization and stapling succeed

**Given** a signed archive  
**When** notarization completes  
**Then** the ticket is stapled and `spctl -a -t exec` plus `stapler validate` succeed on the built app.

**Verified-By:** script:Scripts/release_check.sh

### SPEC-016-AC3 — DMG and checksum match the release version

**Given** version `X.Y.Z` in `VERSION`  
**When** packaging runs  
**Then** `Compass-Agent-X.Y.Z.dmg` is produced with an Applications symlink, its SHA-256 is published in the release notes, and the DMG mounts.

**Verified-By:** script:Scripts/release_check.sh

### SPEC-016-AC4 — Release credentials never live in the repository

**Given** the repository tree  
**When** secret scanning runs  
**Then** no signing certificate, notary credentials, or API keys are committed and release jobs read them only from GitHub secrets.

**Verified-By:** script:Scripts/deps-check.sh

## Out of scope

- Mac App Store distribution.
- Auto-update feed (Sparkle) — separate spec when needed.

## Notes

`Scripts/release_check.sh` is intentionally a thin wrapper over `codesign`, `xcrun notarytool`, `stapler`, and `hdiutil` so the same checks run locally and in CI.
