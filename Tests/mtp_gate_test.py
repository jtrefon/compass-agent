"""SPEC-040-AC1. Offline metadata checks before fetching an MTP weight file."""
import json
from pathlib import Path
import subprocess
import tempfile


def check():
    with tempfile.TemporaryDirectory() as root:
        target = Path(root) / "target"
        draft = Path(root) / "draft"
        text = dict(model_type="qwen3_5_text", hidden_size=2560, vocab_size=10, eos_token_id=3)
        token = dict(model=dict(vocab={"a": 0}, merges=[["a", "b"]]),
                     added_tokens=[dict(id=3, content="end", special=True)])
        for folder, kind in [(target, "qwen3_5"), (draft, "qwen3_5_mtp")]:
            folder.mkdir()
            (folder / "config.json").write_text(json.dumps(dict(model_type=kind, text_config=text)))
            (folder / "tokenizer.json").write_text(json.dumps(token))

        def review(expected):
            result = subprocess.run(["python3", "Scripts/mtp_check.py", target, draft], capture_output=True, text=True)
            assert result.returncode == expected, result.stderr

        token["model"]["merges"] = ["a b"]
        (draft / "tokenizer.json").write_text(json.dumps(token))
        review(0)
        token["added_tokens"] = []
        (draft / "tokenizer.json").write_text(json.dumps(token))
        review(1)
        (draft / "tokenizer.json").write_bytes((target / "tokenizer.json").read_bytes())
        text["hidden_size"] = 1024
        (draft / "config.json").write_text(json.dumps(dict(model_type="qwen3_5_mtp", text_config=text)))
        review(1)
        (draft / "config.json").unlink()
        review(1)



def rejection_checks():
    import runpy
    gate = runpy.run_path("Scripts/mtp_review.py")["qualify"]
    control = dict(mode="control", tokens=320, decode=10, first=0.2, peakMB=2400, accepted=True)
    draft = dict(control, mode="mtp", tokens=320, decode=8, proposed=200, verified=140, fallback=False)
    pairs = [dict(row, workload=work) for _ in range(3)
             for work in ("short", "recall", "dependent") for row in (control, draft)]
    assert gate(pairs)
    assert not gate(pairs[:-2])
    # A perfect guided pair is valid when the suite also exercised rejection.
    assert gate(pairs[:-1] + [dict(pairs[-1], verified=200)])
    assert not gate([dict(row, verified=200) if row["mode"] == "mtp" else row for row in pairs])
    for change in (dict(verified=201), dict(proposed=0), dict(fallback=True), dict(accepted=False),
                   dict(first=0.23), dict(peakMB=2901), dict(decode=8.1), dict(decode=float("nan"))):
        assert not gate(pairs[:-1] + [dict(pairs[-1], **change)]), change



def norm_convention():
    import runpy
    write = runpy.run_path("Scripts/mtp_review.py")["stage_head"]
    with tempfile.TemporaryDirectory() as root:
        path = Path(root) / "mtp.safetensors"
        output = Path(root) / "model.safetensors"
        data = b"\x00\x00"
        header = json.dumps({"__metadata__": {"format": "mlx"}, "mtp.norm.weight": {
            "dtype": "BF16", "shape": [1], "data_offsets": [0, 2]}}).encode()
        path.write_bytes(len(header).to_bytes(8, "little") + header + data)
        write(path, output)
        staged = output.read_bytes()
        length = int.from_bytes(staged[:8], "little")
        assert length % 8 == 0
        assert staged[8 + length:] == data
        assert json.loads(staged[8:8 + length])["__metadata__"]["mlx_swift_lm.qwen_mtp.norm_convention"] == "offset"



if __name__ == "__main__":
    check()
    import hashlib
    import runpy
    verify = runpy.run_path("Scripts/mtp_review.py")["verify"]
    with tempfile.TemporaryDirectory() as root:
        path = Path(root) / "weights.safetensors"
        payload = bytes(8 * 1024 * 1024) + b"x"
        path.write_bytes(payload)
        digest = hashlib.sha256(payload).hexdigest()
        verify(path, digest)
        with path.open("r+b") as stream:
            stream.seek(-1, 2)
            stream.write(b"y")
        try:
            verify(path, digest)
        except ValueError:
            pass
        else:
            raise AssertionError("Corrupt final weight byte accepted")
    rejection_checks()
    norm_convention()
