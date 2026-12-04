# t2-bcm-hook

`t2-bcm-hook` adds or removes an **mkinitcpio build hook** that copies Apple's Broadcom
Wi‑Fi and Bluetooth firmware (from the `apple-bcm-firmware` package) into the initramfs
on T2 Macs running Arch Linux. It sets the hook up and takes it down cleanly. It never
edits `/etc/mkinitcpio.conf`. It only writes two files of its own, and it rebuilds your
initramfs images afterwards.

```bash
sudo ./t2-bcm-hook add       # install + enable the hook, rebuild initramfs
sudo ./t2-bcm-hook add --source recovery   # no macOS left: get the firmware from Apple first
sudo ./t2-bcm-hook add --source efi        # macOS still there: use its copy on the EFI partition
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
| **Package source** | By default, only if `apple-bcm-firmware` is missing: a configured repository that has it (such as `arch-mact2`). If none does, `add` stops, changes nothing, and suggests `--source recovery`, which builds it from a macOS Recovery image downloaded from Apple. On a Mac that still has macOS, `--source efi` builds it from macOS's own firmware, copied to the EFI partition by t2linux's firmware.sh. The submodule's PKGBUILD is used only with `--source submodule`. See [No macOS left](#no-macos-left-firmware-from-apples-recovery-image), [macOS still installed](#macos-still-installed-firmware-from-its-efi-copy) and [Building from the submodule](#building-from-the-submodule) |
| **Broken `MODULES` entries** | Before rebuilding, checks every `MODULES` entry against every installed kernel and names the config file that lists any missing one. Suggests the new name for known renames (`apple-bce` → `t2bce_core` in kernel 7.3) |
| **Firmware updates** | Handled automatically: mkinitcpio's own pacman hook rebuilds whenever `usr/lib/firmware/*` changes |

### Options

| Command | Option | Effect |
|---|---|---|
| `add` | *(none)* | Detects your Broadcom chip with `lspci` and includes only its firmware (~2 MiB rather than ~20 MiB). When it can also tell which Wi‑Fi board the Mac has, it includes only that board's files (5 instead of 108 on a MacBookPro16,2). See [Only this Mac's Wi‑Fi files](#only-this-macs-wi-fi-files) |
| `add` | `--all-boards` | Keeps every board's files for the chip, for example to move the disk to another Mac |
| `add` | `--chip N` | Includes firmware for chip `N` (e.g. `4364`). Can be repeated |
| `add` | `--all` | Includes firmware for every chip |
| `add` | `--with-modules` | Also puts the Wi‑Fi driver (`brcmfmac`, `brcmfmac_wcc`) in the initramfs. Adds the Bluetooth driver `hci_bcm4377` only when a selected chip uses it (4377, 4378, 4387, 4388, or `--all`), because it also pulls in firmware for every one of those chips |
| `add` | `--force` | Continues even when no T2 controller is found. With `--source recovery` or `efi`, also replaces an installed package that has files your Mac's Wi‑Fi loads and the new one lacks |
| `add` | `--source auto` | Default. Installs the package only if it's missing, from a configured repository. If no repository has it, stops without changing anything and suggests `--source recovery` |
| `add` | `--source recovery` | Gets the firmware from a macOS Recovery image on Apple's servers and installs it as a local package, even if one is installed. Needs internet and about 1 GiB free in `/var/tmp` |
| `add` | `--source efi` | For Macs that still have macOS: builds the package from `firmware-raw.tar.gz`, which t2linux's firmware.sh (`copy_to_efi`, run on macOS) saves on the EFI partition. Looks on every mounted EFI partition. No network needed. See [macOS still installed](#macos-still-installed-firmware-from-its-efi-copy) |
| `add` | `--archive PATH` | With `--source efi`: use this `firmware-raw.tar.gz`, or the folder it's in, instead of looking for it |
| `add` | `--source submodule` / `repo` | Builds the submodule's PKGBUILD (its downloads may be gone), or runs `pacman -S`, even if the package is installed |
| `add` | `--macos sonoma` / `ventura` / `monterey` | Which Recovery image `--source recovery` downloads. Default `sonoma` |
| `add` | `--image PATH` | With `--source recovery`: use a `BaseSystem.dmg` downloaded on another computer instead of downloading. `PATH` is the `.dmg` or its folder; its `.chunklist` must be next to it. No network needed. See [No network on the Mac](#no-network-on-the-mac-an-image-from-another-computer) |
| `add`, `remove` | `--no-rebuild` | Changes the files but doesn't run `mkinitcpio -P` |

### Files it owns

| Path | Purpose |
|---|---|
| `/etc/initcpio/install/apple-bcm-firmware` | The build hook (its `build()` function) |
| `/etc/mkinitcpio.conf.d/90-apple-bcm-firmware.conf` | Turns the hook on with `HOOKS+=(apple-bcm-firmware)` and holds `APPLE_BCM_CHIPS`, `APPLE_BCM_MODULES` and `APPLE_BCM_PREFIX` |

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
    T2 -- "yes, or --force" --> C{"--all or --chip given?"}:::check
    C -- no --> D["detect_chips()"]:::fn
    D --> L[["lspci -d 14e4:"]]:::ext
    L --> S
    C -- yes --> S{"--source?"}:::check
    S -- "auto (default)" --> P[["pacman -Q apple-bcm-firmware"]]:::ext
    P -- installed --> W
    P -- missing --> SI[["pacman -Si apple-bcm-firmware"]]:::ext
    SI -- "a repository has it" --> PI
    SI -- "none has it" --> E7{{"stop, nothing changed:<br/>suggests --source recovery"}}:::err
    S -- "submodule" --> MP[["makepkg as SUDO_USER<br/>in a temp copy"]]:::ext
    S -- "repo" --> PI[["pacman -S --needed apple-bcm-firmware"]]:::ext
    S -- "recovery" --> REC["build_recovery_pkg()<br/>(see No macOS left)"]:::fn
    S -- "efi" --> EFI["build_efi_pkg()<br/>(see macOS still installed)"]:::fn
    MP -- fails --> E6{{"error: makepkg failed,<br/>suggests --source recovery"}}:::err
    MP -- ok --> PU[["pacman -U built package"]]:::ext
    REC --> PU
    EFI --> PU
    PI -- fails --> E4{{"error: could not install<br/>from that repository"}}:::err
    PI -- ok --> W
    PU --> W["write_owned() ×2"]:::fn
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
    MK[["mkinitcpio -P"]]:::ext -- "sources" --> CF[("90-apple-bcm-firmware.conf<br/>HOOKS+=(apple-bcm-firmware)<br/>APPLE_BCM_CHIPS=(4364)<br/>APPLE_BCM_MODULES=0|1<br/>APPLE_BCM_PREFIX='...'")]:::file
    MK -- "for each preset,<br/>calls build()" --> B["build()<br/>in /etc/initcpio/install/<br/>apple-bcm-firmware"]:::fn
    B --> Q{"APPLE_BCM_CHIPS<br/>empty?"}:::check
    Q -- "yes" --> GA["glob brcm/*apple,*<br/>(every chip)"]:::fn
    Q -- "no" --> PQ{"APPLE_BCM_PREFIX set and<br/>some file matches it?"}:::check
    PQ -- "yes" --> GP["glob brcm/{prefix}*<br/>(this Mac's Wi-Fi board)"]:::fn
    PQ -- "no" --> GC["glob brcm/brcmfmac{chip}*apple,*<br/>(every board)"]:::fn
    GP --> GB["glob brcm/brcmbt{chip}*apple,*<br/>(Bluetooth)"]:::fn
    GC --> GB
    GA --> AF[["add_file"]]:::ext
    GB --> AF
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

### Only this Mac's Wi‑Fi files

`brcmfmac` only ever loads files starting with one prefix, made of the chip, its
stepping and the Mac's Wi‑Fi board: for example `brcmfmac4364b3-pcie.apple,trinidad` on
a MacBookPro16,2. When `add` can read that prefix (it needs root, a `brcmfmac` line in
the boot log, and one ACPI `module-instance`; see
[Which files your Mac needs](#no-macos-left-firmware-from-apples-recovery-image)), it
saves it as `APPLE_BCM_PREFIX` and the hook copies only those Wi‑Fi files.

Measured on a MacBookPro16,2 with mkinitcpio's default zstd compression: 5 firmware
files instead of 108, and each image is 1.4 MB smaller (7.95 MB instead of 9.35 MB in a
test image with only the `base` hook).

- **Never left without firmware:** if no file matches the saved prefix, for example
  after a firmware update renamed them, the hook warns and copies every board's files
  for the chip.
- **Not detected, nothing changes:** with no prefix found, or with `--all`, `--all-boards`,
  or several chips, `APPLE_BCM_PREFIX` stays empty and every board's files are copied,
  as before.
- **Existing setups:** run `sudo ./t2-bcm-hook add` again to save the prefix; until
  then, the old drop-in keeps copying every board's files.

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
    A --> SI[["pacman -Si apple-bcm-firmware<br/>(which repository has it)"]]:::ext
    A -. "vendor/ present?" .-> V[("vendor/ and<br/>modules/apple-bcm-firmware")]:::file
    A --> FM[["findmnt -t vfat<br/>(firmware-raw.tar.gz there?)"]]:::ext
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

## No macOS left: firmware from Apple's Recovery image

The firmware ships with macOS, in `/usr/share/firmware`. Once macOS is deleted, the
usual ways to copy it over no longer work: t2linux's `firmware.sh copy_to_efi` runs
on macOS, and its `get_from_efi` needs that earlier copy. Apple's macOS Recovery
images contain the same folder, and anyone can download them from Apple, so
`--source recovery` gets the firmware from there. (If macOS is still installed, see
[macOS still installed](#macos-still-installed-firmware-from-its-efi-copy) instead.)

```bash
sudo ./t2-bcm-hook add --source recovery --with-modules
```

It needs a working internet connection (Ethernet, USB tethering, or a phone hotspot
over USB) and about 1 GiB free in `/var/tmp`. Without one, see
[No network on the Mac](#no-network-on-the-mac-an-image-from-another-computer). Run
it with `sudo` from your own account: everything except the two pacman steps runs as
that account, not as root.

```mermaid
flowchart TD
    A(["add --source recovery"]):::cmd --> U{"run with sudo from<br/>a normal account?"}:::check
    U -- no --> E1{{"error: needs SUDO_USER"}}:::err
    U -- yes --> DEP[["pacman -S --needed --asdeps<br/>python 7zip base-devel (root)"]]:::ext
    DEP --> IM{"--image PATH?"}:::check
    IM -- no --> MR[["vendor/opencore/macrecovery.py<br/>download (as SUDO_USER)"]]:::ext
    MR -. "BaseSystem.dmg + .chunklist<br/>from Apple" .-> DMG[("/var/tmp/<br/>t2-bcm-recovery.*/")]:::file
    MR --> V{"chunklist signed by Apple<br/>and every chunk matches?"}:::check
    IM -- yes --> LV["verify_recovery_image()<br/>(as SUDO_USER, read-only)"]:::fn
    LV -. "reads" .-> LOC[("your BaseSystem.dmg<br/>+ .chunklist")]:::file
    LV --> V
    V -- no --> E2{{"error: download or verification<br/>failed, nothing changed"}}:::err
    V -- yes --> X[["7z x: usr/share/firmware<br/>and SystemVersion.plist"]]:::ext
    X -. "reads" .-> DMG
    X -. "reads" .-> LOC
    X --> RN[["vendor/t2linux/rename_firmware.py<br/>→ firmware.tar"]]:::ext
    RN --> CH{"Wi-Fi firmware for<br/>each of your chips?"}:::check
    CH -- no --> E3{{"error: try another --macos"}}:::err
    CH -- yes --> DR{"would replacing the installed package<br/>drop files this Mac's Wi-Fi loads?"}:::check
    DR -- "yes, without --force" --> E4{{"error: lists the files,<br/>keeps the installed package"}}:::err
    DR -- "no, or --force" --> PB["local_pkgbuild()"]:::fn
    PB -. "writes" .-> PKB[("PKGBUILD<br/>pkgver = macOS version")]:::file
    PB --> MP[["makepkg (as SUDO_USER)"]]:::ext
    MP --> PU[["pacman -U (root)"]]:::ext
    PU --> CL(["temp folder deleted"]):::cmd

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

### No network on the Mac: an image from another computer

Without Wi‑Fi firmware, the Mac may have no network at all. Download the image on any
other computer with Python 3 (Linux, macOS or Windows) and bring it over on a USB
stick. From a copy of this repo on that computer:

```bash
python3 vendor/opencore/macrecovery.py -b Mac-827FAC58A8FDFA22 -m 00000000000000000 download
```

That's the Sonoma image (about 750 MiB). It saves `BaseSystem.dmg` and
`BaseSystem.chunklist` in a folder named `com.apple.recovery.boot`, and checks them.
On Windows, run `py -3` instead of `python3`. For Ventura or Monterey, use the board ID
from `RECOVERY_BOARD` in `t2-bcm-hook`.

Copy that folder to the Mac, then point `--image` at it, or at the `.dmg` inside:

```bash
sudo ./t2-bcm-hook add --source recovery --image /path/to/com.apple.recovery.boot --with-modules
```

- **Checked again on the Mac:** before anything is unpacked, the image is verified
  against the `.chunklist` exactly as after a download. That means the chunklist's
  RSA signature against Apple's key, and the SHA-256 of every 10 MiB chunk. A
  changed or truncated image stops `add`, and nothing is changed. Without the
  `.chunklist` it refuses to run.
- **Your files are only read:** the image is read in place, as your account, and never
  moved or deleted.
- **The version comes from the image,** so `--macos` can't be combined with `--image`.

How it differs from firmware.sh's own `get_from_online`, which does the same job:

| | firmware.sh `get_from_online` | `t2-bcm-hook --source recovery` |
|---|---|---|
| Downloader | `fetch-macOS-v2.py`, fetched from OSX-KVM's `master` branch at run time | OpenCore's `macrecovery.py`, pinned in `vendor/` |
| Image check | The downloader's own | Chunklist signed by Apple, every chunk hashed |
| Opening the image | `dmg2img` (AUR), a loop device and `mount`, as root | `7z`, from the official repositories, as your user |
| Where the files go | Unpacked into `/lib/firmware/brcm`; no package owns them | A pacman package named `apple-bcm-firmware`, so `pacman -R` removes it |

The package version is the image's macOS version (for example `14.6.1-1`). The pacman
database marks where it came from: `status` shows it as `package from:`.

> [!WARNING]
> **A Recovery image may have fewer files than the package you have now.** On
> 2026-12-03, the Sonoma Recovery image (macOS 14.6.1) had 68 BCM4364 files. The
> `arch-mact2` package 14.0-1 had 108. Missing were the `sid` board's `b3` files,
> the `kahana` and `sid` boards' `b2` files, and older revisions of some `b2` settings
> files. Whether that matters depends on your Mac's board.

**Which files your Mac needs.** `brcmfmac` loads only files starting with one prefix,
for example `brcmfmac4364b3-pcie.apple,trinidad` on a MacBookPro16,2:

- **Chip and stepping** (`4364b3`): from the kernel log line
  `brcmf_fw_alloc_request: using brcm/brcmfmac4364b3-pcie`.
- **Board** (`trinidad`): from the Wi‑Fi device's ACPI property `module-instance`,
  the same place the driver reads it (`brcmf_acpi_probe()` in the kernel).

`sudo ./t2-bcm-hook status` shows the prefix as `Wi-Fi loads:`. To check by hand:

```bash
sudo dmesg | grep 'using brcm/'
```

```bash
sudo strings /sys/firmware/acpi/tables/DSDT | grep -A1 module-instance
```

When a package is already installed, `--source recovery` compares the two packages
first, but only the files with that prefix. If the new one lacks any of them, it lists
them and stops without changing anything. `--force` replaces the package anyway, or
try another `--macos`. If the image has no files for your board at all, it stops even
with `--force`. When it can't read the prefix (no root, the boot log no longer has the
line, or ACPI lists more than one board), or `--chip` names other chips, it falls back
to comparing every file for the chips, which is stricter.

On the MacBookPro16,2 this was built on (board `trinidad`, BCM4364 `b3`), the Sonoma
image has all five `trinidad` files, so no `--force` is needed. The image's `b3`
firmware may be a newer build than the one in `arch-mact2`'s package: not compared.

What was tested: the Sonoma image was downloaded, verified, extracted, renamed and
built into a package by the real `makepkg`, as a normal user. With `--image`, the
same image built the same package (128 files, `14.6.1-1`) from both a folder and a
relative `.dmg` path, and was left unchanged. A changed byte in the image, in the
chunklist's hashes, or in its signature, and a truncated image, were all rejected.
So were a missing chunklist and a path without an image. The two `pacman` steps
were stubbed: nothing was installed, and nothing ran as root. The board-based check was
tested with stubbed kernel log and ACPI output: board known, one file missing, every
board file missing, board unknown, two boards, `--all`, `--chip` for other chips, and
`--force`. Monterey and Ventura
weren't tried. The package isn't redistributable: it contains Apple's firmware.

## macOS still installed: firmware from its EFI copy

On a Mac that still has macOS, the best firmware is macOS's own: it's the version
Apple ships for that Mac. t2linux's
[firmware.sh](https://wiki.t2linux.org/tools/firmware.sh) can copy it across, and
`--source efi` turns that copy into a package:

1. **On macOS:** run firmware.sh and choose option 1, *Copy the firmware to the EFI
   partition* (`copy_to_efi`). It saves `/usr/share/firmware` as
   `firmware-raw.tar.gz` on the EFI partition.
2. **On Linux:**

   ```bash
   sudo ./t2-bcm-hook add --source efi --with-modules
   ```

   It looks for `firmware-raw.tar.gz` on every mounted EFI partition. If the one
   firmware.sh wrote to isn't mounted, mount it first, or point `--archive` at the
   file or its folder (a USB stick works too). Run it with `sudo` from your own
   account: everything except the pacman steps runs as that account.

```mermaid
flowchart TD
    MAC(["on macOS: firmware.sh<br/>option 1, copy_to_efi"]):::cmd -. "writes" .-> ARC[("EFI partition:<br/>firmware-raw.tar.gz")]:::file
    A(["add --source efi"]):::cmd --> U{"run with sudo from<br/>a normal account?"}:::check
    U -- no --> E1{{"error: needs SUDO_USER"}}:::err
    U -- yes --> G{"--archive PATH?"}:::check
    G -- no --> FM[["findmnt -t vfat:<br/>look on each FAT mount"]]:::ext
    FM -. "finds" .-> ARC
    FM --> N{"exactly one found?"}:::check
    N -- "none or several" --> E2{{"error: says what to do,<br/>nothing changed"}}:::err
    G -- yes --> T
    N -- yes --> T[["tar -x as SUDO_USER<br/>into /var/tmp/t2-bcm-efi.*/"]]:::ext
    T -. "reads" .-> ARC
    T --> RN[["vendor/t2linux/rename_firmware.py<br/>→ firmware.tar"]]:::ext
    RN --> CH{"Wi-Fi firmware for<br/>each of your chips?"}:::check
    CH -- no --> E3{{"error, nothing changed"}}:::err
    CH -- yes --> DR{"would replacing the installed package<br/>drop files this Mac's Wi-Fi loads?"}:::check
    DR -- "yes, without --force" --> E4{{"error: lists the files,<br/>keeps the installed package"}}:::err
    DR -- "no, or --force" --> PB["local_pkgbuild()<br/>pkgver = the archive's date"]:::fn
    PB --> MP[["makepkg (as SUDO_USER)"]]:::ext
    MP --> PU[["pacman -U (root)"]]:::ext
    PU --> CL(["temp folder deleted;<br/>the EFI copy is left as it was"]):::cmd

    classDef cmd   fill:#0072B2,stroke:#000,color:#fff
    classDef check fill:#E69F00,stroke:#000,color:#000
    classDef fn    fill:#56B4E9,stroke:#000,color:#000
    classDef ext   fill:#CC79A7,stroke:#000,color:#000
    classDef file  fill:#009E73,stroke:#000,color:#000
    classDef err   fill:#D55E00,stroke:#000,color:#000
```

How it differs from firmware.sh's own `get_from_efi`, which does the same job on Linux:

| | firmware.sh `get_from_efi` | `t2-bcm-hook --source efi` |
|---|---|---|
| Finding the archive | Mounts `/dev/nvme0n1p1` | Any mounted EFI partition, or `--archive` |
| Unpacking | As root | As your user |
| Where the files go | Unpacked into `/lib/firmware/brcm`; no package owns them | A pacman package named `apple-bcm-firmware`, so `pacman -R` removes it |
| Checks | None | The same as `--source recovery`: this Mac's files, and what the installed package has |
| The copy on the EFI partition | Asks whether to keep it, and deletes it by default | Only read |

- **The package version is the archive's date,** for example `2026.12.03`, because
  the archive doesn't say which macOS it came from. That sorts above Apple's version
  numbers, so a later `--source recovery` package (`14.6.1`) installs with pacman's
  "downgrading" warning.
- **firmware.sh can also build a package itself,** on macOS (option 3,
  `create_package`, for pacman, apt or dnf). That works too, but without the checks
  against this Mac's Wi‑Fi.

What was tested: no Mac with macOS was available, so `copy_to_efi` wasn't run.
Instead, the Sonoma Recovery image's `/usr/share/firmware` was packed the way
`copy_to_efi` packs macOS's (`tar` of the folder, then `gzip`), put in a folder that a
stubbed `findmnt` reported as an EFI partition, and built by the real `makepkg` into
the same 128 files as `--source recovery`. Also tested with stubs: no archive, two
archives, `--archive` with a folder and with a wrong path, a missing file for this
Mac, and an archive with `../` and `/` names, which wrote nothing outside its
folder. The `pacman` steps were stubbed.

## Building from the submodule

`modules/apple-bcm-firmware` is a git submodule
([NoaHimesaka1873/apple-bcm-firmware](https://github.com/NoaHimesaka1873/apple-bcm-firmware),
branch `senpai`, pinned at `805a1ff`). It holds a PKGBUILD, not firmware. Plain `add` doesn't
use it. With `--source submodule`, `add`:

1. installs the build tools with pacman (`python`, `tar`, `git`, `base-devel`),
2. copies the PKGBUILD to a temporary folder, so the submodule stays clean,
3. runs `makepkg` there as the user who ran `sudo` (`makepkg` refuses to run as root),
4. installs the result with `pacman -U`, then deletes the temporary folder.

`status` shows each source on its own line: `from repository:`, `from Recovery:`,
`from EFI copy:` and `from submodule:`. If `makepkg` fails, the error suggests `--source recovery`.

> [!WARNING]
> **The PKGBUILD can't build right now.** As of 2026-12-03, both of its firmware downloads
> (`mirror.funami.tech/arch-mact2/firmware/bluetooth.tar.gz` and `wifi.tar.gz`) return
> HTTP 404. `add` stops with "makepkg failed" until the PKGBUILD points at working
> sources.
>
> **It doesn't verify what it downloads.** The tarballs use `sha256sums=SKIP`, and the
> `asahi-installer` git source is a third-party fork that isn't pinned to a commit. The
> build runs Python from that fork.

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
