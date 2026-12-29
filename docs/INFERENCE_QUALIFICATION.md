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
