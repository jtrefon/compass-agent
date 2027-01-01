#!/usr/bin/env python3
"""Create/refresh GitHub labels, milestones, epic issues and spec issues from specs/.

Idempotent: matches issues by title, milestones by title, labels by name. Requires `gh auth`.
Usage: ./Scripts/sync-issues.sh [--dry-run]
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPECS_DIR = ROOT / "specs"

THEMES = {
    "0.1.0": "Bootstrap — contracts, specs, CI gates",
    "0.2.0": "Local inference you can trust",
    "0.2.1": "Runtime reliability",
    "0.3.0": "Read-only investigation",
    "0.4.0": "Reliable multi-turn work",
    "0.5.0": "Native speech and embedded inference",
    "0.5.1": "Live conversation",
    "0.6.0": "Reviewed edits",
    "0.7.0": "Approved execution",
    "0.8.0": "Native experience",
    "0.9.0": "Release candidate",
    "1.0.0": "Dependable local agent",
    "1.1.0": "Optional extensions",
}

LABELS = [
    ("spec", "1D76DB", "Spec-driven issue generated from specs/"),
    ("epic", "5319E7", "Per-version tracking issue"),
    ("priority:P0", "B60205", "Blocks the milestone"),
    ("priority:P1", "D93F0B", "Expected by 1.0"),
    ("priority:P2", "FBCA04", "Advanced / later refinement"),
    ("priority:P3", "C2E0C6", "Opportunistic"),
    ("status:planned", "FEF2C0", "Spec is draft, not yet started"),
    ("status:red", "E11D21", "Tests written, implementation in progress"),
    ("status:green", "0E8A16", "Shipped and verified"),
]

DRY_RUN = "--dry-run" in sys.argv


def gh(*args: str, check: bool = True) -> str:
    if DRY_RUN:
        print("DRY: gh", " ".join(args))
        return ""
    result = subprocess.run(["gh", *args], text=True, capture_output=True)
    if check and result.returncode != 0:
        raise RuntimeError(f"gh {' '.join(args[:3])} failed: {result.stderr.strip()}")
    return result.stdout.strip()


def semver_key(version: str) -> tuple[int, int, int]:
    return tuple(int(p) for p in version.split("."))  # type: ignore[return-value]


def parse_specs() -> list[dict]:
    specs = []
    for path in sorted(SPECS_DIR.glob("SPEC-*.md")):
        text = path.read_text()
        fm = re.match(r"^---\n(.*?)\n---\n", text, re.DOTALL)
        fields = dict(re.findall(r"^([A-Za-z-]+):\s*(.+)$", fm.group(1) if fm else "", re.MULTILINE))
        acs = []
        for m in re.finditer(r"^###\s+(SPEC-\d{3}-AC\d+)\s+—\s+(.+)$", text, re.MULTILINE):
            ac_id, title = m.group(1), m.group(2).strip()
            start = m.end()
            nxt = text.find("\n### ", start)
            body = text[start : nxt if nxt != -1 else len(text)]
            sentence = " ".join(
                line.replace("**", "").strip()
                for line in body.splitlines()
                if line.strip() and not line.startswith("**Verified-By:**")
            )
            sentence = re.sub(r"\s+", " ", sentence).strip()
            acs.append({"id": ac_id, "title": title, "sentence": sentence})
        scope = ""
        osm = re.search(r"## Out of scope\n(.*?)(?:\n## |\Z)", text, re.DOTALL)
        if osm:
            scope = osm.group(1).strip()
        specs.append(
            {
                "id": fields.get("ID", ""),
                "title": fields.get("Title", path.stem),
                "status": fields.get("Status", "draft"),
                "priority": fields.get("Priority", "P0"),
                "version": fields.get("Target-Version", "0.1.0"),
                "adrs": fields.get("ADRs", "none"),
                "path": f"specs/{path.name}",
                "acs": acs,
                "out_of_scope": scope,
            }
        )
    return specs


def issue_body(spec: dict, repo: str) -> str:
    status_label = {"draft": "planned", "red": "red", "green": "green"}.get(spec["status"], spec["status"])
    lines = [
        f"**Spec:** [`{spec['path']}`](https://github.com/{repo}/blob/main/{spec['path']}) · "
        f"**Status:** `{status_label}` · **Target:** `v{spec['version']}` · **Priority:** `{spec['priority']}`",
        f"**ADRs:** {spec['adrs']}",
        "",
        "## Acceptance criteria",
        "",
    ]
    for ac in spec["acs"]:
        lines.append(f"- [ ] **{ac['id']} — {ac['title']}**  ")
        if ac["sentence"]:
            lines.append(f"      {ac['sentence']}")
    if spec["out_of_scope"]:
        lines += ["", "## Out of scope", "", spec["out_of_scope"]]
    lines += [
        "",
        "---",
        f"_Generated from the spec by `Scripts/sync-issues.sh`. The PR that ships this spec carries "
        f"`Spec: {spec['id']}` and `Closes` this issue._",
    ]
    return "\n".join(lines) + "\n"


def ensure_labels() -> None:
    raw = gh("label", "list", "--limit", "200", "--json", "name")
    existing = {item["name"] for item in json.loads(raw)} if raw else set()
    for name, color, description in LABELS:
        if name in existing:
            continue
        gh("label", "create", name, "--color", color, "--description", description)
        print(f"created label {name}")


def ensure_milestones(specs: list[dict]) -> dict[str, int]:
    raw = gh("api", "repos/{owner}/{repo}/milestones?state=all&per_page=100")
    existing = {m["title"]: m for m in json.loads(raw)} if raw else {}
    for version in sorted({s["version"] for s in specs}, key=semver_key):
        title = f"v{version}"
        description = THEMES.get(version, f"Release {title}")
        if title in existing:
            milestone = existing[title]
            if milestone["state"] != "open":
                gh("api", "-X", "PATCH", f"repos/{{owner}}/{{repo}}/milestones/{milestone['number']}",
                   "-f", "state=open")
            continue
        gh("api", "repos/{owner}/{repo}/milestones", "-f", f"title={title}", "-f", f"description={description}")
        print(f"created milestone {title}")
    raw = gh("api", "repos/{owner}/{repo}/milestones?state=all&per_page=100")
    return {m["title"]: m["number"] for m in json.loads(raw)} if raw else {}


def close_completed_milestones(specs: list[dict]) -> None:
    for version in sorted({s["version"] for s in specs}, key=semver_key):
        if not all(s["status"] == "green" for s in specs if s["version"] == version):
            continue
        raw = gh("api", "repos/{owner}/{repo}/milestones?state=open&per_page=100")
        for milestone in json.loads(raw) if raw else []:
            if milestone["title"] == f"v{version}":
                gh("api", "-X", "PATCH", f"repos/{{owner}}/{{repo}}/milestones/{milestone['number']}",
                   "-f", "state=closed")
                print(f"closed milestone v{version}")


def existing_issues() -> dict[str, dict]:
    raw = gh("issue", "list", "--state", "all", "--limit", "300", "--json", "number,title,state,url")
    return {item["title"]: item for item in json.loads(raw)} if raw else {}


def upsert_issue(title: str, body: str, labels: list[str], milestone: str, issues: dict[str, dict],
                 close: bool, reopen: bool) -> tuple[int, bool]:
    if title in issues:
        number = issues[title]["number"]
        gh("issue", "edit", str(number), "--title", title, "--body", body, "--milestone", milestone)
        if labels:
            gh("issue", "edit", str(number), "--add-label", ",".join(labels))
        state = issues[title]["state"].upper()
        if close and state != "CLOSED":
            gh("issue", "close", str(number))
        elif reopen and state == "CLOSED":
            gh("issue", "reopen", str(number))
        return number, False
    args = ["issue", "create", "--title", title, "--body", body, "--milestone", milestone]
    if labels:
        args += ["--label", ",".join(labels)]
    url = gh(*args)
    number = int(url.rstrip("/").split("/")[-1])
    if close:
        gh("issue", "close", str(number))
    issues[title] = {"number": number, "state": "OPEN", "title": title, "url": url}
    return number, True


def link_sub_issue(epic_number: int, child_number: int) -> None:
    raw = gh("api", f"repos/{{owner}}/{{repo}}/issues/{child_number}")
    if not raw:
        return
    issue_id = json.loads(raw)["id"]
    result = subprocess.run(
        ["gh", "api", f"repos/{{owner}}/{{repo}}/issues/{epic_number}/sub_issues",
         "-F", f"sub_issue_id={issue_id}"],
        text=True, capture_output=True,
    )
    if result.returncode != 0 and "already" not in result.stderr.lower():
        print(f"warning: could not link #{child_number} under #{epic_number}: {result.stderr.strip()[:120]}")


def main() -> int:
    if DRY_RUN:
        for spec in parse_specs():
            print(f"DRY: {spec['id']} -> v{spec['version']} {spec['priority']} {spec['status']}")
        return 0
    repo = gh("repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner")
    if not repo:
        print("sync-issues: not in a GitHub repo or gh not authenticated")
        return 2
    specs = parse_specs()
    ensure_labels()
    ensure_milestones(specs)
    issues = existing_issues()
    versions = sorted({s["version"] for s in specs}, key=semver_key)

    # 1. Epic issues
    epic_numbers: dict[str, int] = {}
    for version in versions:
        theme = THEMES.get(version, f"Release v{version}")
        close_epic = all(s["status"] == "green" for s in specs if s["version"] == version)
        body = (f"Release tracking for **v{version} — {theme}**.\n\nA release is ready when every P0 spec is "
                "green and `./Scripts/release.sh` passes.")
        title = f"[Epic] v{version} — {theme}"
        number, _ = upsert_issue(title, body, ["epic"], f"v{version}", issues,
                                 close=close_epic, reopen=not close_epic)
        epic_numbers[version] = number
        print(f"epic v{version}: #{number}")

    # 2. Spec issues
    entries: dict[str, list[dict]] = {v: [] for v in versions}
    created = updated = 0
    for spec in specs:
        version = spec["version"]
        title = f"[{spec['id']}] {spec['title']}"
        status_label = "status:green" if spec["status"] == "green" else (
            "status:red" if spec["status"] == "red" else "status:planned")
        labels = ["spec", f"priority:{spec['priority']}", status_label]
        body = issue_body(spec, repo)
        number, was_created = upsert_issue(
            title, body, labels, f"v{version}", issues,
            close=spec["status"] == "green", reopen=spec["status"] != "green",
        )
        entries[version].append({"number": number, "spec": spec})
        created += int(was_created)
        updated += int(not was_created)
        print(f"{'created' if was_created else 'updated'} #{number} {title}")

    # 3. Epic bodies with checklists, then sub-issue links
    for version in versions:
        theme = THEMES.get(version, f"Release v{version}")
        checklist = []
        for entry in entries[version]:
            spec = entry["spec"]
            mark = "x" if spec["status"] == "green" else " "
            checklist.append(f"- [{mark}] #{entry['number']} {spec['id']} — {spec['title']} (`{spec['priority']}`)")
        body = (
            f"Release tracking for **v{version} — {theme}**.\n\n"
            f"Milestone: `v{version}`. A release is ready when every P0 spec is green and "
            "`./Scripts/release.sh` passes.\n\n## Specs\n\n" + "\n".join(checklist) + "\n"
        )
        gh("issue", "edit", str(epic_numbers[version]), "--body", body)
        for entry in entries[version]:
            link_sub_issue(epic_numbers[version], entry["number"])

    close_completed_milestones(specs)
    print(f"sync-issues: {len(specs)} specs, {len(epic_numbers)} epics, {created} created, {updated} updated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
