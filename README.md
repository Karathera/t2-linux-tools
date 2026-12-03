# t2-linux-tools

Small, reversible bash scripts for running Arch-based Linux (built and tested on CachyOS)
on Intel Macs with Apple's T2 chip. Each script has an `add` / `remove` pair and a
read-only `status` command. Each one only creates, changes or deletes files it marked as
its own, and says what it changed.

| Script | What it does | Docs |
|---|---|---|
| [`t2-bcm-hook`](t2-bcm-hook) | Puts Apple's Broadcom Wi‑Fi/Bluetooth firmware (and optionally its drivers) into the initramfs, through an mkinitcpio build hook | [docs/t2-bcm-hook.md](docs/t2-bcm-hook.md) |
| [`t2-fan`](t2-fan) | Chooses, at every boot, between Apple's SMC fan curve and a fail-safe custom curve, depending on which SMC driver the kernel bound | [docs/t2-fan.md](docs/t2-fan.md) |

## What it supports

| Area | Supported |
|---|---|
| **Hardware** | Intel Macs with the T2 chip (PCI `106b:1801`). Built on a MacBookPro16,2 with a BCM4364 |
| **Distribution** | Arch Linux and Arch-based systems; developed on CachyOS with `linux-cachyos` 7.3 |
| **Boot image** | mkinitcpio 36 or newer, using drop-ins in `/etc/mkinitcpio.conf.d/` (`t2-bcm-hook`) |
| **Init system** | systemd (`t2-fan`) |
| **Shells** | Scripts are bash (`#!/usr/bin/env bash`) and run the same from fish, zsh or bash |

Status of testing:
- `t2-bcm-hook`: in use on a real T2 MacBook Pro.
- `t2-fan`: tested only against simulated fan files, not on real fans yet. See its docs
  before using `curve` mode.

[docs/chwd-bug-report-drafts.md](docs/chwd-bug-report-drafts.md) holds draft reports for
CachyOS's hardware tool (`chwd`) about the T2 driver rename in kernel 7.3.

## Reading the output

`status` commands and warnings show every state as a **symbol and a word**, with color
on top, so they still read without color:

| Symbol | Color | Words |
|---|---|---|
| ✓ | green `#5fffd7` (256-color 86) | `Y`, `enabled`, `active`, `present`, things in place |
| ✕ | red `#ff5f5f` (256-color 203) | `N`, `disabled`, `failed`, `not found`, `not installed`, errors |
| ! | yellow `#ffd700` (256-color 220) | `inactive`, `absent`, warnings |

- **Colorblind-safe:** the three colors stay clearly apart under simulated protanopia,
  deuteranopia and tritanopia (smallest CIE76 ΔE: 42).
- **Contrast:** at least 4.5:1 on a dark background (13.3, 5.6 and 11.9 on `#1e1e1e`).
  On a light background they fall below 4.5:1, so there the symbol and word carry the
  meaning.
- **When color is off:** for pipes, the systemd journal, `TERM=dumb`, and when `NO_COLOR` is set.
  `CLICOLOR_FORCE=1` turns it on anyway.
- **ASCII fallback:** without a UTF-8 locale, the symbols become `+`, `x` and `!`.

The color follows the word, not whether it's good for your setup. For example,
`fan_control: ✕ N` is red even though `N` is the correct value in `smc` mode.

## How the scripts fit into the system

Every box has both a **shape** and a **color** (Okabe–Ito palette):

| Shape | Color | Meaning |
|---|---|---|
| Rounded pill | Blue `#0072B2` | Script you run |
| Double-sided box | Reddish purple `#CC79A7` | System tool it calls |
| Cylinder | Bluish green `#009E73` | File it writes or reads |
| Rectangle | Sky blue `#56B4E9` | What runs at boot |

Solid arrows are calls. Dotted arrows are files being written or read.

```mermaid
flowchart LR
    BCM(["t2-bcm-hook add"]):::cmd -. "writes" .-> H[("/etc/initcpio/install/<br/>apple-bcm-firmware")]:::file
    BCM -. "writes" .-> HC[("/etc/mkinitcpio.conf.d/<br/>90-apple-bcm-firmware.conf")]:::file
    BCM --> MK[["mkinitcpio -P"]]:::ext
    MK -. "reads" .-> H
    MK -. "writes" .-> IMG[("/boot/initramfs-*.img")]:::file
    IMG --> EARLY["early boot: Wi‑Fi/BT<br/>firmware available"]:::boot

    FAN(["t2-fan add"]):::cmd -. "writes" .-> FC[("/etc/t2-fan.conf")]:::file
    FAN -. "writes" .-> U[("/etc/systemd/system/<br/>t2-fan.service")]:::file
    FAN --> SC[["systemctl enable,<br/>restart"]]:::ext
    SC --> SVC["every boot: t2-fan run<br/>picks SMC or curve"]:::boot
    SVC -. "reads" .-> FC

    classDef cmd  fill:#0072B2,stroke:#000,color:#fff
    classDef ext  fill:#CC79A7,stroke:#000,color:#000
    classDef file fill:#009E73,stroke:#000,color:#000
    classDef boot fill:#56B4E9,stroke:#000,color:#000
```

## Firmware licensing

This repo contains no firmware. `t2-bcm-hook` uses the `apple-bcm-firmware` files already
on your system. If they're missing, it can build them from the
`modules/apple-bcm-firmware` submodule, which is a PKGBUILD, not the firmware itself.
On a Mac with no macOS left, `--source recovery` downloads a macOS Recovery image from
Apple and builds the package on your machine (see
[No macOS left](docs/t2-bcm-hook.md#no-macos-left-firmware-from-apples-recovery-image)).
The code it runs for that is pinned in [vendor/](vendor/README.md). Apple's `*apple,*`
firmware has no redistribution license, so don't add it, or a package built from it,
to this repo.

Clone with `git clone --recurse-submodules` to get the submodule. Before relying on it,
read [Building from the submodule](docs/t2-bcm-hook.md#building-from-the-submodule): its
downloads currently return 404, and it doesn't verify what it downloads.

## License

MIT, see [LICENSE](LICENSE). It covers the code written for this repo.
The files in [vendor/](vendor/README.md) keep their own licenses (BSD-3-Clause and MIT),
and the `modules/apple-bcm-firmware` submodule is a separate project under its own license.
Apple's firmware is not part of this repo and is not covered (see Firmware licensing above).
