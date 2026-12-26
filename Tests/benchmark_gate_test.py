"""Weight-free regression fixtures for SPEC-034-AC5."""
import json
import subprocess
import tempfile
from pathlib import Path


def check():
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    metrics = dict(loadSeconds=0.1, ttftSeconds=0.1, peakRSSMB=100, decodeTokPerSecond=100)
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "results.json"
        for commit, config, speed, accepted in [
            (revision, "Release", 100, True),
            ("old", "Release", 100, False),
            (revision, "Debug", 100, False),
            (revision, "Release", float("nan"), False),
        ]:
            metrics["decodeTokPerSecond"] = speed
            path.write_text(json.dumps(dict(revision=commit, configuration=config, metrics=metrics)))
            result = subprocess.run(["python3", "Scripts/benchmark_check.py", "--results", str(path)])
            assert (result.returncode == 0) == accepted, (commit, config, speed)


if __name__ == "__main__":
    check()
