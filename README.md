# t2-linux-tools

Bash scripts that make Arch-based Linux run better on Intel Macs with Apple's T2 chip.
Each one has `add`, `remove` and a read-only `status`, and only touches files it created.

- **[`t2-bcm-hook`](t2-bcm-hook)** puts Apple's Wi‑Fi/Bluetooth firmware into the boot
  image, and can fetch that firmware from Apple if macOS is gone.
  [Docs](docs/t2-bcm-hook.md)
- **[`t2-fan`](t2-fan)** lets either Apple's SMC or a fail-safe custom curve control the
  fans. [Docs](docs/t2-fan.md)

```bash
git clone --recurse-submodules https://github.com/Karathera/t2-linux-tools
cd t2-linux-tools
sudo ./t2-bcm-hook add --with-modules   # add --source recovery if it asks
sudo ./t2-fan add --mode smc
./t2-bcm-hook status
./t2-fan status
```

## What it supports

- **Macs:** Intel Macs with a T2 chip. Built on a MacBookPro16,2 (BCM4364 Wi‑Fi).
- **Systems:** Arch Linux and Arch-based distributions, with systemd and mkinitcpio 36
  or newer. Developed on CachyOS with `linux-cachyos` 7.3.
- **Shells:** run them from bash, zsh or fish.

Testing status:
- `t2-bcm-hook` is in use on a real T2 MacBook Pro.
- `t2-fan` is in use on the same Mac. `curve` mode, its hand-back to the SMC and a
  suspend were tested on its real fans; `smc` mode is what it runs day to day.

## How it works

Solid arrows are calls, dotted arrows are files written or read. Rounded boxes are what
you run, double-edged boxes are system tools, cylinders are files, and square boxes are
what happens at boot.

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

    FAN(["t2-fan add"]):::cmd -. "writes" .-> FC[("/etc/t2-fan.conf")]:::file
    FAN -. "writes" .-> UB[("t2-fan.service +<br/>/usr/local/bin/t2-fan")]:::file
    FAN --> SC[["systemctl enable,<br/>restart"]]:::ext
    SC --> SVC["boot: systemd runs<br/>t2-fan run, which<br/>picks SMC or curve"]:::boot
    SVC -. "reads" .-> UB
    SVC -. "reads MODE" .-> FC

    classDef cmd  fill:#0072B2,stroke:#000,color:#fff
    classDef ext  fill:#CC79A7,stroke:#000,color:#000
    classDef file fill:#009E73,stroke:#000,color:#000
    classDef boot fill:#56B4E9,stroke:#000,color:#000
```

## Firmware

This repo contains no Apple firmware, and it shouldn't: Apple's firmware has no license
to redistribute it. `t2-bcm-hook` uses the `apple-bcm-firmware` package. If that's
missing, it can get it in three ways:

- **From a repository:** plain `add` installs it from a configured repository that has
  it (such as `arch-mact2`). If none does, it stops and suggests `--source recovery`.
- **From Apple:** `--source recovery` downloads a macOS Recovery image, checks Apple's
  signature, and builds the package on your machine. This works even with macOS
  deleted, and `--image` takes an image downloaded on another computer. See [No macOS left](docs/t2-bcm-hook.md#no-macos-left-firmware-from-apples-recovery-image).
- **From the submodule's PKGBUILD:** only with `--source submodule`. Its downloads
  currently return 404. See
  [Building from the submodule](docs/t2-bcm-hook.md#building-from-the-submodule).

## Tests

```bash
tests/run.sh
```

It needs no root and no network, and never touches `/etc`, `/boot` or your fans:
`pacman`, `sudo`, `makepkg`, `systemctl`, the kernel log and the ACPI tables are
replaced by stubs, and `t2-fan` runs against a fake `/sys` with its files moved into a
temporary folder. `tests/run.sh t2-fan` runs one file. Some `t2-bcm-hook` tests use what
your system has, and are skipped when it's missing:

- **Real `mkinitcpio` builds:** need Apple firmware in `/usr/lib/firmware/brcm`.
- **Real Recovery image:** needs one saved by `macrecovery.py` in
  `~/.cache/t2-linux-tools/recovery/sonoma`, or set `T2_TEST_IMAGE` to its folder.
- **`--source submodule`:** needs the submodule checked out.

The tests can't show that real fans follow the curve; see
[Checking curve mode on your Mac](docs/t2-fan.md#checking-curve-mode-on-your-mac).

## License

MIT, see [LICENSE](LICENSE). It covers the code written for this repo. The pinned
third-party code in [vendor/](vendor/README.md) keeps its own licenses (BSD-3-Clause
and MIT), and the `modules/apple-bcm-firmware` submodule is a separate project.

[docs/chwd-bug-report-drafts.md](docs/chwd-bug-report-drafts.md) holds draft bug
reports for CachyOS's hardware tool about the T2 driver rename in kernel 7.3.
