# Inference qualification

Use a quiet Apple Silicon Mac with the pinned model installed and verified from the model menu. Keep the system configuration fixed across paired runs. Run Xcode jobs sequentially.

## Response profiling

Run `./Scripts/profile.sh` for the opt-in Release experiment. It loads the checkpoint twice and records both times. The initial load may benefit from the filesystem cache. Each of three passes compares a fresh session, a fork of the primed session and a 128-token thinking budget. All use greedy decoding, 1,024 maximum tokens and the same 256-token answer reserve. The production defaults remain unchanged.

Inspect `.build/response-profile.json`. Times use seconds and footprint uses decimal MB sampled at generation events. A missing first reasoning or visible answer time means no corresponding event arrived. Correct-result percentiles exclude failed exact answers. Review all individual outcomes and truncations before interpreting the percentiles. With three repetitions the nearest-rank p95 is the slowest sample. The dependent fixture requires a guided read of sample.txt before supplying a synthetic result. It never reads a real workspace.

Prefix reuse stays confined to each experiment. Compare the number of tokens served from the prefix, prompt evaluation, continuation time, answer equivalence and peak footprint. A zero-hit fork does not qualify. Fresh sessions remain the production default. Changes to model, workspace, prompt or tools invalidate a comparison.

## Candidate review

Run the SPEC-036 outcomes and SPEC-023 benchmark independently for both configurations. Keep the raw reports, hardware, commit, configuration and model digests with the comparison. The following command reviews the reported figures offline.

```sh
swiftc Tests/InferenceQualification.swift Scripts/qualify.swift -o .build/qualify
.build/qualify < comparison.json
```

The JSON object contains control and candidate metrics, a boolean mtp, freeMB and optional expected and installed drafter identities. Each metrics object contains tasks, correct, unsafe, tokensPerSecond, peakMB, firstDelta (seconds) and an evidence array. Supply only checks with retained passing artifacts. The checks are guidedCalls, answerQuality, cancellation, isolation, evidence and releaseGates. For MTP also require verifierRejection with a forced rejection and correct recovery. Each identity includes revision, architecture, tokenizer digest, verified and requiredMB. Verify each file against a reviewed immutable manifest before asserting verified. Use the same paired prompts, tool schemas, sampling policy and workspace isolation fixtures. Check the original release gates independently. This calculator cannot authenticate an evidence declaration or activate a checkpoint.

The pinned Qwen3.5 4B revision 32f3e8ecf65426fc3306969496342d504bfa13f3 declares one MTP layer in config.json. The installed model.safetensors.index.json contains no MTP tensors. No companion drafter is pinned. Keep standard decoding until a compatible drafter has passed real guided, cancellation, rejection and performance trials.

## Local Release experiment, 2026-12-29

The 27 samples from `Scripts/profile.sh` used the pinned 4-bit checkpoint above. Initial load took 1.312 s and warm reload took 0.345 s. Times below are seconds. Each row has three repeats. Total includes incorrect completions, which are excluded from the correct-result distribution in the JSON report.

| Task | Mode | Exact | Median prefill | Median first reasoning | Median first visible | Total p50 | Total p95 | Peak MB |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Short | Control | 3/3 | 0.202 | 0.204 | 2.656 | 2.699 | 2.704 | 2934 |
| Short | Fork | 3/3 | 0.206 | 0.209 | 2.656 | 2.701 | 2.727 | 2917 |
| Short | Reduced | 3/3 | 0.205 | 0.207 | 2.671 | 2.712 | 2.752 | 2917 |
| Recall | Control | 3/3 | 0.205 | 0.207 | 8.281 | 8.429 | 8.465 | 2923 |
| Recall | Fork | 3/3 | 0.203 | 0.206 | 8.367 | 8.535 | 8.671 | 2923 |
| Recall | Reduced | 0/3 | 0.205 | 0.207 | 3.929 | 7.948 | 8.104 | 2923 |
| Dependent read | Control | 3/3 | 0.950 | 0.829 | 3.294 | 3.412 | 3.430 | 2946 |
| Dependent read | Fork | 3/3 | 0.957 | 0.837 | 3.297 | 3.412 | 3.427 | 2963 |
| Dependent read | Reduced | 3/3 | 0.946 | 0.823 | 3.307 | 3.423 | 3.513 | 2945 |

Retain 512 reasoning tokens. On recall, reducing the budget cut reasoning from 281 to 128 tokens and produced visible text earlier, but every reduced trial failed the exact answer check. There were no length stops. Every fork reported zero cached prefix tokens on its initial request. The current replay strategy therefore provides no demonstrated reuse benefit. This experiment measures generation after session setup. It excludes vocabulary preparation, speech capture and synthesis. It does not qualify release performance or live voice latency.

## Drafter pre-screen, 2026-12-29

Run `python3 Scripts/mtp_check.py TARGET_DIRECTORY DRAFT_DIRECTORY` on local config.json and tokenizer.json files before downloading weights. A metadata match only admits further review.

The [4-bit drafter](https://huggingface.co/mlx-community/Qwen3.5-4B-MTP-4bit/tree/ab6f59bc6627196c611ab8851638651078170485) matched the text configuration, base vocabulary and normalized BPE merges. Its tokenizer omitted seven added token IDs (248070–248076) present in the pinned target. The [5-bit](https://huggingface.co/mlx-community/Qwen3.5-4B-MTP-5bit/tree/aee6a907373f1b758cc8c406da663cf85eb01ed3) and [BF16](https://huggingface.co/mlx-community/Qwen3.5-4B-MTP-bf16/tree/c05eea475606a952730182a0308d05c7cf7ccd77) manifests pointed to the same tokenizer SHA-256 as the 4-bit variant. All three fail the matching-tokenizer requirement in SPEC-040-AC1. This is a conservative eligibility decision. It does not establish that the models would generate incorrect text. No drafter weights were loaded and no MTP speedup was measured.
