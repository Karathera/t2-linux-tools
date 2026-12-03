# t2-bcm-hook

`t2-bcm-hook` adds or removes an **mkinitcpio build hook** that copies Apple's Broadcom
Wi‑Fi and Bluetooth firmware (from the `apple-bcm-firmware` package) into the initramfs
on T2 Macs running Arch Linux. It sets the hook up and takes it down cleanly. It never
edits `/etc/mkinitcpio.conf`. It only writes two files of its own, and it rebuilds your
initramfs images afterwards.

```bash
sudo ./t2-bcm-hook add       # install + enable the hook, rebuild initramfs
sudo ./t2-bcm-hook remove    # disable + delete the hook, rebuild initramfs
./t2-bcm-hook status         # show what is installed (no root needed)
```

> [!NOTE]
> Firmware in the initramfs only matters if the Wi‑Fi/Bluetooth driver loads from the
> initramfs too. Pass `--with-modules` for that. Otherwise the driver loads after the
> root filesystem is mounted and reads the firmware from disk anyway.

## What it supports

| Area | Supported |
|---|---|
| **Distribution** | Arch Linux and Arch-based systems (CachyOS, EndeavourOS, …) |
| **Initramfs generator** | mkinitcpio **36 or newer**, which reads `/etc/mkinitcpio.conf.d/` (dracut and booster aren't supported) |
| **Hardware** | Intel Macs with the Apple T2 chip (PCI `106b:1801`). Use `--force` to skip the check |
| **Wi‑Fi chips** | Every chip in `apple-bcm-firmware`: BCM4355, 4364, 4377, 4378, 4387 |
| **Bluetooth chips** | BCM4377, 4378, 4387, 4388 (`hci_bcm4377` driver) |
| **Kernels / presets** | Every mkinitcpio preset, rebuilt together with `mkinitcpio -P` (UKIs built by presets included) |
| **Package source** | If `apple-bcm-firmware` is missing, builds it from the `modules/apple-bcm-firmware` submodule's PKGBUILD when that's checked out, otherwise installs it from a configured repository (`arch-mact2`). See [Building from the submodule](#building-from-the-submodule) |
| **Broken `MODULES` entries** | Before rebuilding, checks every `MODULES` entry against every installed kernel and names the config file that lists any missing one. Suggests the new name for known renames (`apple-bce` → `t2bce_core` in kernel 7.3) |
| **Firmware updates** | Handled automatically: mkinitcpio's own pacman hook rebuilds whenever `usr/lib/firmware/*` changes |

### Options

| Command | Option | Effect |
|---|---|---|
| `add` | *(none)* | Detects your Broadcom chip with `lspci` and includes only its firmware (~2 MiB rather than ~20 MiB) |
| `add` | `--chip N` | Includes firmware for chip `N` (e.g. `4364`). Can be repeated |
| `add` | `--all` | Includes firmware for every chip |
| `add` | `--with-modules` | Also puts the Wi‑Fi driver (`brcmfmac`, `brcmfmac_wcc`) in the initramfs. Adds the Bluetooth driver `hci_bcm4377` only when a selected chip uses it (4377, 4378, 4387, 4388, or `--all`), because it also pulls in firmware for every one of those chips |
| `add` | `--force` | Continues even when no T2 controller is found |
| `add`, `remove` | `--no-rebuild` | Changes the files but doesn't run `mkinitcpio -P` |

### Files it owns

| Path | Purpose |
|---|---|
| `/etc/initcpio/install/apple-bcm-firmware` | The build hook (its `build()` function) |
| `/etc/mkinitcpio.conf.d/90-apple-bcm-firmware.conf` | Turns the hook on with `HOOKS+=(apple-bcm-firmware)` and holds `APPLE_BCM_CHIPS` / `APPLE_BCM_MODULES` |

Both files carry a `# managed-by: t2-bcm-hook` marker. The script won't overwrite or
delete a file at either path unless the marker is there.

## How it works

Every box has both a **shape** and a **color**, so the diagrams still read without
color. The colors come from the Okabe–Ito palette, which stays distinguishable with
the common forms of color blindness.

| Shape | Color | Meaning |
|---|---|---|
| Rounded pill | Blue `#0072B2` | Command you run |
| Diamond | Orange `#E69F00` | Check or decision |
| Rectangle | Sky blue `#56B4E9` | Function inside the script |
| Double-sided box | Reddish purple `#CC79A7` | External program the script calls |
| Cylinder | Bluish green `#009E73` | File written, read or deleted |
| Hexagon | Vermillion `#D55E00` | Stops with an error |

Solid arrows (`──▶`) are calls or the next step. Dotted arrows (`┄┄▶`) are files
being written, read or deleted.

### `add`

```mermaid
flowchart TD
    A(["sudo t2-bcm-hook add"]):::cmd --> R{"running as root?"}:::check
    R -- no --> E1{{"error: run as root"}}:::err
    R -- yes --> M{"mkinitcpio and<br/>mkinitcpio.conf.d exist?"}:::check
    M -- no --> E2{{"error: unsupported setup"}}:::err
    M -- yes --> T["is_t2()"]:::fn
    T --> T2{"T2 controller<br/>106b:1801 found?"}:::check
    T2 -- "no, without --force" --> E3{{"error: not a T2 Mac"}}:::err
    T2 -- "yes, or --force" --> P[["pacman -Q apple-bcm-firmware"]]:::ext
    P -- missing --> SM{"submodule PKGBUILD<br/>checked out?"}:::check
    SM -- "yes" --> MP[["makepkg as SUDO_USER<br/>in a temp copy"]]:::ext
    MP -- fails --> E6{{"error: makepkg failed"}}:::err
    MP -- ok --> PU[["pacman -U built package"]]:::ext
    PU --> C
    SM -- "no" --> PI[["pacman -S --needed apple-bcm-firmware"]]:::ext
    PI -- fails --> E4{{"error: add the arch-mact2 repo<br/>or init the submodule"}}:::err
    P -- installed --> C{"--all or --chip given?"}:::check
    PI -- ok --> C
    C -- no --> D["detect_chips()"]:::fn
    D --> L[["lspci -d 14e4:"]]:::ext
    L --> W
    C -- yes --> W["write_owned() ×2"]:::fn
    W -. "hook_body()" .-> F1[("/etc/initcpio/install/<br/>apple-bcm-firmware")]:::file
    W -. "conf_body()" .-> F2[("/etc/mkinitcpio.conf.d/<br/>90-apple-bcm-firmware.conf")]:::file
    W --> NR{"--no-rebuild?"}:::check
    NR -- yes --> DONE(["done: run mkinitcpio -P later"]):::cmd
    NR -- no --> RB["rebuild()"]:::fn
    RB --> CM["check_modules()"]:::fn
    CM -. "reads MODULES from" .-> CFG[("mkinitcpio.conf<br/>+ mkinitcpio.conf.d/*.conf")]:::file
    CM --> MOK{"every MODULES entry<br/>exists in every kernel?"}:::check
    MOK -- "no" --> WM{{"warning: names the kernel, module<br/>and config file, and the fix"}}:::err
    MOK -- "yes" --> MK[["mkinitcpio -P"]]:::ext
    WM --> MK
    MK --> OK{"succeeded?"}:::check
    OK -- "yes" --> FIN(["done"]):::cmd
    OK -- "no" --> E5{{"error: hook files are in place,<br/>fix the cause, run mkinitcpio -P"}}:::err

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff,stroke-width:1px
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

### What `mkinitcpio -P` does with the hook

When mkinitcpio builds each image, it reads the settings file and calls the hook's
`build()` function. `build()` then calls mkinitcpio's own helpers to copy files into
the image.

```mermaid
flowchart LR
    MK[["mkinitcpio -P"]]:::ext -- "sources" --> CF[("90-apple-bcm-firmware.conf<br/>HOOKS+=(apple-bcm-firmware)<br/>APPLE_BCM_CHIPS=(4364)<br/>APPLE_BCM_MODULES=0|1")]:::file
    MK -- "for each preset,<br/>calls build()" --> B["build()<br/>in /etc/initcpio/install/<br/>apple-bcm-firmware"]:::fn
    B --> Q{"APPLE_BCM_CHIPS<br/>empty?"}:::check
    Q -- "yes" --> GA["glob brcm/*apple,*<br/>(every chip)"]:::fn
    Q -- "no" --> GC["glob brcm/brcmfmac{chip}*apple,*<br/>and brcm/brcmbt{chip}*apple,*"]:::fn
    GA --> AF[["add_file"]]:::ext
    GC --> AF
    FW[("/usr/lib/firmware/brcm/<br/>from apple-bcm-firmware")]:::file -. "read" .-> AF
    AF -. "copied into" .-> IMG[("/boot/initramfs-*.img")]:::file
    B --> MQ{"APPLE_BCM_MODULES=1?"}:::check
    MQ -- "yes" --> AM[["add_module<br/>brcmfmac, brcmfmac_wcc"]]:::ext
    AM -. "copied into" .-> IMG
    AM --> BQ{"chips include 4377, 4378,<br/>4387, 4388, or all chips?"}:::check
    BQ -- "yes" --> AB[["add_module<br/>hci_bcm4377"]]:::ext
    AB -. "copied into" .-> IMG
    AF -- "0 files matched" --> WN{{"warning: no matching firmware<br/>(the build still finishes)"}}:::err

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

### `remove`

The settings file is deleted before the hook file. If a rebuild ran between the two
deletions, mkinitcpio would never look for a hook that's already gone.

```mermaid
flowchart TD
    A(["sudo t2-bcm-hook remove"]):::cmd --> R{"running as root?"}:::check
    R -- no --> E1{{"error: run as root"}}:::err
    R -- yes --> L1["for each file:<br/>1. settings file, 2. hook file"]:::fn
    L1 --> X{"file exists?"}:::check
    X -- no --> SKIP["skip"]:::fn
    X -- yes --> O["owned()"]:::fn
    O --> OM{"has managed-by<br/>marker?"}:::check
    OM -- no --> KEEP{{"warning: leave it alone"}}:::err
    OM -- yes --> RM[["rm -f"]]:::ext
    RM -. "deletes" .-> F2[("90-apple-bcm-firmware.conf")]:::file
    RM -. "deletes" .-> F1[("install/apple-bcm-firmware")]:::file
    SKIP --> ANY
    KEEP --> ANY
    RM --> ANY{"anything removed?"}:::check
    ANY -- no --> N(["done: nothing to remove"]):::cmd
    ANY -- yes --> NR{"--no-rebuild?"}:::check
    NR -- yes --> DONE(["done: run mkinitcpio -P later"]):::cmd
    NR -- no --> RB["rebuild()"]:::fn --> CM["check_modules()<br/>(same as add)"]:::fn --> MK[["mkinitcpio -P"]]:::ext

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

### `status`

`status` only reads; it changes nothing and doesn't need root.

```mermaid
flowchart LR
    A(["t2-bcm-hook status"]):::cmd --> T["is_t2()"]:::fn
    A --> P[["pacman -Q apple-bcm-firmware"]]:::ext
    A --> D["detect_chips()"]:::fn --> L[["lspci -d 14e4:"]]:::ext
    A --> O["owned()"]:::fn
    O -. "reads" .-> F1[("install/apple-bcm-firmware")]:::file
    O -. "reads" .-> F2[("90-apple-bcm-firmware.conf")]:::file
    A --> LS[["lsinitcpio"]]:::ext
    LS -. "counts apple firmware in" .-> IMG[("/boot/initramfs-*.img")]:::file
    T -. "reads" .-> SYS[("/sys/bus/pci/devices/*")]:::file
    A --> CM["check_modules()"]:::fn
    CM -. "reads MODULES from" .-> CFG[("mkinitcpio.conf<br/>+ mkinitcpio.conf.d/*.conf")]:::file
    CM --> MI[["modinfo -k each kernel"]]:::ext

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

## When the rebuild fails

`add` and `remove` change their files first and then run `mkinitcpio -P`. If that
rebuild fails, the script says so plainly: the hook files are in place (or removed),
and you need to fix the cause and rerun `sudo mkinitcpio -P`.

The most common cause on T2 Macs isn't this hook. It's a `MODULES` entry that one of
your kernels no longer has. CachyOS's `chwd`, for example, writes
`MODULES+=(apple-bce)`, and kernel 7.3 dropped that name. The script spots this
before it rebuilds:

```text
warning: kernel 7.3.7-2-cachyos has no module 'apple-bce' (MODULES in /etc/mkinitcpio.conf.d/11-chwd.conf).
warning:   'apple-bce' was renamed to 't2bce_core'. To fix it without editing /etc/mkinitcpio.conf.d/11-chwd.conf, run:
warning:     echo 'MODULES=("${MODULES[@]/#apple-bce/t2bce_core}")' | sudo tee /etc/mkinitcpio.conf.d/12-t2bce_core-rename.conf
warning: mkinitcpio will report an error for those kernels; t2-bcm-hook did not cause it.
```

Run `./t2-bcm-hook status` at any time to see the same check without changing anything.

## Building from the submodule

`modules/apple-bcm-firmware` is a git submodule
([Karathera/apple-bcm-firmware](https://github.com/Karathera/apple-bcm-firmware), branch
`senpai`). It holds a PKGBUILD, not firmware. When `apple-bcm-firmware` isn't installed and
the submodule is checked out, `add`:

1. installs the build tools with pacman (`python`, `tar`, `git`, `base-devel`),
2. copies the PKGBUILD to a temporary folder, so the submodule stays clean,
3. runs `makepkg` there as the user who ran `sudo` (`makepkg` refuses to run as root),
4. installs the result with `pacman -U`, then deletes the temporary folder.

`status` shows which source applies (`firmware source:`).

> [!WARNING]
> **The PKGBUILD can't build right now.** As of 2026-12-03, both of its firmware downloads
> (`mirror.funami.tech/arch-mact2/firmware/bluetooth.tar.gz` and `wifi.tar.gz`) return
> HTTP 404. `add` stops with "makepkg failed" until the PKGBUILD points at working
> sources.
>
> **It doesn't verify what it downloads.** The tarballs use `sha256sums=SKIP`, and the
> `asahi-installer` git source is a third-party fork that isn't pinned to a commit. The
> build runs Python from that fork.

> [!CAUTION]
> The fork's GitHub Actions workflow builds the package on every push and publishes it
> as a **public release**. Pushing commits to the fork would redistribute Apple's
> firmware. Disable Actions on the fork, or remove the workflow, before pushing to it.

Clone with the submodule:

```bash
git clone --recurse-submodules https://github.com/Karathera/t2-linux-tools
```

For an existing clone:

```bash
git submodule update --init
```

## Uninstalling

Run `sudo ./t2-bcm-hook remove`. That removes everything the script added and rebuilds
your initramfs images. The `apple-bcm-firmware` package stays installed. Remove it with
`pacman -R apple-bcm-firmware` if you want to, but Wi‑Fi on a T2 Mac needs it.
