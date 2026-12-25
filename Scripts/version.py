#!/usr/bin/env python3
"""Semantic version management for Compass Agent. See docs/VERSIONING.md."""
from __future__ import annotations

import datetime
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_FILE = ROOT / "VERSION"
PBXPROJ = ROOT / "compass-agent.xcodeproj" / "project.pbxproj"
CHANGELOG = ROOT / "CHANGELOG.md"
SEMVER_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")


def read_version() -> tuple[int, int, int]:
    raw = VERSION_FILE.read_text().strip()
    m = SEMVER_RE.fullmatch(raw)
    if not m:
        raise SystemExit(f"version: VERSION is not SemVer: '{raw}'")
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def format_version(v: tuple[int, int, int]) -> str:
    return f"{v[0]}.{v[1]}.{v[2]}"


def check() -> int:
    current = format_version(read_version())
    errors: list[str] = []
    pbx = PBXPROJ.read_text()
    if pbx.count(f"MARKETING_VERSION = {current};") != 2:
        errors.append(f"project.pbxproj MARKETING_VERSION must be {current} in both Debug and Release target configs")
    if not CHANGELOG.exists() or f"## [{current}]" not in CHANGELOG.read_text():
        errors.append(f"CHANGELOG.md has no section for [{current}]")
    if errors:
        print("version: FAILED")
        for e in errors:
            print("  - " + e)
        return 1
    print(f"version: OK ({current})")
    return 0


def bump(part: str) -> int:
    major, minor, patch = read_version()
    if part == "major":
        major, minor, patch = major + 1, 0, 0
    elif part == "minor":
        minor, patch = minor + 1, 0
    elif part == "patch":
        patch += 1
    elif SEMVER_RE.fullmatch(part):
        major, minor, patch = map(int, part.split("."))
    else:
        raise SystemExit("usage: version.py bump <major|minor|patch|X.Y.Z>")

    current = format_version((read_version()))
    new = format_version((major, minor, patch))
    if new == current:
        raise SystemExit(f"version: {new} is already the current version")

    VERSION_FILE.write_text(new + "\n")

    pbx = PBXPROJ.read_text()
    updated = pbx.replace(f"MARKETING_VERSION = {current};", f"MARKETING_VERSION = {new};")
    PBXPROJ.write_text(updated)

    today = datetime.date.today().isoformat()
    changelog = CHANGELOG.read_text()
    if f"## [{new}]" in changelog:
        raise SystemExit(f"version: CHANGELOG.md already has a [{new}] section")
    if "## [Unreleased]" not in changelog:
        raise SystemExit("version: CHANGELOG.md missing ## [Unreleased] heading")
    changelog = changelog.replace("## [Unreleased]", f"## [Unreleased]\n\n## [{new}] - {today}", 1)
    CHANGELOG.write_text(changelog)
    print(f"version: bumped {current} -> {new}; update CHANGELOG release notes before tagging")
    return 0


def main() -> int:
    command = sys.argv[1] if len(sys.argv) > 1 else "show"
    if command == "show":
        print(format_version(read_version()))
        return 0
    if command == "check":
        return check()
    if command == "bump":
        if len(sys.argv) != 3:
            raise SystemExit("usage: version.py bump <major|minor|patch|X.Y.Z>")
        return bump(sys.argv[2])
    raise SystemExit(f"version: unknown command '{command}'")


if __name__ == "__main__":
    sys.exit(main())
