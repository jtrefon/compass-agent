# Benchmarks — reference baseline

> Produced by the gated Release benchmark run (`COMPASS_RUN_BENCHMARKS=1 ./Scripts/benchmark.sh`,
> which executes `Tests/LocalBenchmarkTests.swift` in Release configuration). Do not edit the
> baseline by hand: re-run the harness and commit the new numbers with the spec reference in the
> commit trailer. `./Scripts/benchmark.sh --check` is the release gate (SPEC-023-AC3): any core
> metric regressing more than 10% fails the release until fixed or waived below.

## Reference machine and configuration

| | |
|---|---|
| Hardware | Mac16,1 (Apple Silicon), 16 GB unified memory |
| OS | macOS 27.3.1 (26C91) |
| Toolchain | Xcode 27.3 (27C47), Swift 6.4.4 |
| Model | mlx-community_Qwen3.5-4B-MLX-4bit (pinned, ModelStore default directory) |
| Build | Release (`-configuration Release`; the test build adds `ENABLE_TESTABILITY=YES`) |
| Measured | 2026-12-26 |

## Measurement protocol

- The suite runs serialized (`.serialized`) so two sessions never contend for the governor's
  inference slot; contended runs distort both TTFT and decode windows.
- Report the initial model load separately. After a full unload, time a fresh load of both weights and tokenizer for the original warm-cache budget.
- The original `ttftSeconds` covers short, recall and the original tool-request prompt with no schema. `toolTTFTSeconds` uses the same first two measurements and the tool prompt with a real read schema. The structured call must have the expected name and arguments. First delta includes reasoning, text or a structured call. Visible answer latency is logged separately.
- Gate the slower of the two three-prompt average decode rates and the highest footprint observed across all four streams. Separately sample the production loop every 20 ms while it reads a temporary fixture and carries real history over 20 turns.
- Run on a clean commit. Only successful Release runs promote a candidate report. The release gate rejects mismatched revisions, invalid values and dirty checkouts.

### Control for the schema-enabled workload

SPEC-038 preserves the four original v0.2.0 thresholds. The additional schema-enabled baseline comes from the warm repeat on the same Mac with v0.2.0 production sources (`d7dca11`) and the corrected SPEC-034 test from `fa2d18d`. The two control runs averaged 0.4611 s and 0.4450 s to first delta across three prompts. The actual tool prompt took 0.8978 s and 0.8784 s. Peak samples were 3445.7 and 3501.1 MB. Keep the stricter historical memory budget even though the old harness only sampled at session end.

## Baseline

| Metric | Baseline | Direction |
|---|---|---|
| loadSeconds | 0.30 | lower |
| ttftSeconds | 0.21 | lower |
| toolTTFTSeconds | 0.444998 | lower |
| decodeTokPerSecond | 35.34 | higher |
| peakRSSMB | 2729.4 | lower |

Historical per-prompt detail from the original schema-free run: short 34.9 tok/s, 0.22 s TTFT, 224 tokens;
recall 35.0 tok/s, 0.21 s TTFT, 308 tokens; tool-use 36.1 tok/s, 0.21 s TTFT, 113 tokens.

## Waivers

None. A waiver is a line of the form `- <metric>: ADR-NNN` in this section, plus the ADR in
`docs/DECISIONS.md` explaining why the regression is accepted.
