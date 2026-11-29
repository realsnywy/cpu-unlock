#!/usr/bin/env bash
# Install the RAPL power-limit watcher. Re-run as a normal user; it uses sudo.
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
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
udevadm control --reload-rules
systemctl enable --now cpu-unlock.service

# Apply immediately so the report below is accurate.
/usr/local/bin/cpu-unlock.sh
sleep 1

echo
echo "Installed and running."
echo "Power profile : $(/usr/bin/powerprofilesctl get 2>/dev/null || echo unknown)"
B=/sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0
echo "RAPL PL1      : $(cat "$B/constraint_0_power_limit_uw") uW"
echo "RAPL PL2      : $(cat "$B/constraint_1_power_limit_uw") uW"
echo
systemctl --no-pager --lines=0 status cpu-unlock.service || true
