#!/bin/sh
# Dependency pin and secret hygiene. Mirrors SPEC-000-AC8.
set -eu
cd "$(dirname "$0")/.."

fail=0

python3 - <<'PY' || fail=1
import json, sys
from pathlib import Path

resolved = Path("compass-agent.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
if not resolved.exists():
    print("deps-check: missing Package.resolved")
    sys.exit(1)

data = json.loads(resolved.read_text())
pins = data.get("pins", [])
# Allowed dependency roots. swift-transformers + its transitive stack implement the
# app-supplied TokenizerLoader required by upstream mlx-swift-lm 3.33 (ADR-003).
allowed = {
    "mlx-swift", "mlx-swift-lm", "swift-numerics", "swift-syntax",
    "swift-transformers", "swift-huggingface", "swift-jinja", "swift-collections",
    "swift-crypto", "swift-asn1", "yyjson", "eventsource",
    # Textual renders assistant markdown (SPEC-033, ADR-019); its transitive
    # runtime deps are ConcurrencyExtras (pointfree) and SwiftUIMath.
    "textual", "swift-concurrency-extras", "swiftui-math",
}
required = {"mlx-swift": "0.33.1", "mlx-swift-lm": "3.33.0", "swift-transformers": "1.4.0"}
found = {}
errors = []
for pin in pins:
    identity = pin.get("identity", "")
    location = pin.get("location", "")
    version = pin.get("state", {}).get("version", "")
    if identity not in allowed:
        errors.append(f"unexpected dependency root: {identity} ({location})")
    found[identity] = version
for name, version in required.items():
    if found.get(name) != version:
        errors.append(f"{name} must be pinned to {version} (found {found.get(name, 'missing')}); update ADR-003 before bumping")
if errors:
    print("deps-check: FAILED")
    for e in errors:
        print("  " + e)
    sys.exit(1)
print("deps-check: SPM pins OK -> " + ", ".join(f"{k}@{v}" for k, v in sorted(found.items())))
PY

# Vendor must not contain source or binary code (see Vendor/README.md).
vendor_bad=$(find Vendor -type f ! -name 'README.md' 2>/dev/null || true)
if [ -n "$vendor_bad" ]; then
  echo "deps-check: Vendor/ must stay empty (record an ADR before vendoring):"
  echo "$vendor_bad" | sed 's/^/  /'
  fail=1
fi

if command -v gitleaks >/dev/null 2>&1; then
  if ! gitleaks dir . --config .gitleaks.toml --redact --no-banner --exit-code 1; then
    echo "deps-check: secrets detected"
    fail=1
  else
    echo "deps-check: gitleaks OK"
  fi
else
  echo "deps-check: gitleaks missing (brew install gitleaks)"
  exit 2
fi

if [ "$fail" -ne 0 ]; then
  echo "deps-check: FAILED"
  exit 1
fi
echo "deps-check: OK"
