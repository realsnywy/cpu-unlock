#!/bin/sh
# Re-assert the RAPL limits immediately on power-profile changes, with a
# periodic safety poll for EC resets, AC changes and resume.
INTERVAL=${CPU_UNLOCK_INTERVAL:-15}
case "$INTERVAL" in
    ''|0*|*[!0-9]*) INTERVAL=15 ;;
esac
MATCH="type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='/net/hadess/PowerProfiles'"

apply() {
    timeout 5 /usr/local/bin/cpu-unlock.sh || true
}

apply
while :; do
    start=$(date +%s)
    if command -v dbus-monitor >/dev/null 2>&1 &&
       command -v stdbuf >/dev/null 2>&1; then
        timeout "$INTERVAL" stdbuf -oL dbus-monitor --system "$MATCH" 2>/dev/null |
        while IFS= read -r line; do
            case "$line" in
                *'"ActiveProfile"'*) apply ;;
            esac
        done
    else
        sleep "$INTERVAL"
    fi
    # Keep the interval cadence even if dbus-monitor exits immediately (e.g.
    # the system bus is unavailable or restarts).
    now=$(date +%s)
    elapsed=$((now - start))
    if [ "$elapsed" -lt "$INTERVAL" ]; then
        [ "$elapsed" -lt 0 ] && elapsed=0
        sleep $((INTERVAL - elapsed))
    fi
    # Safety re-assert if no profile change arrived during the interval.
    apply
done
