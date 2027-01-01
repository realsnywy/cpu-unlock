# CPU power-limit tuning (Lenovo LOQ 15IAX9E / i5-12450HX)

The firmware can ship a 25 W RAPL package limit, which pins the CPU near base
clock. This script keeps RAPL in sync with the active power profile via
`power-profiles-daemon`:

| Power profile | On AC          | On battery     |
|---------------|----------------|----------------|
| performance   | 45 W / 70 W    | 30 W / 40 W    |
| balanced      | 35 W / 45 W    | 30 W / 35 W    |
| power-saver   | 15 W / 15 W    | 15 W / 15 W    |

These are the intended quiet-daily values. Performance keeps the full burst
for gaming on AC and a conservative cap on battery. Balanced deliberately stays
at 35 W sustained / 45 W short burst: light daily tasks already sit below PL1,
and raising balanced mostly adds heat and fan noise under sustained loads
without making normal work faster. Power-saver is a strict 15 W profile for
maximum battery life and near-silent AC operation; it has no bursts.

`power-profiles-daemon` stays in charge of EPP and the platform profile. This
only writes the generic kernel `powercap` limits — no Lenovo WMI or
firmware-attributes.

## Why these limits

The CPU is current-limited by the EC (`ppt_cpu_cl = 35 A`), which tops out
around 44 W under full load. The 45 W performance PL1 sits just above that and
matches the EC's SPL/SPPT (`ppt_pl1_spl = 45`, `ppt_pl2_sppt = 70`); a higher
PL1 does not buy more performance. Balanced and power-saver use lower caps;
light tasks sit below them and are unaffected, while sustained loads run cooler.

PL1 is only an average over `constraint_0_time_window_us`. The firmware leaves
that window at ~56 s, which lets the package sit above PL1 for tens of seconds
before the average catches up. The script sets the PL1 time window to 20 s,
matching the lowest value Windows / Lenovo Legion Toolkit exposes (LLT's default
is 28 s). This smooths bursts without clamping almost immediately, as a 1 s
window can (per-second boost/clamp frame-time spikes), while still enforcing
PL1 on sustained loads. Performance and balanced keep a PL2 burst; power-saver
uses PL2 = PL1 so it has none.

## CPU vs GPU power sharing

The 15IAX9E has a 135 W adapter and the EC splits an **~80 W budget between
CPU and GPU** in performance mode. Measured on AC with OpenCL burn on the
RTX 3050 6GB plus all-core CPU load: performance runs CPU ~34 W + GPU 46 W
(1552 MHz), 80 W total; GPU alone reaches 52 W (1672 MHz); power-saver caps
the GPU at 990 MHz.

Key points:

- The **platform profile** is the real gaming lever, not PL1: performance
  gives the GPU ~5 W more than balanced, and power-saver hard-caps the GPU
  clock. Use performance when gaming.
- The GPU ceiling is 61 W enforced / 65 W rated; the CPU+GPU budget bounds it
  before the TGP does.
- The adapter is not saturated (battery stayed `Not charging` under the
  combined stress test).
- Balanced (35 W sustained, 45 W short burst) and power-saver (strict 15 W)
  also bind under combined CPU + GPU load; don't game on those profiles.

## Install

From the repository directory:

```bash
./install.sh
```

It will ask for your password (it re-runs itself with sudo), install two
scripts to `/usr/local/bin`, install the systemd service, and start it.

## Check

```bash
systemctl status cpu-unlock.service
base=/sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0
cat "$base/constraint_0_power_limit_uw" "$base/constraint_1_power_limit_uw"
# on AC: 45000000/70000000 performance, 35000000/45000000 balanced,
#        15000000/15000000 power-saver
# on battery: 30000000/40000000 performance, 30000000/35000000 balanced,
#             15000000/15000000 power-saver
cat "$base/constraint_0_time_window_us"
# time window: 20000000 requested (20 s; kernel reads back ~19999216 us)
```

## Change the values

Edit the numbers in `cpu-unlock.sh`, then re-run `./install.sh`. The watcher
runs the *installed* copy in `/usr/local/bin`, so editing the repo alone does
not take effect.

## How often it re-applies

`cpu-unlock-watch.sh` listens for `power-profiles-daemon`'s D-Bus
`PropertiesChanged` signal and applies immediately when the active profile
changes. It also re-asserts the limits every **15 s** as a safety net for EC
resets, AC changes and resume (override with `CPU_UNLOCK_INTERVAL`, e.g. via
`systemctl edit cpu-unlock.service` and adding
`Environment=CPU_UNLOCK_INTERVAL=30` under `[Service]`). Writes are skipped
when the value is already correct.

The active profile is read with `busctl` rather than `powerprofilesctl` (a
Python script that costs ~100 ms per call); steady-state overhead is negligible.

## Thermals

`thermald` is intentionally not installed so it cannot undo the unlock. Watch
the package temperature while stressing:

```bash
turbostat --show PkgWatt,PkgTmp,BusMHz --interval 2
```

(`turbostat` is not installed by default on this laptop; it comes from your
distro's `linux-tools` package.)

The measured worst case (CPU + GPU stress, performance profile) is 80 W
combined at 72–81 °C, with the fan curve keeping it stable. If `PkgTmp` sits
near ~95 °C, lower `PL1_UW` in `cpu-unlock.sh` first. Balanced AC can go down
to 30 W (or 25 W for maximum quiet) if needed; don't push power-saver much
below 15 W because idle package power is already ~10.5 W.

`power-profiles-daemon`/RAPL only controls CPU package power; total adapter draw
stays under the 135 W adapter because the EC enforces its own CPU + GPU budget
(~80 W in performance). `sensors` reports both NVMe drives (idle ~49–51 °C,
high 82.8 °C, crit 84.8 °C); this laptop does not expose a PCH temperature
sensor, so lower sustained CPU caps, balanced's bounded burst and power-saver's
strict PL2 are also what protect the surrounding PCH/SSD thermals.

## Uninstall

From the repository directory:

```bash
./uninstall.sh
```

Uninstall restores the generic limits to 45 W / 70 W until the next reboot
(the 20 s PL1 window also remains until reboot), when the firmware's own
settings return.

## Files

- `cpu-unlock.sh`        — computes and writes the limits once
- `cpu-unlock-watch.sh`  — reacts to profile changes, safety-reapplies every 15 s
- `cpu-unlock.service`   — systemd unit that runs the watcher
- `install.sh`           — installs and enables everything
- `uninstall.sh`         — removes everything
