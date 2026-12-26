#!/usr/bin/env python3
"""SPEC-023-AC3 regression gate: compare benchmark results against the
committed BENCHMARKS.md baseline. Fails when any core metric regresses more
than 10% unless the metric is waived by a recorded ADR in BENCHMARKS.md."""
from __future__ import annotations

import argparse
import json
import math
import subprocess
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGRESSION = 0.10

ROW_RE = re.compile(r"^\|\s*(\w+)\s*\|\s*([0-9.]+)\s*\|\s*(higher|lower)\s*\|", re.MULTILINE)
WAIVER_RE = re.compile(r"^-\s*(\w+)\s*:\s*(ADR-\d+)\s*$", re.MULTILINE)


def parse_baseline(path: Path) -> tuple[dict[str, tuple[float, str]], dict[str, str]]:
    text = path.read_text()
    metrics: dict[str, tuple[float, str]] = {}
    for match in ROW_RE.finditer(text):
        metrics[match.group(1)] = (float(match.group(2)), match.group(3))
    section = text.split("## Waivers", 1)
    waivers = {m.group(1): m.group(2) for m in WAIVER_RE.finditer(section[1])} if len(section) > 1 else {}
    return metrics, waivers  # type: ignore[return-value]


def regressions(value: float, baseline: float, direction: str) -> bool:
    if direction == "higher":
        return value < baseline * (1 - REGRESSION)
    return value > baseline * (1 + REGRESSION)


def main() -> int:
    parser = argparse.ArgumentParser(description="SPEC-023 regression gate")
    parser.add_argument("--results", default=str(ROOT / ".build/benchmark-results.json"))
    parser.add_argument("--baseline", default=str(ROOT / "BENCHMARKS.md"))
    args = parser.parse_args()

    results_path, baseline_path = Path(args.results), Path(args.baseline)
    if not results_path.exists():
        print(f"benchmark-check: no results at {results_path}; run ./Scripts/benchmark.sh", file=sys.stderr)
        return 2
    if not baseline_path.exists():
        print(f"benchmark-check: no committed baseline at {baseline_path}", file=sys.stderr)
        return 2

    try:
        metrics, waivers = parse_baseline(baseline_path)
        report = json.loads(results_path.read_text())
        head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        if report["revision"] != head or report["configuration"] != "Release":
            raise ValueError("expected Release results for current HEAD")
        results = report["metrics"]
        initial = report["initialLoadSeconds"]
        if type(initial) not in (int, float) or not math.isfinite(initial) or initial <= 0:
            raise ValueError("invalid initial load")
        required = {"toolTTFTSeconds", "loadSeconds", "ttftSeconds", "peakRSSMB", "decodeTokPerSecond"}
        if not required.issubset(metrics):
            raise ValueError("incomplete benchmark baseline")
        for key in required:
            value = results[key]
            if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
                raise ValueError(f"invalid {key}")
    except (ValueError, KeyError, TypeError) as error:
        print(f"benchmark-check: cannot parse inputs: {error}", file=sys.stderr)
        return 2

    failed = []
    for name, (baseline_value, direction) in metrics.items():
        if name not in results:
            failed.append(f"{name}: missing from results")
            continue
        value = float(results[name])
        if regressions(value, baseline_value, direction):
            if name in waivers:
                print(f"benchmark-check: {name} {value} regressed vs {baseline_value} (waived {waivers[name]})")
            else:
                failed.append(f"{name}: {value} regressed vs baseline {baseline_value} (>{REGRESSION:.0%})")

    if failed:
        for line in failed:
            print(f"benchmark-check: REGRESSION {line}", file=sys.stderr)
        return 1
    print("benchmark-check: no regressions beyond budget vs committed baseline")
    return 0


if __name__ == "__main__":
    sys.exit(main())
