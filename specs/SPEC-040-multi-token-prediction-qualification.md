---
ID: SPEC-040
Title: Multi-token prediction qualification
Status: green
Owner: "@jack"
Created: 2026-12-27
Verified: 2026-12-31
Target-Version: 0.5.0
Priority: P1
ADRs: ADR-004, ADR-010, ADR-013
---

# SPEC-040 — Multi-token prediction qualification

## Behavior

### SPEC-040-AC1 — Compatibility

**Given** an optional local MTP drafter
**When** the provider loads it
**Then** require pinned matching weights, architecture, tokenizer and memory headroom and default to standard decoding when absent.

**Verified-By:** test

### SPEC-040-AC2 — Correctness

**Given** identical guided tool and text workloads
**When** MTP is enabled experimentally
**Then** verify output quality, valid calls, cancellation, context isolation and verifier rejection handling against standard decoding.

**Verified-By:** test

### SPEC-040-AC3 — Performance

**Given** paired runs on reference hardware
**When** considering enablement
**Then** require at least 25% sustained decode improvement and 40 tokens/s, at most 500 MB extra footprint and at most 10% first-delta regression without relaxing existing release gates.

**Verified-By:** test

### SPEC-040-AC4 — Bounded speculative prefill

**Given** a text prompt or a tool continuation in the paired profiler
**When** the stateful target prepares the prompt
**Then** process each position once in order, keep all hidden rows for the drafter, limit paired prefill to 512 positions and project only the final position for long prompts. Preserve both verification rows and check cancellation before prefill and refuse unsupported lengths without truncation.

**Verified-By:** test

### SPEC-040-AC5 — Observe prefill memory

**Given** a paired trial with silent intervals before or between generated events
**When** measuring process footprint
**Then** sample independently during generation, include both periodic and event peaks, and fail closed on invalid samples.

**Verified-By:** test

### SPEC-040-AC6 — Release temporary activations between layers

**Given** a long speculative prefill on the pinned Qwen target
**When** the feed-forward layer projects back to the hidden dimension
**Then** materialize the result before continuing, preserve the original quantized arrays and produce identical values for prompt and verification blocks.

**Verified-By:** test

### SPEC-040-AC7 — Compact convolution history

**Given** a fresh Qwen cache for a speculative request
**When** a layer finishes prefill
**Then** retain independent storage for the convolution tail without changing its shape, dtype, values, recurrent state or position. Never share that cache across requests.

**Verified-By:** test

### SPEC-040-AC8 — Live evidence

**Given** a verified head and the installed target
**When** running the live qualification suite
**Then** compare all 30 outcomes against standard decoding through the same provider and tool executor. Require proposal telemetry on completed speculative requests, no fallback, verifier rejection, isolation, cancellation and denial of sensitive reads. Fail on missing evidence or truncated prompts.

**Verified-By:** test

For live requests exceeding 512 positions, render the full template once. Consume its tokens in order in chunks no larger than 512. Balance long chunks to avoid tiny tails while keeping the same token order. Intermediate chunks must produce no generated tokens and retain a valid stateful continuation. Count the complete prompt for agent budgets. Each new request starts with a fresh cache.

## Out of scope

Autonomous capture, computer control and cloud fallback.

## Paired qualification procedure

The opt-in Release profiler may load a separately published MTP head after verifying the source revision, target and drafter digests, exact tokenizer, text architecture and available memory. Use the target's tokenizer and the head's declared quantization. Compare the same guided and plain requests with and without speculation. Count actual proposed and accepted tokens and reject passthrough, missing telemetry, regressions or incomplete pairs. A profiler pass still requires the live outcome, isolation, cancellation and release gates before enabling MTP in the app.
