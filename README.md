# t2-linux-tools

Two separate bash utilities for Arch-based Linux on Intel Macs with Apple's T2 chip:

- **[`t2-bcm-hook`](#t2-bcm-hook)** puts Apple's Wi‑Fi/Bluetooth firmware into the boot
  image, and can fetch that firmware from Apple if macOS is gone.
- **[`t2-fan`](#t2-fan)** decides who controls the fans: Apple's SMC, or a fail-safe
  custom curve.

They don't depend on each other, so use either one or both. Each has `add`, `remove` and
a read-only `status`, and only touches files it created.

```bash
git clone --recurse-submodules https://github.com/Karathera/t2-linux-tools
cd t2-linux-tools
```

Both need:

- **Macs:** Intel Macs with a T2 chip. Built on a MacBookPro16,2.
- **Systems:** Arch Linux and Arch-based distributions with systemd. Developed on
  CachyOS with `linux-cachyos` 7.3.
- **Shells:** run them from bash, zsh or fish.

In the diagrams below, solid arrows are calls and dotted arrows are files written or
read. Rounded boxes are what you run, double-edged boxes are system tools, cylinders are
files, diamonds are decisions, and square boxes are what happens at boot and after.

## t2-bcm-hook

**Wi‑Fi and Bluetooth firmware in the boot image.** Adds an mkinitcpio hook that copies
Apple's Broadcom firmware into the initramfs, then rebuilds it. The firmware only
matters there if the drivers load from the initramfs too; `--with-modules` adds them.
[Full docs](docs/t2-bcm-hook.md)

```bash
sudo ./t2-bcm-hook add --with-modules   # add --source recovery if it asks
./t2-bcm-hook status                    # no root needed
sudo ./t2-bcm-hook remove
```

### What it supports

- **Initramfs:** mkinitcpio 36 or newer, every preset. Not dracut or booster.
- **Chips:** Wi‑Fi BCM4355, 4364, 4377, 4378, 4387; Bluetooth BCM4377, 4378, 4387, 4388.
  It detects this Mac's chips. When it can tell this Mac's Wi‑Fi board, it adds only
  that board's files (`--all-boards` for all).
- **Status:** in use on a real T2 MacBook Pro (BCM4364).

### How it works

```mermaid
flowchart TD
    BCM(["t2-bcm-hook add"]):::cmd -- "if missing" --> PAC[["pacman: install<br/>apple-bcm-firmware"]]:::ext
    PAC -. "writes" .-> FW[("/usr/lib/firmware/brcm")]:::file
    BCM -. "writes" .-> H[("mkinitcpio hook<br/>+ drop-in config")]:::file
    BCM --> MK[["mkinitcpio -P"]]:::ext
    MK -. "reads" .-> H
    MK -. "copies firmware from" .-> FW
    MK -. "writes" .-> IMG[("/boot/initramfs-*.img")]:::file
    IMG --> EARLY["boot: firmware is<br/>in the initramfs"]:::boot

    classDef cmd  fill:#0072B2,stroke:#000,color:#fff
    classDef ext  fill:#CC79A7,stroke:#000,color:#000
    classDef file fill:#009E73,stroke:#000,color:#000
    classDef boot fill:#56B4E9,stroke:#000,color:#000
```

### Firmware

This repo contains no Apple firmware, and it shouldn't: Apple's firmware has no license
to redistribute it. `t2-bcm-hook` uses the `apple-bcm-firmware` package. If that's
missing, it can get it in three ways:

- **From a repository:** plain `add` installs it from a configured repository that has
  it (such as `arch-mact2`). If none does, it stops and suggests `--source recovery`.
- **From Apple:** `--source recovery` downloads a macOS Recovery image, checks Apple's
  signature, and builds the package on your machine. This works even with macOS
  deleted, and `--image` takes an image downloaded on another computer. See
  [No macOS left](docs/t2-bcm-hook.md#no-macos-left-firmware-from-apples-recovery-image).
- **From the submodule's PKGBUILD:** only with `--source submodule`. Its downloads
  currently return 404. See
  [Building from the submodule](docs/t2-bcm-hook.md#building-from-the-submodule).

[docs/chwd-bug-report-drafts.md](docs/chwd-bug-report-drafts.md) holds draft bug
reports for CachyOS's hardware tool, whose old T2 module names break `mkinitcpio -P` on
kernel 7.3. `t2-bcm-hook` checks for that before it rebuilds.

## t2-fan

**Who controls the fans.** At every boot it looks at which SMC driver the kernel bound,
then either leaves the fans to Apple's SMC (`smc`, the default) or runs a custom curve
(`curve`). If the curve stops or crashes, or `t2-fan`'s own curve loop hangs, the fans
go back to the SMC.
[Full docs](docs/t2-fan.md)

```bash
sudo ./t2-fan add --mode smc     # or --mode curve
./t2-fan status                  # no root needed
sudo ./t2-fan remove
```

### What it supports

- **SMC drivers:** `macsmc` (`linux-cachyos` 7.3+), where `t2-fan` runs the curve
  itself, and `applesmc` (older kernels), where it starts `t2fanrd` for the curve.
- **Curve:** read from t2fanrd's `/etc/t2fand.conf`, so both drivers follow one curve.
  On `macsmc` the fans speed up at once and slow down by at most `RAMP_DOWN` RPM per
  second (default 50).
- **Init system:** systemd, with a watchdog that catches a hung curve loop.
- **Status:** in use on the same Mac, in `smc` mode day to day. `curve` mode, the
  hand-back to the SMC and a suspend were tested on its real fans. The `RAMP_DOWN`
  limit hasn't been run on real fans yet.

### How it works

```mermaid
flowchart TD
    FAN(["t2-fan add"]):::cmd -. "writes" .-> FC[("/etc/t2-fan.conf")]:::file
    FAN -. "writes" .-> UB[("t2-fan.service +<br/>/usr/local/bin/t2-fan")]:::file
    FAN --> SC[["systemctl enable,<br/>restart"]]:::ext
    SC --> RUN["boot: systemd runs<br/>t2-fan run"]:::boot
    RUN -. "reads MODE" .-> FC
    RUN --> D{"MODE, and which<br/>SMC driver?"}:::check
    D -- "smc, no driver,<br/>or no t2fanrd" --> SMC["fans: the SMC's<br/>own curve"]:::boot
    D -- "curve + applesmc" --> T2[["t2fanrd"]]:::ext
    D -- "curve + macsmc" --> LOOP["curve loop writes<br/>each fanN_target"]:::boot
    T2 -. "reads curve" .-> TC[("/etc/t2fand.conf")]:::file
    LOOP -. "reads curve" .-> TC
    LOOP -- "stop, crash<br/>or hang" --> R[["systemd: t2-fan<br/>restore-auto"]]:::ext
    T2 -- "stop or crash" --> R
    R --> SMC

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef boot  fill:#56B4E9,stroke:#000,color:#000
    classDef check fill:#E69F00,stroke:#000,color:#000
```

## Tests

```bash
tests/run.sh           # both utilities
tests/run.sh t2-fan    # one of them
```

They need no root and no network, and never touch `/etc`, `/boot` or your fans:
`pacman`, `sudo`, `makepkg`, `systemctl`, the kernel log and the ACPI tables are
replaced by stubs.

- **`t2-bcm-hook`:** some tests use what your system has, and are skipped when it's
  missing: real `mkinitcpio` builds need Apple firmware in `/usr/lib/firmware/brcm`;
  the Recovery image tests need one saved by `macrecovery.py` in
  `~/.cache/t2-linux-tools/recovery/sonoma` (or set `T2_TEST_IMAGE` to its folder);
  `--source submodule` needs the submodule checked out.
- **`t2-fan`:** runs against a fake `/sys`, with its files moved into a temporary
  folder. It can't show that real fans follow the curve; see
  [Checking curve mode on your Mac](docs/t2-fan.md#checking-curve-mode-on-your-mac).

## License

MIT, see [LICENSE](LICENSE). It covers the code written for this repo. The pinned
third-party code in [vendor/](vendor/README.md) keeps its own licenses (BSD-3-Clause
and MIT), and the `modules/apple-bcm-firmware` submodule is a separate project.
