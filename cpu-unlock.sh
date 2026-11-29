#!/bin/sh
# Derive Intel RAPL package limits from the active power profile.
# KDE / power-profiles-daemon is the single source of truth.
# performance: 45W/70W   balanced: 45W/70W   power-saver: 20W/35W
#
# 45W/70W is the EC's own SPL/SPPT on the LOQ 15IAX9E. The package is
# current-limited by the EC (ppt_cpu_cl = 35A), which tops out around 44W,
# so a higher PL1 never actually binds. Keep the limit at the EC's SPL.
# On battery everything is clamped to the EC's own defaults (45W/70W).

prof=$(/usr/bin/powerprofilesctl get 2>/dev/null)
online=$(cat /sys/class/power_supply/ADP0/online 2>/dev/null)

# p-p-d may not be up yet during early boot; fall back to AC state.
if [ -z "$prof" ]; then
    if [ "$online" = "1" ]; then prof=performance; else prof=balanced; fi
fi

case "$prof" in
    performance) PL1_UW=45000000; PL2_UW=70000000 ;;
    power-saver) PL1_UW=20000000; PL2_UW=35000000 ;;
    *)           PL1_UW=45000000; PL2_UW=70000000 ;;
esac

# Battery clamp: never above the EC's defaults while on DC.
if [ "$online" != "1" ]; then
    [ "$PL1_UW" -gt 45000000 ] && PL1_UW=45000000
    [ "$PL2_UW" -gt 70000000 ] && PL2_UW=70000000
fi

setval() {
    [ -e "$1" ] || return 0
    [ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0
    echo "$2" > "$1" 2>/dev/null || true
}

for base in /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0 \
            /sys/class/powercap/intel-rapl/intel-rapl:0; do
    setval "$base/constraint_0_power_limit_uw" "$PL1_UW"
    setval "$base/constraint_1_power_limit_uw" "$PL2_UW"
done
