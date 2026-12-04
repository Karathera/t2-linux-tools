# t2-fan

`t2-fan` decides who controls the fans on a T2 Mac running Linux. At every boot it checks
which SMC driver the kernel bound, then either leaves the fans to Apple's own SMC curve
or runs a custom fan curve. The custom curve is fail-safe: the fans start in automatic
mode, and the curve only overrides it while its service is alive. If the service exits,
crashes, is killed or hangs, the fans go straight back to the SMC.

```bash
sudo ./t2-fan add --mode smc      # Apple's SMC controls the fans (default)
sudo ./t2-fan add --mode curve    # follow the curve in /etc/t2fand.conf
sudo ./t2-fan remove              # undo everything add did
./t2-fan status                   # read-only report (no root needed)
```

> [!WARNING]
> **Not yet tested on real fans.** The fail-safe was tested against simulated fan files,
> not the real SMC. Switching a fan back to automatic by writing `0` to `fanN_target`
> is based on reading the T2 kernel patch, and the module you have installed may differ.
> Before trusting `curve` mode, check it once by hand (see
> [Checking curve mode on your Mac](#checking-curve-mode-on-your-mac)).

## What it supports

| Area | Supported |
|---|---|
| **Hardware** | Intel Macs with the Apple T2 chip (PCI `106b:1801`). Use `--force` to skip the check |
| **SMC drivers** | `macsmc` (linux-cachyos 7.3+, T2 patches) and `applesmc` (older kernels) |
| **Choosing a driver** | Detected at every boot from `/sys`, not from the kernel version |
| **Modes** | `smc`: Apple's built-in curve, nothing runs. `curve`: custom curve, `t2-fan` on macsmc and `t2fanrd` on applesmc |
| **Curve settings** | Read from t2fanrd's `/etc/t2fand.conf` (`[Fan1]`, `[Fan2]`: `low_temp`, `high_temp`, `speed_curve`, `always_full_speed`), so both drivers use one curve. Defaults are 55–75 °C, linear, also for any key a section leaves out |
| **Init system** | systemd (uses `Type=notify` and a watchdog) |

### What `add` changes

| Path | Purpose |
|---|---|
| `/usr/local/bin/t2-fan` | Copy of the script that the service runs |
| `/etc/t2-fan.conf` | `MODE=smc` or `curve`, and `INTERVAL` (seconds between updates, 1–10) |
| `/etc/systemd/system/t2-fan.service` | The service. It `Conflicts=` with `t2fanrd.service` |
| `/etc/modprobe.d/t2-fan.conf` | `curve` mode only: `options macsmc_hwmon fan_control=1` |
| `/var/lib/t2-fan/` | Whether `t2fanrd.service` was enabled, so `remove` can restore it |

`add` also disables `t2fanrd.service`, because `t2-fan` starts `t2fanrd` itself on kernels
where it works. Every file above carries a `# managed-by: t2-fan` marker. The script
won't overwrite or delete a file at those paths unless the marker is there.

> [!NOTE]
> On macsmc kernels, `fan_control=1` is a kernel "unsafe" option. Setting it **taints the
> kernel**, which bug reports will show. `status` reports this. `smc` mode never sets it.

## How it works

Every box has both a **shape** and a **color** (Okabe–Ito palette), so the diagrams still
read without color.

| Shape | Color | Meaning |
|---|---|---|
| Rounded pill | Blue `#0072B2` | Start or end state |
| Diamond | Orange `#E69F00` | Check or decision |
| Rectangle | Sky blue `#56B4E9` | Step inside `t2-fan` |
| Double-sided box | Reddish purple `#CC79A7` | External program or systemd |
| Cylinder | Bluish green `#009E73` | File in `/sys` or `/etc` |
| Hexagon | Vermillion `#D55E00` | Failure, which always leads back to automatic |

Solid arrows are calls or the next step. Dotted arrows are reads and writes.

### Every boot: who controls the fans

```mermaid
flowchart TD
    B(["boot"]):::state --> SD[["systemd starts<br/>t2-fan.service"]]:::ext
    SD --> RUN["t2-fan run"]:::fn
    RUN -. "reads MODE" .-> CF[("/etc/t2-fan.conf")]:::file
    RUN --> W["wait up to 30 s<br/>for an SMC driver"]:::fn
    W --> DRV{"which driver<br/>bound the SMC?"}:::check
    DRV -- "none" --> AUTO(["SMC automatic"]):::state
    DRV -- "applesmc" --> M1{"MODE?"}:::check
    DRV -- "macsmc" --> M2{"MODE?"}:::check
    M1 -- "smc" --> AUTO
    M2 -- "smc" --> AUTO
    M1 -- "curve" --> T2[["exec t2fanrd"]]:::ext
    M2 -- "curve" --> LOOP["curve loop"]:::fn
    T2 -. "reads curve" .-> TC[("/etc/t2fand.conf")]:::file
    LOOP -. "reads curve" .-> TC

    classDef state fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

### The curve loop and its fail-safe (macsmc)

```mermaid
flowchart TD
    S(["fans in SMC automatic"]):::state --> P["set fan_control=Y<br/>if it is off"]:::fn
    P -. "writes" .-> PF[("/sys/module/macsmc_hwmon/<br/>parameters/fan_control")]:::file
    P --> T["read CPU package temp"]:::fn
    T -. "reads" .-> CT[("coretemp<br/>Package id 0")]:::file
    T --> C["curve_speed()<br/>clamped to fan min..max"]:::fn
    C --> WR["write each fanN_target"]:::fn
    WR -. "writes RPM" .-> FT[("macsmc hwmon<br/>fanN_target")]:::file
    WR --> PING[["systemd-notify WATCHDOG=1"]]:::ext
    PING --> SL["sleep INTERVAL"]:::fn
    SL --> T

    T -- "sensor unreadable" --> E1{{"exit 1"}}:::err
    WR -- "write refused" --> E1
    PING -. "no ping for 5 × INTERVAL" .-> E2{{"watchdog kills it"}}:::err
    K{{"crash, SIGKILL<br/>or systemctl stop"}}:::err

    E1 --> R
    E2 --> R
    K --> R
    R[["ExecStopPost:<br/>t2-fan restore-auto"]]:::ext --> Z["write 0 to every<br/>fanN_target"]:::fn
    Z -. "writes 0" .-> FT
    Z --> BACK(["fans back in<br/>SMC automatic"]):::state

    classDef state fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

**Why the fans can't be left running too low**

- **They start in automatic.** Only a write to `fanN_target` puts a fan in manual mode,
  and only the curve loop does that.
- **The curve's floor is the fan's own minimum.** Below `low_temp` the target is
  `fanN_min` (1250 / 1350 RPM on a MacBookPro16,2). That's faster than the SMC at idle:
  measured on that Mac, the SMC stops both fans (0 RPM, target 0) when the CPU is
  cool. The driver also rejects values outside `min..max`.
- **Every way out hands control back.** The loop's own `EXIT` trap writes `0`, and so
  does systemd's `ExecStopPost`. `ExecStopPost` runs after a normal stop, a crash, a
  `SIGKILL` and a watchdog kill.
- **A hang is caught.** If the loop stops sending watchdog pings for 5 × `INTERVAL`
  seconds, systemd kills it, and `ExecStopPost` runs.
- **Target is re-written every pass,** so manual mode is re-applied after a resume.
- **Last line of defence (not part of this script):** the CPU throttles itself, and
  finally shuts down, when it overheats, whatever the fans are doing.

What it does not cover: if systemd itself stops working or the whole system freezes,
nothing runs `restore-auto`. A fan in manual mode keeps its last target until a reboot.
The CPU's own thermal protection still applies.

### Throwaway tests that were run

These ran as a normal user, against a fake `/sys` (`T2FAN_SYS`), under real systemd user
units with the same `Type=notify`, watchdog and `ExecStopPost` as the real service:

| Case | Result |
|---|---|
| 63 °C, 55–75 °C linear, fans 1250–6336 RPM | target 3284 RPM ✓ |
| 80 °C | target 6336 RPM (max) ✓ |
| 40 °C | target 1250 RPM (min, never lower) ✓ |
| `SIGKILL` | targets reset to 0 (automatic) ✓ |
| Hung loop (`SIGSTOP`) | watchdog fired after 5 s, targets reset to 0 ✓ |
| Temperature sensor disappears | exit 1, targets reset to 0 ✓ |
| `systemctl stop` | targets reset to 0 ✓ |
| `MODE=smc` | no writes, service exits successfully ✓ |

Not run: `add` and `remove` as root, and anything on the real SMC.

`tests/run.sh t2-fan` repeats most of these on a fake `/sys`, without systemd: the curve
math, both config files, driver detection, handing fans back on every way out of the
loop, and `add`/`remove` with their files in a temporary folder. The `SIGKILL`,
`SIGSTOP` and watchdog cases above need real systemd, so they aren't part of it.

## Checking curve mode on your Mac

After `sudo ./t2-fan add --mode curve`:

1. Run `./t2-fan status`. `t2-fan.service` should be `enabled, active`, and each fan's
   `target` should follow the CPU temperature, never below the fan's `min`.
2. Listen, or watch the `now` column. The fans should match the target within a few
   seconds.
3. Run `sudo systemctl stop t2-fan`. Then run `./t2-fan status` again. The SMC should
   take over: when the CPU is cool it stops the fans (`now` and `target` 0), and under
   load it raises `target` itself within a few seconds.

If step 3 doesn't return the fans to normal, run `sudo ./t2-fan remove`. If they still
don't recover, reboot.

## Uninstalling

`sudo ./t2-fan remove` stops the service (which hands the fans back to the SMC) and
deletes every file listed above. It re-enables `t2fanrd.service` if it was enabled
before `add`. `fan_control` stays on until the next reboot, so the kernel stays tainted
until then.
