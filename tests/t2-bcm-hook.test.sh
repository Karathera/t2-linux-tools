#!/usr/bin/env bash
# Tests for t2-bcm-hook. Run with tests/run.sh, or this file on its own.
# No root, no network. Real mkinitcpio builds and the real Recovery image
# tests run when those are available and are skipped otherwise.

# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
H=$REPO/t2-bcm-hook
P=brcmfmac4364b3-pcie.apple,trinidad
# A Recovery image saved by macrecovery.py, for the --image tests.
IMG=${T2_TEST_IMAGE:-$HOME/.cache/t2-linux-tools/recovery/sonoma}

section "syntax"
expect "bash -n t2-bcm-hook" 0 -- bash -n "$H"
expect "the hook it writes parses" 0 -- bash -c 'source "$1"; hook_body | bash -n' _ "$H"

section "add: option checks"
expect "unknown option"            1 'unknown option'                     -- hook_env main add --bogus
expect "--chip needs a number"     1 '--chip needs'                       -- hook_env main add --chip x
expect "--source must be known"    1 '--source needs'                     -- hook_env main add --source bogus
expect "--macos needs recovery"    1 '--macos only applies'               -- hook_env main add --macos sonoma
expect "--macos must be known"     1 '--macos needs'                      -- hook_env main add --source recovery --macos bogus
expect "--image needs recovery"    1 '--image only applies'               -- hook_env main add --image /x
expect "--image needs a path"      1 '--image needs a path'               -- hook_env main add --source recovery --image
expect "--image excludes --macos"  1 "--macos doesn't apply with --image" -- hook_env main add --source recovery --image /x --macos ventura
expect "not a T2 Mac"              1 'no Apple T2 controller'             -- with_env T_T2=0 P_INSTALLED=1 hook_env main add
expect "not a T2 Mac, --force"     0 'continuing because of --force'      -- with_env T_T2=0 P_INSTALLED=1 hook_env main add --force

section "add: where the package comes from"
expect "installed: nothing to install" 0 'WRITE /etc/initcpio' 'REBUILD installed' '!pacman|makepkg' \
    -- with_env P_INSTALLED=1 hook_env main add
expect "missing, a repository has it: pacman -S" 0 'from the arch-mact2 repository' 'WRITE /etc/initcpio' \
    -- with_env P_REPO=arch-mact2 hook_env main add
grep -q 'pacman -S --needed apple-bcm-firmware' "$TEST_TMP/log/pacman" 2>/dev/null \
    && ok "  ...and it ran pacman -S --needed apple-bcm-firmware" || bad "  ...pacman -S was not run"
expect "missing, no repository: stops, suggests recovery, writes nothing" 1 'no configured repository has it' \
    '--source recovery' 'nothing was changed' '!WRITE' -- hook_env main add
if [[ -f $REPO/modules/apple-bcm-firmware/PKGBUILD ]]; then
    expect "--source submodule, makepkg fails: hint" 1 'makepkg failed' 'use --source recovery instead' '!WRITE' \
        -- with_env MK_FAIL=1 hook_env main add --source submodule
    expect "--source submodule builds and installs" 0 'installed apple-bcm-firmware-1-1' 'WRITE /etc/initcpio' \
        -- hook_env main add --source submodule
else
    skip "--source submodule" "submodule not checked out (git submodule update --init)"
fi
expect "--source repo runs pacman -S even if installed" 0 'WRITE' -- with_env P_INSTALLED=1 hook_env main add --source repo
expect "--source recovery needs a normal user" 1 'needs a normal user' \
    -- with_env SUDO_USER= hook_env build_recovery_pkg sonoma 0 "" 4364

section "board lookup (wifi_fw_prefix)"
expect "one board: prefix"        0 "^$P\$"  -- with_env T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad hook_env wifi_fw_prefix
expect "no ACPI board: nothing"   0 '!.'     -- with_env T_DMESG=brcmfmac4364b3-pcie T_BOARDS= hook_env wifi_fw_prefix
expect "two boards: nothing"      0 '!.'     -- with_env T_DMESG=brcmfmac4364b3-pcie "T_BOARDS=trinidad bali" hook_env wifi_fw_prefix
expect "no kernel log line: nothing" 0 '!.'  -- with_env T_DMESG= T_BOARDS=trinidad hook_env wifi_fw_prefix

section "add: board-only setting in the drop-in"
B=(with_env P_INSTALLED=1 T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad)
expect "board detected: prefix saved" 0 "CONF APPLE_BCM_PREFIX='$P'" 'only the files this Mac' -- "${B[@]}" hook_env main add
expect "--chip 4364: prefix saved"    0 "CONF APPLE_BCM_PREFIX='$P'" -- "${B[@]}" hook_env main add --chip 4364
expect "--all-boards: empty"          0 "CONF APPLE_BCM_PREFIX=''"   -- "${B[@]}" hook_env main add --all-boards
expect "--all: empty, no chips"       0 "CONF APPLE_BCM_PREFIX=''" 'CONF APPLE_BCM_CHIPS=\(\)' -- "${B[@]}" hook_env main add --all
expect "--chip of another chip: empty" 0 "CONF APPLE_BCM_PREFIX=''"  -- "${B[@]}" hook_env main add --chip 4377
expect "board not detected: empty"    0 "CONF APPLE_BCM_PREFIX=''" "couldn't detect" -- with_env P_INSTALLED=1 hook_env main add
expect "--with-modules saved"         0 'CONF APPLE_BCM_MODULES=1'   -- "${B[@]}" hook_env main add --with-modules

section "--source recovery: the replacement check (faked image)"
R=(with_env P_INSTALLED=1 T_FAKE_IMAGE=1 T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad)
expect "image lacks other boards only: replaces" 0 'loads brcmfmac4364b3-pcie.apple,trinidad\*: 5 files' 'installed apple-bcm-firmware-14.6.1-1' \
    -- "${R[@]}" T_DROP='4364b3-pcie.apple,sid|4364b2' hook_env build_recovery_pkg sonoma 0 "" 4364
expect "image lacks a file this Mac loads: stops" 1 '1 file\(s\) for this Mac' 'trinidad-HRPN-u' 'add --force' \
    -- "${R[@]}" T_DROP='trinidad-HRPN-u' hook_env build_recovery_pkg sonoma 0 "" 4364
expect "...with --force: replaces" 0 'replacing it anyway' 'installed apple-bcm-firmware' \
    -- "${R[@]}" T_DROP='trinidad-HRPN-u' hook_env build_recovery_pkg sonoma 1 "" 4364
expect "image has nothing for the board: stops even with --force" 1 'no firmware for this Mac.s Wi-Fi board' \
    -- "${R[@]}" T_DROP='trinidad' hook_env build_recovery_pkg sonoma 1 "" 4364
expect "image has nothing for the chip" 1 'no Wi-Fi firmware for BCM9999' \
    -- "${R[@]}" hook_env build_recovery_pkg sonoma 0 "" 9999
expect "board unknown: checks the whole chip" 1 "couldn't tell which board" 'file\(s\) for this Mac' \
    -- with_env P_INSTALLED=1 T_FAKE_IMAGE=1 T_DROP='sid' hook_env build_recovery_pkg sonoma 0 "" 4364
expect "--chip names other chips: checks every chip" 1 '--chip names other chips' \
    -- "${R[@]}" T_DROP='sid' hook_env build_recovery_pkg sonoma 0 "" 4377 4364
expect "nothing installed: no comparison" 0 '!file\(s\) for this Mac' 'installed apple-bcm-firmware' \
    -- with_env T_FAKE_IMAGE=1 T_DROP='4364b2' hook_env build_recovery_pkg sonoma 0 "" 4364
leftover=$(find "$TEST_TMP/work" -mindepth 1 -maxdepth 1 | wc -l)
((leftover == 0)) && ok "temp folders cleaned up" || bad "temp folders left in work/: $leftover"

section "--source efi (macOS's copy on the EFI partition, faked firmware)"
expect "--archive needs --source efi" 1 '--archive only applies to --source efi' -- hook_env main add --archive /x
expect "--archive needs a path"       1 '--archive needs a path' -- hook_env main add --source efi --archive
# copy_to_efi's archive: a gzipped tar of macOS's /usr/share/firmware. With
# T_FAKE_IMAGE the rename step is faked, so what's inside doesn't matter;
# tar and makepkg are real.
E=$TEST_TMP/esp
mkdir -p "$E/one" "$E/two words" "$E/empty" "$TEST_TMP/rawfw/wifi"
: > "$TEST_TMP/rawfw/wifi/placeholder"
tar -czf "$E/one/firmware-raw.tar.gz" -C "$TEST_TMP/rawfw" .
cp "$E/one/firmware-raw.tar.gz" "$E/two words/"
touch -d 2025-06-01 "$E/one/firmware-raw.tar.gz" "$E/two words/firmware-raw.tar.gz"
expect "finds it on mounted FAT file systems, a space in the path too" 0 \
    "^$E/one/firmware-raw.tar.gz\$" "^$E/two words/firmware-raw.tar.gz\$" '!empty' \
    -- with_env T_VFAT="$E/empty:$E/one:$E/two words" hook_env efi_archives
expect "none found: says how to make one" 1 'copy_to_efi on macOS first' 'with --archive' \
    -- with_env T_VFAT="$E/empty" hook_env build_efi_pkg 0 "" 4364
expect "two found: asks which" 1 'more than one firmware-raw.tar.gz' 'pick one with --archive' \
    -- with_env T_VFAT="$E/one:$E/two words" hook_env build_efi_pkg 0 "" 4364
expect "--archive where there's none" 1 'no firmware-raw.tar.gz at' -- hook_env build_efi_pkg 0 "$E/empty" 4364
F=(with_env P_INSTALLED=1 T_FAKE_IMAGE=1 T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad)
expect "found on the EFI partition: checks, builds, installs" 0 'copied from macOS on 2025-06-01' \
    'loads brcmfmac4364b3-pcie.apple,trinidad\*: 5 files in the EFI copy' \
    'installed apple-bcm-firmware-2025.06.01-1-any' \
    -- "${F[@]}" T_DROP='4364b3-pcie.apple,sid|4364b2' T_VFAT="$E/empty:$E/one" hook_env build_efi_pkg 0 "" 4364
pkg=$(find "$TEST_TMP/log" -name 'apple-bcm-firmware-2025.06.01-1-any.pkg.tar.*' | head -1)
[[ -n $pkg ]] && bsdtar -xOf "$pkg" .PKGINFO | grep -q '^pkgdesc = .*copied to the EFI partition on 2025-06-01' \
    && ok "  ...the package says where it came from" || bad "  ...no package, or a wrong description"
expect "--archive with its folder" 0 'installed apple-bcm-firmware-2025.06.01' \
    -- "${F[@]}" T_DROP='4364b2' hook_env build_efi_pkg 0 "$E/two words" 4364
expect "lacks a file this Mac loads: stops" 1 '1 file\(s\) for this Mac that the EFI copy' \
    'replace it anyway$' -- "${F[@]}" T_DROP='trinidad-HRPN-u' hook_env build_efi_pkg 0 "$E/one" 4364
expect "add --source efi runs it" 0 'installed apple-bcm-firmware-2025.06.01' 'WRITE /etc/initcpio' \
    -- "${F[@]}" T_DROP='4364b2' T_VFAT="$E/one" hook_env main add --source efi
# A hostile archive: names that climb out of the folder it's unpacked into.
mkdir -p "$E/evil"
"$REAL_PYTHON" -I -c 'import io, sys, tarfile
t = tarfile.open(sys.argv[1], "w:gz")
for name in ("../../escaped", "/abs-escaped", "wifi/ok"):
    i = tarfile.TarInfo(name); i.size = 1; t.addfile(i, io.BytesIO(b"x"))
t.close()' "$E/evil/firmware-raw.tar.gz"
with_env T_FAKE_IMAGE=1 hook_env build_efi_pkg 0 "$E/evil" 4364 >/dev/null 2>&1
[[ -z $(find "$TEST_TMP" /abs-escaped -maxdepth 3 -name '*escaped' 2>/dev/null) ]] \
    && ok "an archive with ../ and / names writes nothing outside its folder" \
    || bad "an archive wrote outside its folder: $(find "$TEST_TMP" -maxdepth 3 -name '*escaped')"
leftover=$(find "$TEST_TMP/work" -mindepth 1 -maxdepth 1 | wc -l)
((leftover == 0)) && ok "temp folders cleaned up" || bad "temp folders left in work/: $leftover"

section "the mkinitcpio hook (real mkinitcpio builds)"
own=$(find /usr/lib/firmware/brcm -maxdepth 1 -name "$P*" 2>/dev/null | wc -l)
if ! command -v mkinitcpio >/dev/null || ! command -v lsinitcpio >/dev/null; then
    skip "hook builds" "mkinitcpio not installed"
elif ((own == 0)); then
    skip "hook builds" "no $P* files in /usr/lib/firmware/brcm"
else
    all=$(find /usr/lib/firmware/brcm -maxdepth 1 -name 'brcmfmac4364*apple,*' | wc -l)
    mkdir -p "$TEST_TMP/mk/hooks/install"
    (source "$H"; hook_body) > "$TEST_TMP/mk/hooks/install/apple-bcm-firmware"
    mk() {  # $1 = APPLE_BCM_PREFIX; prints the image's brcm file count
        local d=$TEST_TMP/mk n=$RANDOM
        printf '%s\n' 'MODULES=()' 'BINARIES=()' 'FILES=()' 'HOOKS=(base apple-bcm-firmware)' \
            'COMPRESSION="cat"' 'APPLE_BCM_CHIPS=(4364)' 'APPLE_BCM_MODULES=0' "APPLE_BCM_PREFIX='$1'" > "$d/$n.conf"
        mkinitcpio -c "$d/$n.conf" -D "$d/hooks" -D /usr/lib/initcpio -k "$(uname -r)" -g "$d/$n.img" 2>&1 \
            | grep -E 'apple-bcm-firmware:'
        echo "files: $(lsinitcpio "$d/$n.img" | grep -c 'firmware/brcm/.')"
        rm -f -- "$d/$n.conf" "$d/$n.img"
    }
    expect "prefix: only this Mac's $own files" 0 "^files: $own\$" -- mk "$P"
    expect "prefix matches nothing: warns, all $all files" 0 'no file matches' "^files: $all\$" -- mk 'brcmfmac4364b3-pcie.apple,nosuch'
    expect "no prefix: all $all files" 0 "^files: $all\$" '!no file matches' -- mk ''
fi

section "--image with a real Recovery image"
if [[ ! -f $IMG/BaseSystem.dmg || ! -f $IMG/BaseSystem.chunklist || -z $REAL_7Z ]]; then
    skip "--image tests" "no image in $IMG (set T2_TEST_IMAGE) or no 7z"
else
    before=$(stat -c '%s %Y' "$IMG/BaseSystem.dmg" "$IMG/BaseSystem.chunklist")
    expect "a good image builds the package" 0 'matches Apple.s signed chunklist' 'installed apple-bcm-firmware-' \
        -- with_env T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad hook_env build_recovery_pkg sonoma 0 "$IMG" 4364
    pkg=$(find "$TEST_TMP/log" -name 'apple-bcm-firmware-1*.pkg.tar.zst' | head -1)
    if [[ -n $pkg ]]; then
        n=$(bsdtar -tf "$pkg" | grep -c '^usr/lib/firmware/brcm/.'); rec_n=$n
        ((n > 0)) && ok "  ...package has $n firmware files" || bad "  ...package is empty"
    else
        bad "  ...no package was built"
    fi
    [[ $(stat -c '%s %Y' "$IMG/BaseSystem.dmg" "$IMG/BaseSystem.chunklist") == "$before" ]] \
        && ok "  ...the image was left as it was" || bad "  ...the image changed"

    # --source efi with real Apple files: copy_to_efi's archive, made the way
    # firmware.sh makes it on macOS, from the Recovery image's firmware folder.
    root=$("$REAL_7Z" l -ba -slt "$IMG/BaseSystem.dmg" | sed -n 's#^Path = \([^/]*\)/usr/share/firmware$#\1#p' | head -1)
    "$REAL_7Z" x -y -bso0 -bsp0 -o"$TEST_TMP/macos" "$IMG/BaseSystem.dmg" "$root/usr/share/firmware"
    mkdir -p "$TEST_TMP/realesp"
    tar -czf "$TEST_TMP/realesp/firmware-raw.tar.gz" -C "$TEST_TMP/macos/$root/usr/share/firmware" .
    today=$(date +%Y.%m.%d)
    expect "--source efi with real Apple files builds the package" 0 \
        "loads brcmfmac4364b3-pcie.apple,trinidad\*: 5 files in the EFI copy" "installed apple-bcm-firmware-$today-1" \
        -- with_env T_VFAT="$TEST_TMP/realesp" T_DMESG=brcmfmac4364b3-pcie T_BOARDS=trinidad hook_env build_efi_pkg 0 "" 4364
    pkg=$(find "$TEST_TMP/log" -name "apple-bcm-firmware-$today-1-any.pkg.tar.*" | head -1)
    n=$( [[ -n $pkg ]] && bsdtar -tf "$pkg" | grep -c '^usr/lib/firmware/brcm/.' || echo 0)
    [[ $n -gt 0 && $n == "${rec_n:-}" ]] && ok "  ...the same $n files as the Recovery route" \
        || bad "  ...$n files; the Recovery route gave ${rec_n:-none}"

    v() { hook_env verify_recovery_image "$USER" "$1/BaseSystem.dmg" "$1/BaseSystem.chunklist"; }
    mkdir -p "$TEST_TMP/img"/{sig,chunk,short,nocnk}
    # Signature: one byte of the last 256 (the RSA signature) changed.
    ln -s "$IMG/BaseSystem.dmg" "$TEST_TMP/img/sig/BaseSystem.dmg"
    cp "$IMG/BaseSystem.chunklist" "$TEST_TMP/img/sig/"
    sz=$(stat -c %s "$TEST_TMP/img/sig/BaseSystem.chunklist")
    printf '\x01' | dd of="$TEST_TMP/img/sig/BaseSystem.chunklist" bs=1 seek=$((sz - 10)) conv=notrunc status=none
    expect "changed signature byte: rejected" 1 'not signed by Apple' -- v "$TEST_TMP/img/sig"
    # Image: first 3 chunks (30 MiB), one byte changed in chunk 2.
    head -c 31457280 "$IMG/BaseSystem.dmg" > "$TEST_TMP/img/chunk/BaseSystem.dmg"
    cp "$IMG/BaseSystem.chunklist" "$TEST_TMP/img/chunk/"
    printf '\xa5' | dd of="$TEST_TMP/img/chunk/BaseSystem.dmg" bs=1 seek=15000000 conv=notrunc status=none
    expect "changed image byte: rejected" 1 'Invalid chunk 2: hash mismatch' -- v "$TEST_TMP/img/chunk"
    # Truncated: 15 MiB, so chunk 2 is short.
    head -c 15728640 "$IMG/BaseSystem.dmg" > "$TEST_TMP/img/short/BaseSystem.dmg"
    cp "$IMG/BaseSystem.chunklist" "$TEST_TMP/img/short/"
    expect "truncated image: rejected" 1 'Invalid chunk 2 size' -- v "$TEST_TMP/img/short"
    ln -s "$IMG/BaseSystem.dmg" "$TEST_TMP/img/nocnk/BaseSystem.dmg"
    expect "no chunklist: refused" 1 'chunklist is missing' \
        -- hook_env build_recovery_pkg sonoma 0 "$TEST_TMP/img/nocnk" 4364
    expect "no image at the path: refused" 1 'no BaseSystem.dmg' \
        -- hook_env build_recovery_pkg sonoma 0 "$TEST_TMP/work" 4364
fi

section "status (reads this system, changes nothing)"
expect "status runs without root" 0 '^T2 controller:' '^hook file:' '^from Recovery:' '^from EFI copy:' -- "$H" status

section "repository hygiene"
[[ -z $(find "$REPO/vendor" -name __pycache__ -o -name '*.pyc') ]] && ok "no __pycache__ in vendor/" \
    || bad "__pycache__ in vendor/"

summary
