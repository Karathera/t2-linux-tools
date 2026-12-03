# Vendored code

Third-party code that `t2-bcm-hook add --source recovery` runs. It's copied into this
repo and pinned, so it can be reviewed here, and an upstream change can't alter what
runs. None of it is firmware.

| File | From | Pinned at | License |
|---|---|---|---|
| `opencore/macrecovery.py` | [acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) `Utilities/macrecovery/` | tag `1.0.8`, commit `6fe4d15`, sha256 `3023a9b4…b17aff`, unchanged | BSD-3-Clause, `opencore/LICENSE.txt` |
| `t2linux/rename_firmware.py` | The Python inside `rename_firmware()` in [t2linux firmware.sh](https://wiki.t2linux.org/tools/firmware.sh) | [t2linux/wiki](https://github.com/t2linux/wiki) commit `11fc0a8`; firmware.sh sha256 `c1c1d8aa…059961e`. Code unchanged, header added | MIT, notice in the file header |

## What each one does

- **`macrecovery.py`** asks Apple's recovery server (`osrecovery.apple.com`) for a macOS
  Recovery image and downloads `BaseSystem.dmg` and its `.chunklist`. It checks every
  chunk of the image against the chunklist. It also checks the chunklist's RSA signature
  against Apple's public key, which is built into the script. So the image is verified
  even though Apple serves it over plain HTTP.
- **`rename_firmware.py`** reads `usr/share/firmware/{wifi,bluetooth}` from that image
  and writes a tar file with the file names the Linux `brcmfmac` and `hci_bcm4377`
  drivers expect (for example `brcmfmac4364b2-pcie.apple,maui-….bin`).

## Updating

1. Download the new upstream file and read the diff against the copy here.
2. Replace the file. For `rename_firmware.py`, keep the header and copy lines 29–351
   of firmware.sh, the body of its quoted `<<'EOF'` heredoc. Check that those line
   numbers still fit.
3. Update the commit and sha256 in the table above and in the file header.
