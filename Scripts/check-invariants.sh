#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

fail=0

check_absent() {
  label="$1"
  pattern="$2"
  hits=$(grep -rnE "$pattern" Sources Tests --include='*.swift' | grep -vE ':[0-9]+:[[:space:]]*(//|\*)' || true)
  if [ -n "$hits" ]; then
    echo "INVARIANT VIOLATION: $label"
    echo "$hits" | head -10
    fail=1
  fi
}

check_absent "singletons" 'static (let|var|private let|private var) .*shared\b'
check_absent "global EventBus" '\bEventBus\b'
check_absent "legacy engine" '\b(OrchestrationGraph|ToolLoopHandler|ToolAliasRegistry|RequestClassifier|MissionControl|ToolMarkupStripper|FAISS|VectorStore)\b'
check_absent "project-dir state" '"\.ide"|/\.ide/'
check_absent "unchecked Sendable" '@unchecked Sendable'

if grep -q 'MACOSX_DEPLOYMENT_TARGET = 2[0-6]\.' compass-agent.xcodeproj/project.pbxproj; then
  echo "INVARIANT VIOLATION: deployment target below 27.0"
  fail=1
fi

for p in Prompts/*.md; do
  [ -f "$p" ] || continue
  base=$(basename "$p" .md)
  if ! grep -rq "$base" Sources; then
    echo "INVARIANT VIOLATION: unreferenced prompt $p"
    fail=1
  fi
done

if [ "$fail" -ne 0 ]; then
  echo "check-invariants: FAILED"
  exit 1
fi
echo "check-invariants: OK"
