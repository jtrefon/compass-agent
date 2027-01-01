# Live conversation on macOS

Select the waveform or press ⌥⌘V to start in the foreground. Secondary-click the waveform to choose ⌥⌘L or ⌥⌘T. Start only where replies can be heard safely. Live mode speaks visible replies for this session, independently of the composer's speaker toggle. Escape ends the session. Leaving the app, changing workspace or opening a visual approval stops audio. A spoken “yes” cannot authorize a tool.

## Default behavior

Until both hardware routes qualify, press **Finish** to stop capture and review the final transcript. **Retry** discards it. **Send** submits the reviewed text without replacing the typed draft. **Interrupt** stops playback and generation and starts a fresh utterance. **Talk** starts the next turn. Stage images separately with the regular composer.

Continuous mode uses the native voice-processing input, sustained activity and silence, and the final transcript. Only speech with at least two words distinct from the current playback can interrupt it automatically. Single-word interruptions and overlaps with the same vocabulary can be missed. The explicit interrupt button remains available. A device failure ends capture and returns to manual input. If recognition is unavailable, install the matching language and check microphone permission in System Settings.

## Verification

Run the following sequentially on macOS 27 with the relevant local assets installed.

- `./Scripts/preflight.sh` exercises scripted voice turns, late callbacks, cancellation, frame conversion, interruption, visual consent, UI rendering and the fail-closed evidence gate.
- `./Scripts/voice-smoke.sh` synthesizes a fixed English phrase into memory, drives the native recognizer at audio speed and checks speech onset, silence, final text and locale ownership. It requires installed US English assets and does not use a microphone or speakers.
- `./Scripts/voice-trial.sh` runs the Release test host with the installed model, no workspace and no tools. Select **Start microphone and spoken replies** in the visible window within 90 seconds to exercise automatic turns. Use non-sensitive test phrases. Escape ends the trial. A successful smoke conversation alone cannot qualify the feature.

## SPEC-050 evidence

Use an external timing reference with the built-in speaker and microphone, then repeat with a headset. Record at least 20 complete warm trials for each route. Include slow samples and report any failure. Retain the hardware, OS, model revision, tested commit, stimulus schedule and text benchmark logs with the review. Do not retain microphone recordings.

Measure each interval in milliseconds. Use actual audible output for response and interruption, since queuing an utterance does not establish playback.

| Field | Interval | Nearest-rank p95 |
| --- | --- | --- |
| activation | Activation to first captured input frame | < 150 |
| partial | Speech onset to first visible partial | < 300 |
| endpoint | Speech end to submitting final text | < 500 |
| response | Speech end to first audible answer | ≤ 1,500 |
| interruption | Near-end speech onset to playback stopping | < 150 |

Include separate checks for denied and revoked access, route changes, playback alone, near-end interruption, app deactivation, late results, spoken tool consent and credential-bearing replies. Exercise actual approval UI in the workspace app with disposable fixtures. Check network and filesystem activity for audio egress and persisted audio. Confirm all text gates on the candidate independently. Record outcomes even when unsuccessful.

The JSON report has two arrays, `builtIn` and `headset`. Each sample contains the five numeric fields above. Include booleans `permission`, `echo`, `adversarial` and `textGates`, and integer incident counts `unintendedApprovals`, `egress` and `persisted`. Each check must pass and every incident count must be zero.

```sh
swiftc Sources/UI/LiveQualification.swift Scripts/voice-review.swift -o .build/voice-review
.build/voice-review < /path/to/measurements.json
```

The checker evaluates submitted measurements only. Review source evidence before adding a passing LiveQualification.json to the app resources. Requalify after changes to capture, playback, model, route support or inference. No report ships with this implementation.
