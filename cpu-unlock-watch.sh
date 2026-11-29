#!/bin/sh
# Re-assert the RAPL limits periodically. The script is a no-op when the
# values already match, so this is cheap: one short process every interval.
# Covers EC resets, profile switches, AC changes and resume with no ordering
# assumptions.
INTERVAL=${CPU_UNLOCK_INTERVAL:-15}

while :; do
    timeout 5 /usr/local/bin/cpu-unlock.sh || true
    sleep "$INTERVAL"
done
