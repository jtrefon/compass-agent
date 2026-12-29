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


if __name__ == "__main__":
    check()
