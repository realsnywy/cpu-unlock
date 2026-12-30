#!/bin/sh
# Re-assert the RAPL limits immediately on power-profile changes, with a
# periodic safety poll for EC resets, AC changes and resume.
INTERVAL=${CPU_UNLOCK_INTERVAL:-15}
MATCH="type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='/net/hadess/PowerProfiles'"

apply() {
    timeout 5 /usr/local/bin/cpu-unlock.sh || true
}

apply
while :; do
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
    # Safety re-assert if no profile change arrived during the interval.
    apply
done
