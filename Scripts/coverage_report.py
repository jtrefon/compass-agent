#!/usr/bin/env python3
"""Coverage extraction and ratchet enforcement. Mirrors SPEC-000-AC6.

Reads the `.xcresult` coverage export produced by Scripts/coverage.sh and enforces
docs/COVERAGE_POLICY.md:
  - global floor (phase floor + ratchet against committed baseline)
  - no file may drop below its baseline ratio
  - no file may gain uncovered executable lines
  - new files must meet their class floor (pure logic 95%, others 60%)
  - cov:ignore count may not increase
"""
from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPORT_DIR = ROOT / ".build" / "coverage-export"
BASELINE_PATH = ROOT / "coverage-baseline.json"
SOURCES_DIR = ROOT / "Sources"

PHASE_FLOOR = 0.55
CLASS_FLOORS = {"pure": 0.95, "inference": 0.60, "ui": 0.60, "app": 0.60}
PURE_DIRS = {"Domain", "Engine", "Tools", "Support"}
RATIO_TOLERANCE = 0.001


def find_report() -> Path:
    reports = sorted(EXPORT_DIR.glob("*_CoverageReport")) or sorted(EXPORT_DIR.glob("*/*_CoverageReport"))
    if not reports:
        raise SystemExit(f"coverage: no *_CoverageReport found under {EXPORT_DIR}")
    return reports[0]


def resolve(value, objects):
    if isinstance(value, plistlib.UID):
        return resolve(objects[value.data], objects)
    if isinstance(value, dict):
        if "NS.objects" in value:
            return [resolve(v, objects) for v in value["NS.objects"]]
        if "NS.data" in value:
            return value["NS.data"]
        return {k: resolve(v, objects) for k, v in value.items() if k not in ("$class", "$classname", "$classes")}
    if isinstance(value, list):
        return [resolve(v, objects) for v in value]
    return value


def collect() -> dict[str, dict[str, int]]:
    with find_report().open("rb") as fh:
        archive = plistlib.load(fh)
    root = resolve(archive["$top"]["root"], archive["$objects"])
    result: dict[str, dict[str, int]] = {}
    for target in root["buildableCoverageObjects"]:
        product = str(target.get("productPath", ""))
        if not product.endswith("/Compass Agent.app/Contents/MacOS/Compass Agent"):
            continue
        for source in target.get("sourceFiles", []):
            location = source.get("documentLocation", "")
            if not isinstance(location, str):
                continue
            marker = "/compass-agent/Sources/"
            idx = location.find(marker)
            if idx == -1:
                continue
            rel = "Sources/" + location[idx + len(marker):]
            result[rel] = {
                "covered": int(source.get("coveredLines", 0)),
                "executable": int(source.get("executableLines", 0)),
            }
    return result


def classify(rel: str) -> str:
    parts = rel.split("/")
    area = parts[1] if len(parts) > 2 else ""
    if area in PURE_DIRS:
        return "pure"
    if area == "Inference":
        return "inference"
    if area == "UI":
        return "ui"
    return "app"


def ratio(entry: dict[str, int]) -> float:
    return entry["covered"] / entry["executable"] if entry["executable"] else 1.0


def cov_ignore_count() -> int:
    count = 0
    for path in SOURCES_DIR.rglob("*.swift"):
        for line in path.read_text().splitlines():
            if "// cov:ignore:" in line:
                count += 1
    return count


def summarize(files: dict[str, dict[str, int]]) -> dict:
    covered = sum(v["covered"] for v in files.values())
    executable = sum(v["executable"] for v in files.values())
    return {"covered": covered, "executable": executable, "ratio": round(covered / executable, 4) if executable else 1.0}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update-baseline", action="store_true")
    args = parser.parse_args()

    files = collect()
    if not files:
        print("coverage: no app source files found in coverage report")
        return 1
    overall = summarize(files)
    ignores = cov_ignore_count()

    if args.update_baseline:
        baseline = {
            "schema": 1,
            "phaseFloor": PHASE_FLOOR,
            "covIgnoreCount": ignores,
            "overall": overall,
            "files": {k: {**v, "ratio": round(ratio(v), 4)} for k, v in sorted(files.items())},
        }
        BASELINE_PATH.write_text(json.dumps(baseline, indent=2) + "\n")
        print(f"coverage: baseline written ({len(files)} files, overall {overall['ratio'] * 100:.1f}%)")
        return 0

    if not BASELINE_PATH.exists():
        print("coverage: missing coverage-baseline.json; run ./Scripts/coverage.sh --update-baseline")
        return 1

    baseline = json.loads(BASELINE_PATH.read_text())
    errors: list[str] = []
    base_overall = baseline["overall"]["ratio"]
    floor = max(PHASE_FLOOR, base_overall - RATIO_TOLERANCE)
    if overall["ratio"] + RATIO_TOLERANCE < floor:
        errors.append(
            f"overall coverage {overall['ratio'] * 100:.1f}% is below required {floor * 100:.1f}% "
            f"(phase floor {PHASE_FLOOR * 100:.0f}%, baseline {base_overall * 100:.1f}%)"
        )
    if ignores > baseline.get("covIgnoreCount", 0):
        errors.append(f"cov:ignore count increased from {baseline.get('covIgnoreCount', 0)} to {ignores}")

    base_files = baseline["files"]
    for rel, entry in sorted(files.items()):
        current_ratio = ratio(entry)
        uncovered = entry["executable"] - entry["covered"]
        if rel in base_files:
            old = base_files[rel]
            old_ratio = old["ratio"]
            old_uncovered = old["executable"] - old["covered"]
            if current_ratio + RATIO_TOLERANCE < old_ratio:
                errors.append(
                    f"{rel}: coverage dropped {old_ratio * 100:.1f}% -> {current_ratio * 100:.1f}%"
                )
            if uncovered > old_uncovered:
                errors.append(f"{rel}: uncovered lines increased {old_uncovered} -> {uncovered}")
        else:
            cls = classify(rel)
            if current_ratio + RATIO_TOLERANCE < CLASS_FLOORS[cls]:
                errors.append(
                    f"{rel}: new file coverage {current_ratio * 100:.1f}% below {cls} floor "
                    f"{CLASS_FLOORS[cls] * 100:.0f}%"
                )

    # Report
    print(f"coverage: overall {overall['covered']}/{overall['executable']} lines = {overall['ratio'] * 100:.1f}%")
    weakest = sorted(files.items(), key=lambda kv: ratio(kv[1]))[:5]
    for rel, entry in weakest:
        print(f"  weak: {rel} {entry['covered']}/{entry['executable']} ({ratio(entry) * 100:.1f}%)")
    summary_path = ROOT / ".build" / "coverage-summary.md"
    summary_lines = [
        "## Coverage",
        "",
        f"- Overall: **{overall['ratio'] * 100:.1f}%** ({overall['covered']}/{overall['executable']} lines)",
        f"- `cov:ignore` annotations: {ignores} (baseline {baseline.get('covIgnoreCount', 0)})",
    ]
    summary_path.write_text("\n".join(summary_lines) + "\n")
    gh_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if gh_summary:
        with open(gh_summary, "a") as fh:
            fh.write("\n".join(summary_lines) + "\n")

    if errors:
        print("coverage: FAILED")
        for e in errors:
            print("  - " + e)
        return 1
    print("coverage: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
