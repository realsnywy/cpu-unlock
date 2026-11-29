# CPU power-limit tuning (Lenovo LOQ 15IAX9E / i5-12450HX)

The firmware can ship a 25 W RAPL package limit, which pins the CPU near base
clock. This keeps RAPL in sync with the KDE power profile so the CPU can boost:

| Power profile | RAPL PL1 / PL2 |
|---------------|----------------|
| performance   | 45 W / 70 W    |
| balanced      | 45 W / 70 W    |
| power-saver   | 20 W / 35 W    |

On battery everything is clamped to 45 W / 70 W (the EC's own defaults).

KDE / power-profiles-daemon stays in charge of EPP and the platform profile.
This only writes the generic kernel `powercap` limits — no Lenovo WMI, no
firmware-attributes.

## Why 45 W

The CPU on this model is not power-limited, it is current-limited. The EC
advertises `ppt_cpu_cl = 35 A`; at the ~1.26 V the package runs under full
load that is about 44 W. Measured on AC with all threads busy:

| Profile | RAPL PL1 | Package power | Package temp |
|---------|----------|---------------|--------------|
| performance | 45 W | 43–44 W | 79–81 °C |
| balanced    | 45 W | 40–42 W | 78–81 °C |
| power-saver | 20 W | 19 W    | 65–70 °C |

45 W sits just above the current-limit ceiling and matches the EC's own
SPL/SPPT (`ppt_pl1_spl = 45`, `ppt_pl2_sppt = 70`, `ppt_pl1_tau = 28 s`).

PL2 is nearly cosmetic on this machine: the short-term time window is
`2440 µs`, so 70 W is only permitted for about 2.4 ms.

## CPU vs GPU power sharing

The 15IAX9E has a 135 W adapter and the EC splits an **~80 W budget between
CPU and GPU** in performance mode. Measured on AC with both fully loaded
(OpenCL burn on the RTX 3050 6GB + all-core CPU load):

| Scenario | CPU package | GPU | Combined |
|----------|-------------|-----|----------|
| GPU only | ~20–30 W | 52 W @ 1672 MHz | ~75–80 W |
| CPU + GPU, performance | 34 W | 46 W @ 1552 MHz | 80 W |
| CPU + GPU, balanced | 34 W | 40.5 W @ 1490 MHz | 74.5 W |
| CPU + GPU, power-saver | 34 W | 14 W @ 990 MHz | 49 W |

Consequences:

- Under sustained GPU load the EC hands the CPU about 34 W no matter what
  RAPL says, and gives the GPU 46 W — or 52 W once the CPU goes idle.
- The **platform profile** is the real gaming lever, not PL1: performance
  leaves the GPU ~5 W more than balanced, and power-saver hard-caps the GPU
  clock at 990 MHz. Use the performance profile when gaming.
- The GPU's own ceiling is 61 W enforced / 65 W rated; it reaches 52 W alone,
  so the CPU+GPU budget, not the TGP, is what bounds it in heavy scenes.
- The 135 W adapter is not saturated: the battery stayed at `Not charging`
  (no discharge) through the CPU+GPU stress test.
- In theory a CPU cap below the EC's ~34 W share would free a few watts for
  the GPU, but the EC already makes that split itself. Do not lower PL1 for
  gaming without measuring FPS first.

## Install

```bash
cd ~/cpu-unlock
./install.sh
```

It will ask for your password (it re-runs itself with sudo), install two
scripts to `/usr/local/bin`, install the systemd service, and start it.

## Check

```bash
systemctl status cpu-unlock.service
cat /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0/constraint_0_power_limit_uw
# on AC this should print 45000000
```

## Change the values

Edit the numbers in `cpu-unlock.sh`, then re-run `./install.sh`. The watcher
runs the *installed* copy in `/usr/local/bin`, so editing the repo alone does
not take effect.

## How often it re-applies

`cpu-unlock-watch.sh` re-asserts the limits every **15 s** (override with
`CPU_UNLOCK_INTERVAL`). Writes are skipped when the value is already correct,
so steady-state cost is one short process every 15 s. That is enough to catch
EC resets, profile switches, AC changes and resume without busy-polling.

## Thermals

`thermald` is intentionally left off so it cannot undo the unlock. Watch the
package temperature while stressing:

```bash
turbostat --show PkgWatt,PkgTmp,BusMHz --interval 2
```

The measured worst case (CPU + GPU stress, performance profile) is 80 W
combined at 72–81 °C, with the fan curve keeping it stable. If `PkgTmp` sits
near ~95 °C, lower `PL2_UW` in `cpu-unlock.sh` first.

## Uninstall

```bash
cd ~/cpu-unlock
./uninstall.sh
```

## Files

- `cpu-unlock.sh`        — computes and writes the limits once
- `cpu-unlock-watch.sh`  — re-applies every 15 s
- `cpu-unlock.service`   — systemd unit that runs the watcher
- `install.sh`           — installs and enables everything
- `uninstall.sh`         — removes everything
