#!/usr/bin/env python3
"""Print the CHANGELOG.md section for a version tag (vX.Y.Z or X.Y.Z)."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: changelog_section.py <version>")
    version = sys.argv[1].lstrip("v")
    text = (ROOT / "CHANGELOG.md").read_text()
    lines = text.splitlines()
    start = None
    for i, line in enumerate(lines):
        if line.startswith(f"## [{version}]"):
            start = i
            break
    if start is None:
        raise SystemExit(f"changelog_section: no section for [{version}]")
    end = len(lines)
    for i in range(start + 1, len(lines)):
        if lines[i].startswith("## ["):
            end = i
            break
    body = "\n".join(lines[start + 1 : end]).strip()
    if not body:
        raise SystemExit(f"changelog_section: section [{version}] is empty; write release notes first")
    print(body)
    return 0


if __name__ == "__main__":
    sys.exit(main())
