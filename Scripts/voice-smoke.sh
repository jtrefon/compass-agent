#!/bin/sh
# Speak into memory only. Requires installed US English SpeechTranscriber assets.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
marker=.build/run-live-speech
(set -C; : > "$marker")
trap 'rm -f "$marker"' EXIT
log=.build/voice-smoke.log
./Scripts/test.sh '-only-testing:CompassAgentTests/LiveInputTests/localRoundTrip()' > "$log" 2>&1 || {
    tail -30 "$log"
    exit 1
}
grep -F 'Test localRoundTrip() passed' "$log"
