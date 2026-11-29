#!/usr/bin/env bash
# Remove the watcher and restore normal behavior on next boot.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$0" "$@"
fi

systemctl disable --now cpu-unlock.service 2>/dev/null || true
rm -f /etc/systemd/system/cpu-unlock.service \
      /etc/systemd/system/cpu-unlock-resume.service \
      /usr/local/bin/cpu-unlock.sh \
      /usr/local/bin/cpu-unlock-watch.sh \
      /usr/lib/systemd/system-sleep/99-cpu-unlock \
      /etc/udev/rules.d/72-cpu-unlock.rules

systemctl daemon-reload
udevadm control --reload-rules

echo "Uninstalled. The firmware limit returns on reboot."
