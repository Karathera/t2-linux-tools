# t2-linux-tools

Two separate bash utilities for Arch-based Linux on Intel Macs with Apple's T2 chip:

- **[`t2-bcm-hook`](#t2-bcm-hook)** puts Apple's Wi‑Fi/Bluetooth firmware into the boot
  image. It can fetch that firmware from Apple if macOS is gone, or package macOS's own
  copy if it isn't.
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
Labelled frames group steps by when they happen.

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
- **Status:** in use on a real T2 MacBook Pro (BCM4364). See
  [Tested on real hardware](#tested-on-real-hardware).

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
missing, it can get it in four ways:

- **From a repository:** plain `add` installs it from a configured repository that has
  it (such as `arch-mact2`). If none does, it stops and suggests `--source recovery`.
- **From Apple:** `--source recovery` downloads a macOS Recovery image, checks Apple's
  signature, and builds the package on your machine. This works even with macOS
  deleted, and `--image` takes an image downloaded on another computer. See
  [No macOS left](docs/t2-bcm-hook.md#no-macos-left-firmware-from-apples-recovery-image).
- **From macOS's own copy:** on a Mac that still has macOS, run t2linux's
  [firmware.sh](https://wiki.t2linux.org/tools/firmware.sh) on macOS and choose
  `copy_to_efi`; then `--source efi` builds the package from the copy it leaves on the
  EFI partition. See
  [macOS still installed](docs/t2-bcm-hook.md#macos-still-installed-firmware-from-its-efi-copy).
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
  limit hasn't been run on real fans yet. See
  [Tested on real hardware](#tested-on-real-hardware).

### How it works

```mermaid
flowchart TD
    subgraph INSTALL["install, once"]
        ADD(["t2-fan add"]):::cmd
        ADD -. "writes" .-> CONF[("/etc/t2-fan.conf<br/>MODE=smc or curve")]:::file
        ADD -. "writes" .-> UNIT[("t2-fan.service +<br/>/usr/local/bin/t2-fan")]:::file
        ADD --> SC[["systemctl enable,<br/>restart"]]:::ext
    end
    subgraph BOOT["every boot"]
        RUN["systemd starts<br/>t2-fan run"]:::boot --> D{"MODE and<br/>SMC driver?"}:::check
        D -- "smc, no driver<br/>or no t2fanrd" --> SMC["the SMC runs<br/>the fans"]:::boot
        D -- "curve +<br/>applesmc" --> T2[["t2fanrd follows<br/>/etc/t2fand.conf"]]:::ext
        D -- "curve +<br/>macsmc" --> LOOP["curve loop: /etc/t2fand.conf<br/>→ each fanN_target"]:::boot
    end
    subgraph SAFE["fail-safe"]
        R[["systemd runs<br/>t2-fan restore-auto"]]:::ext --> BACK["the SMC runs<br/>the fans"]:::boot
    end
    SC --> RUN
    CONF -. "reads MODE" .-> D
    T2 -- "stop or crash" --> R
    LOOP -- "stop, crash<br/>or hang" --> R

    style INSTALL fill:none,stroke:#888
    style BOOT fill:none,stroke:#888
    style SAFE fill:none,stroke:#888

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef boot  fill:#56B4E9,stroke:#000,color:#000
    classDef check fill:#E69F00,stroke:#000,color:#000
```

## Tested on real hardware

Both utilities were tested on one Mac, on 2026-12-03. macOS had been deleted from it.

### The Mac

- **Model:** MacBookPro16,2 (13-inch, 2020, four Thunderbolt 3 ports).
- **CPU:** Intel Core i5-1038NG7, 4 cores / 8 threads. 16 GB RAM.
- **Mac firmware:** 2103.160.2.0.0; T2 (iBridge) 23.16.16068.0.0.
- **Wi‑Fi:** Broadcom BCM4364 (PCI `14e4:4464`), stepping b3, board `trinidad`.
  Firmware 9.30.503.0.32.5.92.
- **Bluetooth:** BCM4364B3 over UART. `t2-bcm-hook` doesn't handle it (see below).
- **Fans:** two; 1250–6336 and 1350–6864 RPM.

### The software

- **System:** CachyOS (rolling), XFCE on X11, rEFInd.
- **Kernels:** `linux-cachyos` 7.3.7-2, plus `linux-cachyos-lts` and
  `linux-cachyos-hardened-lto`. SMC driver: `macsmc_hwmon`.
- **Tools:** mkinitcpio 42.2, systemd 262.2, bash 5.3.20, Python 3.14, 7-Zip 26.06.
- **Packages:** `apple-bcm-firmware` 14.0-1 (macOS Big Sur files, from a third-party
  mirror); `t2fanrd` r12, installed but disabled.

### t2-bcm-hook results

| Test | Result |
|---|---|
| `add --with-modules` | found the board from the kernel log and ACPI; saved `brcmfmac4364b3-pcie.apple,trinidad` ✓ |
| Rebuild | all three kernels' images got this Mac's 5 Apple files (108 for every board) and the Wi‑Fi driver ✓ |
| Boot from that image | init at 0.35 s, driver at 0.87 s, firmware running at 1.80 s; Wi‑Fi up ✓ |
| `--source recovery` | Sonoma 14.6.1 image (753 MiB) from Apple; Apple's signature and every chunk checked; package built with 128 files ✓ |
| Damaged image | a changed image byte, a changed signature byte and a cut-short image were each refused ✓ |

Not tested:

- **Installing the Recovery-built package on this Mac.** It was built as a normal user;
  the `pacman` steps were simulated. This Mac still runs the Big Sur package.
- **Whether the driver loads before the root filesystem is mounted.** The log shows
  when the driver loaded, but not when the root switch happened.
- **`--source efi` on a Mac with macOS.** This Mac has none; it was tested with the
  Recovery image's firmware packed the way firmware.sh's `copy_to_efi` packs macOS's.
- **Bluetooth firmware.** This Mac's Bluetooth asks for `brcm/BCM.hcd`, which
  `apple-bcm-firmware` doesn't have; the controller still comes up without it.

### t2-fan results

With `--mode curve` and t2fanrd's default curve (55–75 °C, linear), logged every 0.5 s.
Details in [docs/t2-fan.md](docs/t2-fan.md#tested-on-real-fans).

| Test | Result |
|---|---|
| Idle, 54–61 °C | fans reach the curve's targets in 1–2 s ✓ |
| Full load, 8 threads | both fans at max within 4 s; the CPU still hits its 100 °C limit ✓ |
| `systemctl stop t2-fan` | the SMC has the fans again within 1 s ✓ |
| Load after the stop | the SMC raises the fans itself, about 40 RPM/s ✓ |
| `systemctl kill -s KILL` | fans back to the SMC within 1 s; curve back after 5 s ✓ |
| Suspend (about 13 s) | fans stop for about 5 s after wake, then the curve has control ✓ |
| `add --mode smc` | the SMC stops the fans when cool and starts them under load ✓ |

Not tested: `RAMP_DOWN` (added after this test), `remove`, and longer suspends.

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
