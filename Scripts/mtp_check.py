"""Offline pre-screen for Qwen3.5 MTP candidates. Never loads or approves weights."""
import argparse
import json
from pathlib import Path
import sys


def metadata(folder, kind):
    config = json.loads((folder / "config.json").read_bytes())
    text = config["text_config"]
    if config["model_type"] != kind or text["model_type"] != "qwen3_5_text":
        raise ValueError(f"Unexpected architecture in {folder}")
    for key in ("hidden_size", "vocab_size", "eos_token_id"):
        if not isinstance(text[key], int) or text[key] <= 0:
            raise ValueError(f"Invalid {key}")
    tokenizer = json.loads((folder / "tokenizer.json").read_bytes())
    model = tokenizer["model"]
    if not model["vocab"] or not tokenizer["added_tokens"]:
        raise ValueError("Missing vocabulary or special tokens")
    # Hugging Face stores BPE pairs either as two strings or as one space-separated line.
    model["merges"] = [" ".join(pair) if isinstance(pair, list) else pair for pair in model["merges"]]
    return text, tokenizer


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path)
    parser.add_argument("draft", type=Path)
    args = parser.parse_args()
    target, tokens = metadata(args.target, "qwen3_5")
    draft, proposed = metadata(args.draft, "qwen3_5_mtp")
    if target != draft:
        raise ValueError("Text model configuration mismatch")
    if tokens != proposed:
        actual = {item["id"] for item in tokens["added_tokens"]}
        other = {item["id"] for item in proposed["added_tokens"]}
        raise ValueError(f"Tokenizer mismatch. Differing added token IDs {sorted(actual ^ other)}")
    print("Metadata matches. Weight verification, headroom and paired qualification still required.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, TypeError, ValueError) as error:
        sys.exit(f"Keep standard decoding. {error}")
