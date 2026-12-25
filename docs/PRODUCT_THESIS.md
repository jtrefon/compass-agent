# Product Thesis — What Makes Compass Agent World-Class

> Synthesized 2026-12-25 from public pain-point research and our engineering principles. This document is the why behind the roadmap. Every answer in the table maps to a spec; specs are the build contract.

## Definition of world-class

A world-class agent is not the one with the longest feature list. It is the one that:

1. **Never runs away** — deterministic loop breakers, hard budgets, no midnight quota fires.
2. **Never takes the machine down** — memory headroom checks, bounded caches, graceful refusals.
3. **Never lies or overreaches** — evidence-checked claims, minimal-change scope, reviewable diffs, undo.
4. **Never leaks** — local-first with zero outbound network in local mode, consistent secret policy across every tool, no silent cloud fallback.
5. **Feels instant** — sub-second first token on reference hardware, lean prompts (~2.5k tokens, not 36k), cached reads.
6. **Stays out of the way** — fewer, smarter approvals (sandbox first, risk-based prompts), batch review, no fatigue.
7. **Never forgets** — a persisted working-set ledger immune to compaction; pinned rules never evicted.
8. **Works offline out of the box** — in-process MLX, one pinned model, zero setup beyond download.
9. **Is provable** — every behavior traced to a spec AC and test; benchmarks and gates publish the truth.

## What the public record says (2026)

### 1. Runaway loops and token burn are the #1 trust killer

- A **Cursor** user reported the agent re-reading the exact same file range hundreds of times after a context summarization, with no client-side circuit breaker, burning tokens until manually aborted (Cursor forum, Sep 2026).
- **Codex** issue #37304: a resume loop ran **13.5 hours**, 7,692 self-triggered turns, 7,682 empty assistant messages, **~1.04B billed tokens after the user said stop**, and auto-compaction fired 47 times *inside* the loop, making each iteration more expensive.
- A complaint analysis of 35k+ posts (Aug 2025–Jul 2026) shows "excessive token consumption" rising to 10.8% overall and **19.1% of Codex complaint posts**; "slow response/latency" 10.1%; "unpredictable or inconsistent behavior" 10.1%.
- EMNLP 2026 observational study of **20,574 real coding-agent sessions**: **91.49%** of visible misalignments still need explicit user correction; "premature action" (acting before gathering context) accounts for 11.1% of failures.

**Our answer:** deterministic circuit breakers and budgets before features (SPEC-027), context ledger to stop re-read storms (SPEC-029), evidence-checked claims and scope guard (SPEC-031), performance budgets measured from 0.2.0 (SPEC-023).

### 2. Approval fatigue is a security failure, not a UX nit

- Anthropic reported **93% → 97%** permission-prompt approval rates; in a controlled test of 1,053 testers, people caught an injected dangerous command only **13.6%** of the time (auto mode blocked 89%), falling to ~**5%** after 50 prior prompts.
- The same research documents unreadable multi-line shell prompts that users cannot review even when they try.
- Many users enable "YOLO mode" because the alternative is hundreds of prompts per session (412 decisions/day reported by one engineer).

**Our answer:** sandbox first, approvals by risk (ADR-016). Contained commands run inside a Seatbelt sandbox without prompts when the session toggle is on; elevated commands always prompt with a plain-language risk breakdown; approvals batch per turn; every decision (auto or human) is audited (SPEC-012, SPEC-013).

### 3. Context compaction causes re-fetching and loops

- Analysis of compaction loops: agent searches → context fills → compacts → loses results → searches again, "repeating compactions for two hours without patching a single file."
- Safety/instruction rules are evicted from context after compaction — an architectural problem no model upgrade fixes.
- Local-model users report agents sending **50.9 KB** default prompts on a 16 GB Mac where a lean **10.1 KB** prompt (80% less) made the same task usable.

**Our answer:** a structured **Context Ledger** (working set: file hashes, read ranges, mutations, pinned rules, decisions) persisted outside the transcript (SPEC-029); compaction keeps rules and ledger ids, never splits tool pairs; lazy/cached reads; lean prompt budget ≤ 2,500 tokens; compaction rate-limited per turn (SPEC-027-AC4).

### 4. Local inference is fragile in memory, templates, and tool-call formats

- Reports of hard freezes and kernel panics on Apple Silicon from unbounded KV caches and prompt caches (7.4 GB prompt cache on top of 16 GB weights; 17 GB model → freezes on 24 GB), plus advice to set `iogpu.wired_limit_mb` manually.
- Same model behaves worse in a different engine because the chat template can't round-trip `role: tool` messages or the tool-call format isn't parsed — "it looks like a weak model, which is expensive."
- Several local stacks broke on multi-line JSON tool arguments (control characters) or rejected follow-up tool messages.

**Our answer:** structured tool calls via `MLXGuidedGeneration` (SPEC-010) with real-model round-trip integration tests (not just parsers); Resource Governor that refuses unsafe loads, bounds KV/prompt caches, caps RSS, and serializes inference (SPEC-030); benchmark gate starting in 0.2.0 (SPEC-023); `MLXScriptedLM` for weight-free unit tests.

### 5. Privacy claims collapse when agents phone home or guards are per-tool

- An Oct 2026 network audit of 12 local coding setups: every agent made outbound calls regardless of engine (update checks, catalogs, telemetry); one agent **silently sent the prompt to its vendor cloud when local setup failed**; agents left background processes running.
- In the same audit, an agent's `.env` guard on the file-read tool was bypassed by `cat .env` through the shell tool in 5 of 6 runs.

**Our answer:** zero-network local mode verified by a network-denied harness (SPEC-028-AC3), no silent cloud fallback (SPEC-028-AC4), one sensitive-file policy enforced identically across `read`/`search`/`write`/`edit`/`bash` (SPEC-028-AC1) plus sandbox-level confinement (SPEC-028-AC2), no leftover processes (SPEC-028-AC5).

### 6. Overreach, unreadable diffs, and false success reports erode trust

- EMNLP study: instruction-following failures are the largest cause (~36.5%), scope overreach ~9.5%, constraint violations the most common symptom (38.3%).
- Complaint trends: Cursor users report "aggressive or unwanted changes" (+3.3pp YoY) and "security risks from running the agent" (+4.8pp); output maintenance burden rising.

**Our answer:** minimal-change scope guard + diff review cards + evidence-checked final claims (SPEC-031), checkpointed undo per turn (SPEC-022), pinned rules never evicted (SPEC-020/029), lean toolset with guided calls, default deny-by-safety-tiers.

## What is obvious (and easy to get wrong)

| Obvious truth | How we honor it |
|---|---|
| Users want the agent to just work, not to configure 20 providers | One pinned local model; remote BYO is optional and additive (SPEC-019) |
| Stop must mean stop, immediately, without losing partial output | Cooperative `AgentSignal`, process-group kill, model stays loaded (SPEC-005-AC3, SPEC-012-AC4, SPEC-027-AC3) |
| Every action must be inspectable | NDJSON trace + review surface + evidence-checked summaries (SPEC-013, SPEC-017, SPEC-031) |
| State must never pollute the repo | Application Support only (ADR-007) |
| Prompts must be small for small models | ≤ 2,500 tokens, single stage-independent prompt |
| A test that needs a 3.5 GB download is not a unit test | `MLXScriptedLM` / scripted providers; real weights only in gated nightly benchmarks |
| Approvals should be rare but meaningful | Sandbox first, risk-based prompts, batch review (ADR-016) |

## What others do wrong (and we will not)

1. **Wrapping a loop in a graph in a loop** — overlapping stall detectors that fight each other (Compass IDE's own collapse). We have one loop, one set of deterministic breakers.
2. **Parsing tool calls from free text** — regex/repair heuristics across 7 formats. We use grammar-constrained decoding, or the model is unsupported.
3. **Per-tool safety patches** — guarding `read` but not `bash`. We have one policy engine consumed by every tool and the sandbox.
4. **Prompting for everything** — training users to click Allow reflexively. We contain first, ask only when containment is insufficient.
5. **Unbounded local caches** — letting MLX allocate until macOS or the GPU driver dies. We check headroom before load and cap caches.
6. **Hidden network traffic / silent cloud fallback** — local must mean local, provably.
7. **Vague "AI memory"** — ingesting every tool output into a vector store. We keep a deterministic ledger and curated notes.
8. **Subagents and orchestration frameworks** — confusing, non-deterministic, hard to audit. Explicitly out (ADR-015).
9. **Claiming success without evidence** — we cross-check summaries against tool results.
10. **Skipping measurement** — benchmarks are a release gate from 0.2.0, not a 2.0 afterthought.

## Features missing from the market that we will ship (our differentiators)

| Differentiator | Why it matters | Spec |
|---|---|---|
| **Sandbox-first, risk-based approvals** | Fixes the approval-fatigue + .env-bypass security hole in one design | SPEC-012, 013, 028 |
| **Deterministic loop circuit breaker** | Stops runaway loops/empty-turn fires; no vendor currently ships a client-side breaker this complete | SPEC-027 |
| **Context Ledger (working-set state)** | Compaction without amnesia; cached reads; no re-read storms | SPEC-029 |
| **Resource Governor for MLX** | Refuses loads that would freeze the Mac; bounded caches; RSS cap | SPEC-030 |
| **Guided structured tool calls** | No parser heuristics; invalid calls never execute | SPEC-010 |
| **Zero-network local mode proof** | Tested no-outbound-connection guarantee | SPEC-028 |
| **Evidence-checked change summaries + scope guard** | No more "tests pass" without a run; no silent scope creep | SPEC-031 |
| **Turn undo/checkpoint with non-revertible warnings** | Safe experimentation | SPEC-022 |
| **Published Release benchmarks as gate** | Credible speed claims | SPEC-023 |
| **Spec-driven, anti-slop engineering** | Auditable quality that competitors cannot copy quickly | SPEC-000, `docs/WORKFLOW.md` |

## Architecture upgrades required (all planned, none stubbed)

These are the concrete design consequences; specs define acceptance criteria before implementation begins.

1. **`AgentLoop` gains a deterministic RunGuard**: duplicate-call detector, no-progress detector, token/time budgets, compaction guard, structured stop report (SPEC-027).
2. **`ContextLedger` service** (`actor`): file hashes, read ranges, mutations, pinned rules, plan items; JSONL persistence; deterministic prompt assembly (SPEC-029, SPEC-020).
3. **`ResourceGovernor`** inside `Inference`: headroom check, cache caps, RSS monitor, single-owner lock (SPEC-030).
4. **`PolicyEngine`** (pure value type): risk classification, sensitive-path policy, scope guard; consumed by `ToolExecutor`, `ProcessSandbox`, and `RunCommandTool` — one source of truth (SPEC-012/013/028/031).
5. **`ProcessSandbox`** hardened: workspace-confined reads, deny sensitive locations, network denied by default (SPEC-012/028).
6. **`MLXModelProvider`** implemented against upstream `ChatSession` + `MLXGuidedGeneration` with memory-reporting hooks; no text parsers (SPEC-005/010/030).
7. **`BenchmarkHarness`** in Release measuring TTFT, tok/s, RSS, tool-call validity; committed budgets (SPEC-023).
8. **Evidence checker + diff renderer** over snapshots and tool results (SPEC-031, SPEC-022).

## Build doctrine: no stubs, plan first, prove everything

- **No stubs.** A type or method lands only in the same change as its spec implementation and tests. The only allowed placeholder in the repository is the current `MLXModelProvider` bootstrap stub, recorded in `Scripts/stub-allowlist.txt`; `guardrails.sh` fails on any new `notImplemented`/TODO placeholder and the allowlist must shrink to empty by the end of 0.2.0.
- **No unused scaffolding.** `.outskirts-baseline.json` is a shrinking ratchet; wiring a scaffold type (e.g., `ProcessSandbox`, `PromptCatalog`) is part of the spec that needs it.
- **Plan → spec → red → green → harden.** Acceptance criteria with Given/When/Then precede code; tests reference AC IDs; coverage is a ratchet, not a target to game.
- **Measure before claiming.** Any performance or resource statement must come from a committed Release benchmark run.
- **Determinism over heuristics.** All breakers, classifiers, redaction, scope, and evidence checks are pure functions with table-driven tests.

## How we will prove it (1.0 metrics)

| Metric | Target | Gate |
|---|---|---|
| Time to first token (Release, reference 16 GB Apple Silicon) | < 1.0 s | SPEC-023 |
| Decode throughput | ≥ 25 tok/s | SPEC-023 |
| Peak RSS in 20-turn tool session | < 6 GB (tunable by RAM class) | SPEC-023, SPEC-030 |
| Runaway loops per 1,000 tool runs | 0 (deterministic breaker tests) | SPEC-027 |
| Routine contained workflow prompts | 0 when session toggle on; elevated always prompts | SPEC-013 |
| Sensitive-path bypass across tools | 0 (shared expectation table) | SPEC-028 |
| Outbound connections in local mode | 0 | SPEC-028 |
| Harness task success (scripted + real-weight nightly) | ≥ 95% | SPEC-023 |
| Green AC traceability | 100% of green ACs mapped to passing tests | SPEC-000 |
| Coverage | pure logic 100% (as changed); overall ≥ 90% at 1.0 | `docs/COVERAGE_POLICY.md` |
