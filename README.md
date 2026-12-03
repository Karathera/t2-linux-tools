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
on your system. Apple's `*apple,*` firmware has no redistribution license, so don't add
it to this repo.
