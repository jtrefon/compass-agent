#!/bin/sh
# Install git hooks (.githooks) for commit-time guardrails.
set -eu
cd "$(dirname "$0")/.."
git config core.hooksPath .githooks
chmod +x .githooks/*
echo "install-hooks: core.hooksPath=.githooks (pre-commit runs preflight --fast; commit-msg enforces format)"
