#!/usr/bin/env bash
# Remove the watcher and restore normal behavior on next boot.
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$DIR/uninstall.sh" "$@"
fi

systemctl disable --now cpu-unlock.service 2>/dev/null || true
rm -f /etc/systemd/system/cpu-unlock.service \
      /etc/systemd/system/cpu-unlock-resume.service \
      /usr/local/bin/cpu-unlock.sh \
      /usr/local/bin/cpu-unlock-watch.sh \
      /usr/lib/systemd/system-sleep/99-cpu-unlock \
      /etc/udev/rules.d/72-cpu-unlock.rules
rm -rf /etc/systemd/system/cpu-unlock.service.d

# Leave the generic limits at the EC's own 45 W / 70 W defaults instead of
# whatever profile happened to be active when the watcher stopped.
for base in /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0 \
            /sys/class/powercap/intel-rapl/intel-rapl:0; do
    if [ -e "$base/constraint_0_power_limit_uw" ]; then
        echo 45000000 > "$base/constraint_0_power_limit_uw" 2>/dev/null || true
    fi
    if [ -e "$base/constraint_1_power_limit_uw" ]; then
        echo 70000000 > "$base/constraint_1_power_limit_uw" 2>/dev/null || true
    fi
done

systemctl daemon-reload

echo "Uninstalled. RAPL limits restored to 45 W / 70 W until reboot."
