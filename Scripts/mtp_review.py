"""Offline qualification for the separate Qwen MTP head. No app model is replaced."""
import hashlib
import json
import math
import mmap
import os
from pathlib import Path
import shutil
import sys

REVISION = "90267a28dc61b831b41e0d668179ef9717466b18"
HEAD = "b79a191268f85b5c052e289f310d08a0a21cede48b0ee977606f239b5d57fc1d"
CONFIG = "ccf295bd0d5b8ee753ea0320cecd557658d77e68eaeea71075fa6b2765d44d29"
VOCAB = "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"
SETTINGS = "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182"


def verify(path, expected):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        size = os.fstat(stream.fileno()).st_size
        window = 8 * 1024 * 1024
        for offset in range(0, size, window):
            with mmap.mmap(stream.fileno(), min(window, size - offset),
                           access=mmap.ACCESS_READ, offset=offset) as block:
                digest.update(block)
        if os.fstat(stream.fileno()).st_size != size or digest.hexdigest() != expected:
            raise ValueError(f"Digest mismatch for {path.name}")


def stage_head(source, destination):
    # All seven norms in this exact head are original Qwen BF16 offsets.
    # MLX uses scales by default for format=mlx. Keep every tensor byte intact.
    with source.open("rb") as stream:
        size = int.from_bytes(stream.read(8), "little")
        if not 0 < size < 1_000_000:
            raise ValueError("Invalid head metadata")
        header = json.loads(stream.read(size))
        header["__metadata__"]["mlx_swift_lm.qwen_mtp.norm_convention"] = "offset"
        encoded = json.dumps(header, separators=(",", ":")).encode()
        encoded += b" " * (-len(encoded) % 8)
        with destination.open("xb") as out:
            out.write(len(encoded).to_bytes(8, "little"))
            out.write(encoded)
            shutil.copyfileobj(stream, out)


def prepare(source, destination):
    target = Path.home() / "Library/Application Support/Compass Agent/models/mlx-community_Qwen3.5-4B-MLX-4bit"
    verify(target / "model.safetensors", "5fb9acd0246866381cf8c5c354c6db1019f6498eec4ccb4f5edcc71ffeacb2db")
    verify(target / "config.json", "f3efc81b2ea8d96a45301037d3ccccbcccdef44a961845c87f286aaddbc6eaaa")
    for folder in (target, source):
        verify(folder / "tokenizer.json", VOCAB)
        verify(folder / "tokenizer_config.json", SETTINGS)
    verify(source / "config.json", CONFIG)
    config = json.loads((source / "config.json").read_bytes())
    if config["text_config"] != json.loads((target / "config.json").read_bytes())["text_config"]:
        raise ValueError("Text configuration mismatch")
    # Load only the embedded mtp.* component, never the separate 8-bit target.
    quant = config["mtplx_mtp_quantization"]
    metadata = {k: config[k] for k in ("model_type", "text_config", "tie_word_embeddings")}
    metadata["quantization"] = {key: quant[key] for key in ("bits", "group_size", "mode")}
    destination.mkdir()
    verify(source / "mtp.safetensors", HEAD)
    stage_head(source / "mtp.safetensors", destination / "model.safetensors")
    (destination / "config.json").write_text(json.dumps(metadata))
    print("Verified MTP head", REVISION)


def qualifies_pair(control, draft):
    if control["mode"] != "control" or draft["mode"] != "mtp" or control["workload"] != draft["workload"]:
        return False
    for row in (control, draft):
        if row["accepted"] is not True or not all(type(row[k]) in (float, int) and math.isfinite(row[k]) and row[k] > 0
                                                for k in ("decode", "tokens", "peakMB", "first")):
            return False
    return (draft["fallback"] is False and 0 < draft["verified"] <= draft["proposed"]
            and draft["tokens"] / draft["decode"] >= max(40, control["tokens"] / control["decode"] * 1.25)
            and draft["peakMB"] <= min(3002.34, control["peakMB"] + 500)
            and draft["first"] <= control["first"] * 1.1)


def qualify(samples):
    workloads = ["short", "recall", "dependent"] * 3
    return (len(samples) == 18 and [r["workload"] for r in samples[::2]] == workloads
            and any(row["verified"] < row["proposed"] for row in samples[1::2])
            and all(qualifies_pair(c, d) for c, d in zip(samples[::2], samples[1::2])))


if __name__ == "__main__":
    if len(sys.argv) == 3:
        prepare(Path(sys.argv[1]), Path(sys.argv[2]))
    else:
        samples = json.loads(Path(sys.argv[1]).read_bytes())["samples"]
        for row in samples:
            print(row["workload"], row["mode"], round(row["tokens"] / row["decode"], 2) if row["decode"] else "n/a",
                  "tok/s", row["verified"], "/", row["proposed"], "fallback", row["fallback"])
        if not qualify(samples):
            sys.exit("MTP rejected. Keep standard decoding.")
