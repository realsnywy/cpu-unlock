#!/usr/bin/env bash
# Install the RAPL power-limit watcher. Re-run as a normal user; it uses sudo.
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$DIR/install.sh" "$@"
fi

# Remove anything left by earlier attempts.
systemctl disable --now cpu-unlock.service 2>/dev/null || true
rm -f /etc/systemd/system/cpu-unlock-resume.service \
      /usr/lib/systemd/system-sleep/99-cpu-unlock \
      /etc/udev/rules.d/72-cpu-unlock.rules

install -m 755 "$DIR/cpu-unlock.sh"       /usr/local/bin/cpu-unlock.sh
install -m 755 "$DIR/cpu-unlock-watch.sh" /usr/local/bin/cpu-unlock-watch.sh
install -m 644 "$DIR/cpu-unlock.service"  /etc/systemd/system/cpu-unlock.service

systemctl daemon-reload
systemctl enable --now cpu-unlock.service

# Apply immediately so the report below is accurate.
/usr/local/bin/cpu-unlock.sh
sleep 1

if ! systemctl is-active --quiet cpu-unlock.service; then
    echo "ERROR: cpu-unlock.service did not stay active after install." >&2
    systemctl --no-pager --lines=20 status cpu-unlock.service >&2 || true
    journalctl --no-pager -n 20 -u cpu-unlock.service >&2 || true
    exit 1
fi

echo
echo "Installed and running."
prof=$(busctl --system get-property \
    net.hadess.PowerProfiles /net/hadess/PowerProfiles \
    net.hadess.PowerProfiles ActiveProfile 2>/dev/null || true)
prof=${prof#s \"}
prof=${prof%\"}
echo "Power profile : ${prof:-unknown}"
B=
for base in /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0 \
            /sys/class/powercap/intel-rapl/intel-rapl:0; do
    if [ -r "$base/constraint_0_power_limit_uw" ]; then
        B=$base
        break
    fi
done
if [ -n "$B" ]; then
    echo "RAPL PL1      : $(cat "$B/constraint_0_power_limit_uw") uW"
    echo "RAPL PL2      : $(cat "$B/constraint_1_power_limit_uw") uW"
    [ -r "$B/constraint_0_time_window_us" ] && \
        echo "RAPL PL1 win  : $(cat "$B/constraint_0_time_window_us") us"
else
    echo "RAPL limits   : interface not found"
fi
echo
systemctl --no-pager --lines=0 status cpu-unlock.service || true
