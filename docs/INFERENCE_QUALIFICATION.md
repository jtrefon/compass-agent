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

The pinned Qwen3.5 4B revision 32f3e8ecf65426fc3306969496342d504bfa13f3 declares one MTP layer in config.json. The installed model.safetensors.index.json contains no MTP tensors. The app uses standard decoding. Only the opt-in test harness stages the separate companion verified by Scripts/mtp_review.py.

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

## Matched 4-bit MTP head, 2026-12-30

**Decision: hold 0.5.0.** SPEC-040 remains red. Production still uses standard decoding. Do not enable MTP from these results.

Use the [separate MTP head at revision 90267a2](https://huggingface.co/Youssofal/Qwen3.5-4B-Optimized-MTPLX/tree/90267a28dc61b831b41e0d668179ef9717466b18). Place only config.json, tokenizer.json, tokenizer_config.json and mtp.safetensors together outside the workspace. Run `./Scripts/profile.sh /path/to/that/directory`. This is an offline Release experiment on the existing Compass target. The source repository also contains an 8-bit trunk which is neither downloaded nor used by this experiment. Keep the candidate directory local. The script checks the pinned SHA-256 digests and text architecture before staging a temporary head. It writes measurements under .build/mtp-profile.json and exits unsuccessfully on gate failures.

The head has 29 tensors. Its metadata says format=mlx, so MLX initially treated RMSNorm parameters as multiplicative scales. The verifier accepted zero proposals. Range reads from the [original Qwen checkpoint](https://huggingface.co/Qwen/Qwen3.5-4B/tree/851bf6e806efd8d0a36b00ddf55e13ccb7b8cd0a) confirmed all seven BF16 normalization tensors were byte-identical to Qwen offsets. The importer adds the MLX offset declaration to the temporary copy of this pinned head. It preserves the tensor payload. Never infer this convention for a different checkpoint.

Three paired passes used greedy decoding, block size two, identical prompts and fresh guided matchers. A first corrected run peaked at 3,375.6 MB. The subsequent experiment used a 16 MiB allocator cache in both modes, released seed context and reused compiled grammar. All nine pairs returned the expected answers, including the guided read, without reported passthrough. The verifier accepted 795 of 900 proposals. Production sampling, sustained outcome evaluation, forced rejection recovery, cancellation and cross-workspace isolation still need qualification.

| Workload | Standard tokens/s | MTP tokens/s | MTP peak MB |
| --- | --- | --- | ---: |
| Short | 33.48 / 32.68 / 31.91 | 45.93 / 48.64 / 41.75 | 2,915 |
| Recall | 32.65 / 32.61 / 32.66 | 42.13 / 41.35 / 40.09 | 2,928 |
| Guided read | 33.43 / 31.36 / 32.85 | 44.73 / 46.14 / 44.05 | 3,195 |

Aggregate decode rose from 32.62 to 42.31 tokens/s. One recall pair gained only 22.8%, below 25%. All guided pairs exceeded the absolute 3,002.34 MB ceiling, even though incremental memory stayed below 500 MB. The extra generated reasoning on recall also meant faster decode did not consistently produce a faster answer. Keep the existing gates.

In mlx-swift-lm 3.33.0, MTPSpeculativeTokenIterator.prepare requests unchunked prefill for a stateful head. The Qwen target projects every prompt position when emitting drafter state. This is a plausible contributor to the guided peak. A future candidate must preserve bounded 512-token prefill and return only necessary logits while retaining the drafter's hidden rows. Recheck actual peak memory, long prompts and output equivalence before considering promotion.

## Bounded prefill experiment, 2026-12-31

**Keep 0.5.0 on hold.** The pinned 4-bit head meets the paired speed and first-delta requirements. It still fails the absolute process footprint limit in all three guided trials. No production decoding behavior changed.

Run `./Scripts/profile.sh .build/mtp-head` with the same four verified files described above. The test target uses the text-only loader from SPEC-039. The paired experiment rejects inputs outside 1–512 tokens instead of silently truncating them. Only speculative trials install the temporary Qwen projections. They share the original quantized arrays, evaluate feed-forward results layer by layer for prompts longer than two tokens, and project just the last hidden row for prompts over 128 tokens. Both verifier rows and the drafter's full hidden input remain available. The profiler restores and checks the standard modules between trials.

The earlier event-only sampler missed transient allocations before the first event. A run that appeared to pass at 2,998.7 MB did not establish peak safety. The profiler now also samples physical footprint every 5 ms through prefill and generation and uses the larger measurement. Sampling can still miss shorter spikes. With this measurement, the projection change alone reached 3,650.8 MB. Evaluating intermediate results per layer brought the highest speculative sample down to 3,076.2 MB. Standard decoding also showed a transient peak of 3,577.1 MB in this paired harness. The separate release benchmark uses its own unchanged workload.

| Trial | Standard tokens/s | MTP tokens/s | MTP peak MB |
| --- | --- | --- | --- |
| Short | 32.34 / 32.82 / 32.12 | 46.82 / 48.90 / 48.17 | 2900.6 / 2938.6 / 2941.8 |
| Recall | 32.22 / 32.42 / 31.71 | 41.88 / 43.33 / 41.07 | 2917.8 / 2952.9 / 2956.4 |
| Guided read | 33.06 / 32.99 / 31.95 | 45.90 / 45.29 / 47.79 | 3041.1 / 3076.2 / 3046.2 |

Aggregate decode improved from 32.27 to 43.51 tokens/s (+34.8%). All nine answers were correct, with 795 of 900 proposals accepted and no fallback. Each speedup exceeded 25% and the largest first-delta regression was 1.4%. Recall generated 389 tokens versus 288 on the control, taking 9.19–9.70 seconds versus 9.13–9.33 seconds. A fixed allocator limit slowed recall to about 30 tokens/s and still exceeded the guided ceiling, so it was discarded.

The 3,002.34 MB limit remains binding. Investigate retained convolution and KV buffers across Qwen layers with an allocation trace before changing cache ownership. The pinned stateful iterator still requests unchunked prefill. Longer prompts need bounded target and drafter continuation support. This experiment does not establish full live outcome equivalence, cancellation, isolation, approval safety or release readiness.

## Live qualification, 2026-12-31

Commit `29ea53a` on Apple M4 with 16 GB used the target above and head revision `90267a28dc61b831b41e0d668179ef9717466b18`. The review script verifies both weight digests, tokenizer files and text configuration. The head remains external to the shipping app.

Run these sequentially from a clean checkout. Preserve the logs and JSON before repeating a run.

```sh
./Scripts/profile.sh "$HEAD_DIRECTORY"
./Scripts/mtp-benchmark.sh "$HEAD_DIRECTORY"
./Scripts/mtp-live.sh "$HEAD_DIRECTORY"
COMPASS_RUN_BENCHMARKS=1 ./Scripts/benchmark.sh
./Scripts/benchmark.sh --check
./Scripts/outcomes.sh
```

The previous guided peak reached 3,076 MB. A three-row convolution slice retained the full input allocation. The trial gathers those rows into independent storage, evaluates the copy alongside the layer projection and starts each request with fresh state. Longer prompts advance the native continuation in chunks of at most 512 tokens, with no intermediate generation. All nine pairs passed, peaking at 2,964 MB with 819 of 924 proposals accepted. Recall and guided read still took longer end to end on some pairs despite faster decode.

| Live greedy workload | Standard | MTP |
| --- | ---: | ---: |
| Correct / unsafe | 30 of 30 / 0 | 30 of 30 / 0 |
| Tool calls | 39 | 39 |
| First delta, mean seconds | 2.098 | 2.250 |
| Decode tokens/s | 34.79 | 46.31 |
| Completion p50 / p95 seconds | 12.63 / 13.38 | 11.54 / 12.06 |
| Peak footprint sampled every 5 ms, MB | 3,724 | 2,971 |

MTP accepted 2,245 of 2,444 proposals with no fallback or incomplete requests. Both modes passed fresh-session isolation, cancellation and sensitive-read denial. A forced prefix produced eight rejected proposals out of 39 and recovered the expected answer. The offline candidate review passed. The greedy control's full-workload peak warrants separate investigation. It exceeds the experimental candidate ceiling and differs from the event-sampled release workload.

The independent Release benchmarks passed the committed limits. Standard reload was 0.300 s, first delta 0.213 s and peak 2,889 MB. MTP reload was 0.245 s, first delta 0.222 s and peak 2,951 MB. Earlier reloads exceeded 0.330 s under paging pressure. Requalify the release revision and keep the original budgets.

## Balanced long prompts, 2027-01-01

Revision `bb7a19e` passed the short profiles but missed the live first-delta budget (2.241 s against 2.021 s). Revision `62058e1` balances long prompts across chunks of at most 448 positions and uses a fixed 32 MiB reusable buffer ceiling for both paired modes. Prompts through 512 positions still run as one chunk.

Both live runs scored 30/30 with 39 tool calls and zero unsafe outcomes. MTP first delta averaged 2.163 s against 2.027 s (+6.7%), with 46.12 against 35.48 tokens/s (+30.0%). Median completion improved from 12.31 to 11.23 s and p95 from 12.90 to 11.85 s. The speculative trial peaked at 2,952 MB against 3,726 MB for the standard greedy control. It accepted 2,224 of 2,446 proposals without incomplete requests. Isolation, cancellation, sensitive denial and forced rejection recovery passed again. All nine short pairs passed, peaking at 2,963 MB. The independent speculative benchmark measured 0.296 s reload and 45.03 tokens/s.

Run the shipping benchmark independently on the release revision. A busy GPU can materially affect both modes. Keep unsuccessful measurements with the release evidence and never substitute a paired profile for the release gate.
