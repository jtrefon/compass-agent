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
- `loadSeconds`: wall time of `MLXChatEngine.load()` (weights + tokenizer). Page-cache state
  dominates this metric: the committed baseline is a warm-cache run; cold-cache runs land
  around 1–2.5 s and should not be compared against it without a waiver.
- As of SPEC-034, first delta includes reasoning, text or a structured call. Each session separately reports time to visible text when available. Decode spans first delta through completion.
- The tool case supplies a real schema and verifies the returned name and arguments. Core peak footprint is the maximum sampled at stream events. The 20-turn workload samples separately every 20 ms while the production loop reads a temporary fixture and carries the actual transcript forward.
- Run on a clean commit. Only successful Release runs promote a candidate report. The release gate rejects mismatched revisions, invalid values and dirty checkouts.
- The table below predates SPEC-034. It used end-of-session memory and a tool prompt without a schema. Retain the historical thresholds pending review of corrected measurements.

## Baseline

| Metric | Baseline | Direction |
|---|---|---|
| loadSeconds | 0.30 | lower |
| ttftSeconds | 0.21 | lower |
| decodeTokPerSecond | 35.34 | higher |
| peakRSSMB | 2729.4 | lower |

Per-prompt detail from the baseline run: short 34.9 tok/s, 0.22 s TTFT, 224 tokens;
recall 35.0 tok/s, 0.21 s TTFT, 308 tokens; tool-use 36.1 tok/s, 0.21 s TTFT, 113 tokens.

## Waivers

None. A waiver is a line of the form `- <metric>: ADR-NNN` in this section, plus the ADR in
`docs/DECISIONS.md` explaining why the regression is accepted.
