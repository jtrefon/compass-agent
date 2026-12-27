#!/bin/sh
# Architecture, concurrency, and anti-legacy invariants. Mirrors SPEC-000-AC3.
set -u
cd "$(dirname "$0")/.."

fail=0
violation() {
  echo "GUARDRAIL: $1"
  shift
  printf '%s\n' "$@" | head -10 | sed 's/^/  /'
  fail=1
}

scan_code() {
  grep -rnE "$1" Sources Tests --include='*.swift' 2>/dev/null \
    | grep -vE ':[0-9]+:[[:space:]]*(//|/\*|\*)' \
    | grep -vE 'guardrail:allow .*ADR-[0-9]+' || true
}

check_code() {
  label="$1"
  pattern="$2"
  hits=$(scan_code "$pattern")
  [ -n "$hits" ] && violation "$label" "$hits"
}

# --- Forbidden constructs ---------------------------------------------------
check_code "singletons are banned; inject via AppContainer" \
  'static[[:space:]]+(private[[:space:]]+|fileprivate[[:space:]]+)?(let|var)[[:space:]]+[^=]*\bshared\b'
check_code "global EventBus is banned" '\bEventBus\b'
check_code "legacy Compass engine symbols are banned" \
  '\b(OrchestrationGraph|ToolLoopHandler|ToolAliasRegistry|RequestClassifier|MissionControl|ToolMarkupStripper|ToolCallParser|ToolMarkupParser|parseToolCalls|FAISS|VectorStore)\b'
check_code "state must never be written into .ide" '"\.ide"|/\.ide/|'"'"'\.ide'"'"''
check_code "@unchecked Sendable is banned" '@unchecked Sendable'
check_code "nonisolated(unsafe) is banned" 'nonisolated\(unsafe\)'
check_code "unsafe casts/pointers are banned" '\b(unsafeBitCast|unsafeDowncast|unsafeMutablePointer|unsafeRawPointer)\b'
check_code "Task.detached is banned; use structured concurrency" '\bTask\.detached\b'

# Process spawning is confined to the sandboxed shell tool.
proc_hits=$(grep -rnE '\bProcess\(' Sources --include='*.swift' 2>/dev/null \
  | grep -vE 'Sources/Tools/(RunCommandTool|SearchFilesTool)\.swift' \
  | grep -vE ':[0-9]+:[[:space:]]*(//|/\*)' || true)
[ -n "$proc_hits" ] && violation "Process() is only allowed in Sources/Tools/RunCommandTool.swift and Sources/Tools/SearchFilesTool.swift" "$proc_hits"

# --- Layering ---------------------------------------------------------------
layer_imports() {
  dir="$1"
  forbidden="$2"
  hits=$(grep -rnE "^import (${forbidden})" "$dir" --include='*.swift' 2>/dev/null || true)
  [ -n "$hits" ] && violation "layer violation in $dir: forbidden imports ($forbidden)" "$hits"
}
layer_imports "Sources/Domain" "SwiftUI|AppKit|MLX[A-Za-z]*|OSLog"
layer_imports "Sources/Engine" "SwiftUI|AppKit|MLX[A-Za-z]*"
layer_imports "Sources/Tools" "SwiftUI|AppKit|MLX[A-Za-z]*"
layer_imports "Sources/Support" "SwiftUI|AppKit|MLX[A-Za-z]*"
layer_imports "Sources/UI" "MLX[A-Za-z]*"
layer_imports "Sources/Inference" "SwiftUI|AppKit"

# --- Hygiene ----------------------------------------------------------------
todo_hits=$(grep -rnE '\b(TODO|FIXME|HACK|XXX)\b' Sources --include='*.swift' 2>/dev/null || true)
[ -n "$todo_hits" ] && violation "TODO/FIXME/HACK markers are not allowed; open a spec instead" "$todo_hits"

cov_hits=$(grep -rn 'cov:ignore' Sources --include='*.swift' 2>/dev/null \
  | grep -vE 'cov:ignore:[[:space:]]+[A-Za-z].*(SPEC-[0-9]{3}|ADR-[0-9]{3})' || true)
[ -n "$cov_hits" ] && violation "cov:ignore requires a reason and SPEC/ADR reference (// cov:ignore: reason SPEC-001)" "$cov_hits"

ignore_hits=$(grep -rn 'outskirts:ignore' Sources Tests --include='*.swift' 2>/dev/null \
  | grep -vE 'outskirts:ignore[^ ]*.*(SPEC-[0-9]{3}|ADR-[0-9]{3})' || true)
[ -n "$ignore_hits" ] && violation "outskirts:ignore requires a SPEC/ADR reference on the same line" "$ignore_hits"

long_files=$(find Sources -name '*.swift' -exec wc -l {} + | awk '$2 != "total" && $1 > 400 {print $1, $2}' || true)
[ -n "$long_files" ] && violation "source files over 400 lines must be split (SPEC-000 threshold)" "$long_files"

# --- No stubs (shrink-only allowlist) ---------------------------------------
stub_allow="Scripts/stub-allowlist.txt"
while IFS= read -r rel; do
  [ -z "$rel" ] && continue
  case "$rel" in \#*) continue ;; esac
  if [ ! -f "$rel" ] || ! grep -qiE 'not[ _-]?implemented' "$rel"; then
    violation "stale stub-allowlist entry (prune it): $rel"
  fi
done < "$stub_allow"

stub_hits=$(grep -rliE 'not[ _-]?implemented' Sources --include='*.swift' 2>/dev/null || true)
for rel in $stub_hits; do
  if ! grep -qxF "$rel" "$stub_allow"; then
    violation "stub placeholder is not allowed outside the shrinking allowlist: $rel"
  fi
done

# --- Prompts are referenced -------------------------------------------------
for p in Prompts/*.md; do
  [ -f "$p" ] || continue
  base=$(basename "$p" .md)
  if ! grep -rq "$base" Sources --include='*.swift'; then
    violation "prompt $p is not referenced from Sources/"
  fi
done

# --- Platform ---------------------------------------------------------------
if ! grep -q 'MACOSX_DEPLOYMENT_TARGET = 27.0;' compass-agent.xcodeproj/project.pbxproj; then
  violation "deployment target must be macOS 27.0"
fi
if grep -E 'MACOSX_DEPLOYMENT_TARGET = (1[0-9]|2[0-6])\.' compass-agent.xcodeproj/project.pbxproj >/dev/null; then
  violation "deployment target below 27.0 is forbidden"
fi

if [ "$fail" -ne 0 ]; then
  echo "guardrails: FAILED"
  exit 1
fi
echo "guardrails: OK"
