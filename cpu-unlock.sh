#!/bin/sh
# Derive Intel RAPL package limits from the active power profile.
# KDE / power-profiles-daemon is the single source of truth.
#
# AC:  performance 45W/70W, balanced 35W/45W, power-saver 15W/15W
# DC:  performance 30W/40W, balanced 30W/35W, power-saver 15W/15W
#
# 45W/70W is the EC's own SPL/SPPT on the LOQ 15IAX9E. The package is
# current-limited by the EC (ppt_cpu_cl = 35A), which tops out around 44W,
# so a higher PL1 never actually binds. Keep the AC limit at the EC's SPL.
# Balanced intentionally stays at 35W/45W for quiet daily use: light daily
# tasks already sit below PL1, and raising balanced mostly adds heat/fan noise
# on sustained loads without making normal work faster. It keeps a modest PL2
# burst for responsive short tasks; power-saver uses PL2 = PL1 so it has no
# higher-power bursts at all. Use performance (45W/70W) for gaming/heavy loads.
#
# The firmware leaves the PL1 averaging window at ~56 s. A 1 s window clamps
# almost immediately and can produce per-second boost/clamp frame-time spikes.
# Use 20 s instead: the lowest Windows / Lenovo Legion Toolkit exposes (LLT's
# default is 28 s). This smooths bursts while still enforcing PL1 on sustained
# loads, well below the firmware's 56 s window.

# Query p-p-d over D-Bus directly. powerprofilesctl is a Python script and
# costs ~100ms of CPU per call, which is far too much for a frequent poll.
prof=$(busctl --system get-property \
    net.hadess.PowerProfiles /net/hadess/PowerProfiles \
    net.hadess.PowerProfiles ActiveProfile 2>/dev/null)
prof=${prof#s \"}
prof=${prof%\"}

online=$(cat /sys/class/power_supply/ADP0/online 2>/dev/null) || online=

# p-p-d may not be up yet during early boot; fall back to the platform
# profile, then to AC state.
if [ -z "$prof" ]; then
    plat=$(cat /sys/firmware/acpi/platform_profile 2>/dev/null) || plat=
    case "$plat" in
        low-power)             prof=power-saver ;;
        performance|balanced)  prof=$plat ;;
    esac
fi

case "$online" in
    0|1) ;;
    *) echo "cpu-unlock: unknown AC state '$online', using battery limits" >&2 ;;
esac

if [ -z "$prof" ]; then
    if [ "$online" = "1" ]; then prof=performance; else prof=balanced; fi
fi

PL1_WINDOW_US=20000000

# Never treat an unexpected/parsed-wrong profile as performance.
case "$prof" in
    power-saver|balanced|performance) ;;
    *)
        echo "cpu-unlock: unknown power profile '$prof', using balanced" >&2
        prof=balanced ;;
esac

if [ "$online" = "1" ]; then
    case "$prof" in
        power-saver) PL1_UW=15000000; PL2_UW=15000000 ;;
        balanced)    PL1_UW=35000000; PL2_UW=45000000 ;;
        performance) PL1_UW=45000000; PL2_UW=70000000 ;;
    esac
else
    case "$prof" in
        power-saver) PL1_UW=15000000; PL2_UW=15000000 ;;
        balanced)    PL1_UW=30000000; PL2_UW=35000000 ;;
        performance) PL1_UW=30000000; PL2_UW=40000000 ;;
    esac
fi

# setval FILE VALUE [TOLERANCE]
# The kernel quantizes some sysfs values (e.g. the 20 s PL1 window reads back
# as 19999216 us), so allow a tolerance to avoid rewriting them every poll.
setval() {
    file=$1
    val=$2
    tol=${3:-0}
    [ -e "$file" ] || return 0
    cur=$(cat "$file" 2>/dev/null) || cur=
    if [ "$cur" = "$val" ]; then
        return 0
    fi
    if [ "$tol" -gt 0 ] 2>/dev/null; then
        case "$cur" in
            ''|*[!0-9]*) ;;
            *)
                diff=$((cur - val))
                [ "$diff" -lt 0 ] && diff=$((-diff))
                [ "$diff" -le "$tol" ] && return 0 ;;
        esac
    fi
    printf '%s\n' "$val" 2>/dev/null > "$file"
}

applied=
failed=
for base in /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0 \
            /sys/class/powercap/intel-rapl/intel-rapl:0; do
    [ -e "$base/constraint_0_power_limit_uw" ] || continue
    if setval "$base/constraint_0_time_window_us" "$PL1_WINDOW_US" 10000 &&
       setval "$base/constraint_0_power_limit_uw" "$PL1_UW" &&
       setval "$base/constraint_1_power_limit_uw" "$PL2_UW"; then
        applied=1
    else
        failed="$failed $base"
    fi
done

if [ -z "$applied" ]; then
    if [ -n "$failed" ]; then
        echo "cpu-unlock: failed to write RAPL limits on:$failed" >&2
    else
        echo "cpu-unlock: no RAPL domain found" >&2
    fi
fi
