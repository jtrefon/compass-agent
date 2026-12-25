#!/usr/bin/env python3
"""Spec format validation and AC <-> test traceability. Mirrors SPEC-000-AC1/AC2."""
from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPECS_DIR = ROOT / "specs"
TESTS_DIR = ROOT / "Tests"
TRACEABILITY = ROOT / "docs" / "TRACEABILITY.md"

SPEC_ID_RE = re.compile(r"SPEC-\d{3}")
AC_HEADING_RE = re.compile(r"^###\s+(SPEC-\d{3}-AC\d+)\b.*$", re.MULTILINE)
FRONT_FIELD_RE = re.compile(r"^([A-Za-z-]+):\s*(.+)$", re.MULTILINE)
VERIFIED_BY_RE = re.compile(r"^\*\*Verified-By:\*\*\s*(test|script:(\S+))\s*$", re.MULTILINE)
TEST_ANNOTATION_RE = re.compile(r"//\s*spec:\s*(SPEC-\d{3}-AC\d+)\s*$")
TEST_FUNC_RE = re.compile(r"func\s+(?:`([^`]+)`|([A-Za-z_][A-Za-z0-9_]*))\s*\(")
TEST_TITLE_RE = re.compile(r'@Test\(\s*"([^"]+)"')


@dataclass
class AcceptanceCriterion:
    ac_id: str
    title: str
    verified_by: str = ""
    script: str = ""
    tests: list[str] = field(default_factory=list)


@dataclass
class Spec:
    spec_id: str
    path: Path
    status: str = ""
    owner: str = ""
    created: str = ""
    verified: str = ""
    target_version: str = ""
    priority: str = ""
    adrs: str = ""
    criteria: list[AcceptanceCriterion] = field(default_factory=list)


def parse_specs() -> tuple[list[Spec], list[str]]:
    errors: list[str] = []
    specs: list[Spec] = []
    for path in sorted(SPECS_DIR.glob("SPEC-*.md")):
        text = path.read_text()
        m = re.match(r"^---\n(.*?)\n---\n", text, re.DOTALL)
        if not m:
            errors.append(f"{path.name}: missing YAML-style front matter block")
            continue
        fields = dict(FRONT_FIELD_RE.findall(m.group(1)))
        spec_id = fields.get("ID", "")
        if not SPEC_ID_RE.fullmatch(spec_id):
            errors.append(f"{path.name}: missing/invalid ID")
        if not path.name.startswith(spec_id):
            errors.append(f"{path.name}: filename does not start with {spec_id}")
        status = fields.get("Status", "")
        if status not in {"draft", "red", "green", "deprecated"}:
            errors.append(f"{path.name}: invalid Status '{status}'")
        for required in ("Owner", "Created", "Verified", "ADRs", "Target-Version", "Priority"):
            if required not in fields:
                errors.append(f"{path.name}: missing front-matter field {required}")
        target_version = fields.get("Target-Version", "").strip()
        priority = fields.get("Priority", "").strip()
        if not re.fullmatch(r"\d+\.\d+\.\d+", target_version):
            errors.append(f"{path.name}: invalid Target-Version '{target_version}' (expected X.Y.Z)")
        if priority not in {"P0", "P1", "P2", "P3"}:
            errors.append(f"{path.name}: invalid Priority '{priority}' (expected P0..P3)")
        spec = Spec(
            spec_id=spec_id,
            path=path,
            status=status,
            owner=fields.get("Owner", "").strip('"'),
            created=fields.get("Created", ""),
            verified=fields.get("Verified", ""),
            target_version=target_version,
            priority=priority,
            adrs=fields.get("ADRs", ""),
        )
        headings = list(AC_HEADING_RE.finditer(text))
        if not headings:
            errors.append(f"{path.name}: no acceptance criteria (### SPEC-NNN-ACk) found")
        for i, heading in enumerate(headings):
            body_start = heading.end()
            body_end = headings[i + 1].start() if i + 1 < len(headings) else len(text)
            body = text[body_start:body_end]
            ac = AcceptanceCriterion(ac_id=heading.group(1), title=heading.group(0).removeprefix("### ").strip())
            vb = VERIFIED_BY_RE.search(body)
            if not vb:
                errors.append(f"{path.name}: {ac.ac_id} missing **Verified-By:** test|script:<path>")
            else:
                if vb.group(1) == "test":
                    ac.verified_by = "test"
                else:
                    ac.verified_by = "script"
                    ac.script = vb.group(2)
                    if not (ROOT / ac.script).exists():
                        errors.append(f"{path.name}: {ac.ac_id} verifier script missing: {ac.script}")
            if "**Given**" not in body or "**When**" not in body or "**Then**" not in body:
                errors.append(f"{path.name}: {ac.ac_id} must contain Given/When/Then sentences")
            spec.criteria.append(ac)
        specs.append(spec)
    return specs, errors


def parse_tests() -> tuple[dict[str, list[str]], list[tuple[str, str]]]:
    """Return AC -> [TestFile::func], plus list of (annotation, location) for every annotation."""
    mapping: dict[str, list[str]] = {}
    annotations: list[tuple[str, str]] = []
    for path in sorted(TESTS_DIR.rglob("*.swift")):
        rel = path.relative_to(ROOT)
        lines = path.read_text().splitlines()
        for idx, line in enumerate(lines):
            m = TEST_ANNOTATION_RE.search(line)
            if not m:
                continue
            ac_id = m.group(1)
            annotations.append((ac_id, f"{rel}:{idx + 1}"))
            func_name = None
            title = ""
            for look in range(idx + 1, min(idx + 8, len(lines))):
                tm = TEST_FUNC_RE.search(lines[look])
                tt = TEST_TITLE_RE.search(lines[look])
                if tt:
                    title = tt.group(1)
                if tm:
                    if tm.group(1):
                        func_name = tm.group(1)
                        title = tm.group(1)
                    else:
                        func_name = tm.group(2)
                    if not title:
                        for back in range(look - 1, idx, -1):
                            tt2 = TEST_TITLE_RE.search(lines[back])
                            if tt2:
                                title = tt2.group(1)
                                break
                    break
            if title == func_name:
                title = ""
            label = f"`{rel}::{func_name or '?'}`" + (f" — {title}" if title else "")
            mapping.setdefault(ac_id, []).append(label)
    return mapping, annotations


def build_report(specs: list[Spec], mapping: dict[str, list[str]]) -> str:
    lines = [
        "# Traceability Matrix",
        "",
        "> Generated by `Scripts/spec-check.sh --write`. Do not edit by hand; CI runs `--check`.",
        "",
        "| Spec | Target | AC | Spec status | Verifier |",
        "|---|---|---|---|---|",
    ]
    for spec in specs:
        for ac in spec.criteria:
            if ac.verified_by == "script":
                verifier = f"script `{ac.script}`"
            else:
                tests = mapping.get(ac.ac_id, [])
                verifier = "<br>".join(tests) if tests else "**MISSING**"
            title = ac.title.split("— ", 1)[-1]
            lines.append(
                f"| {spec.spec_id} | v{spec.target_version} · {spec.priority} | {ac.ac_id} — {title} | {spec.status} | {verifier} |"
            )
    lines += [
        "",
        f"Specs: {len(specs)} · Acceptance criteria: {sum(len(s.criteria) for s in specs)} · "
        f"Tagged tests: {sum(len(v) for v in mapping.values())}",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true", help="Regenerate docs/TRACEABILITY.md")
    parser.add_argument("--check", action="store_true", help="Fail if docs/TRACEABILITY.md is stale (default)")
    args = parser.parse_args()

    specs, errors = parse_specs()
    mapping, annotations = parse_tests()
    known_acs = {ac.ac_id for spec in specs for ac in spec.criteria}

    for ac_id, location in annotations:
        if ac_id not in known_acs:
            errors.append(f"{location}: annotation references unknown criterion {ac_id}")

    for spec in specs:
        if spec.status == "deprecated":
            continue
        for ac in spec.criteria:
            if ac.verified_by == "test":
                ac.tests = mapping.get(ac.ac_id, [])
                if not ac.tests and spec.status in {"red", "green"}:
                    errors.append(f"{spec.spec_id}: {ac.ac_id} has no `// spec:` test annotation")
        if spec.status == "green":
            for ac in spec.criteria:
                if ac.verified_by == "test" and not ac.tests:
                    errors.append(f"{spec.spec_id}: green but {ac.ac_id} has no test")

    report = build_report(specs, mapping)

    if args.write:
        TRACEABILITY.write_text(report)
        print(f"spec-check: wrote {TRACEABILITY.relative_to(ROOT)}")
    else:
        if not TRACEABILITY.exists() or TRACEABILITY.read_text() != report:
            errors.append("docs/TRACEABILITY.md is stale; run ./Scripts/spec-check.sh --write")
        elif args.check:
            print("spec-check: traceability doc up to date")

    if errors:
        print("spec-check: FAILED")
        for e in errors:
            print("  - " + e)
        return 1
    print(
        f"spec-check: OK ({len(specs)} specs, "
        f"{len(known_acs)} ACs, {len(annotations)} test annotations)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
