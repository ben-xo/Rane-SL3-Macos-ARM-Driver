# Rane SL 3 firmware tools

Everything for getting firmware onto a Rane SL 3. The SL 3's USB controller (a Cypress EZ-USB FX2)
has no internal flash: its firmware, the 8051's code and the program for the box's DSP, lives in
an on-board I2C EEPROM, which the box boots from at every power-up. If the EEPROM is marked not
bootable (a firmware update that didn't finish) the box comes up as the EZ-USB's default device,
with the SL 3's vendor and product IDs but no strings and no audio. A healthy box runs as "SL 3"
and answers firmware version 2.50.

Every firmware Rane released for the SL 3, where each came from, and how owners were offered it:
[`docs/FIRMWARE-HISTORY.md`](../../docs/FIRMWARE-HISTORY.md).

The firmware is Rane's and is **not** included here. You extract it from **your own** copy of
Rane's SL 3 driver, `RaneSL3_2.0.1f2.pkg`, with `extract-sl3-firmware.py` (Rane's Mac packages from
1.3.4f1 to 2.0.0b3 carry the same images, and serve as well); `.gitignore` keeps the extracted images
out of the repository. (Serato DJ Pro 2.5.5 carries that package among its
resources and offers to install it when an SL 3 is connected.) Rane's own download of it,
`Sl3-2.0.1f2.zip` (whose `Sl3.pkg` is the same package, byte for byte; 228,447 bytes, SHA-256
`e6558b7d8c95148a9629a0c2a70dfb8e4dd0351fb03c43b158304a08f1617264`), is no longer on rane.com. inMusic,
Rane's owner, serves it at <https://cdn.inmusicbrands.com/rane/legacy-product-downloads/Sl3-2.0.1f2.zip>,
and the Internet Archive keeps a copy of Rane's own,
`https://web.archive.org/web/20170721213635id_/http://dj.rane.com/files/product-downloads/Sl3-2.0.1f2.zip`:
the same bytes.

## The easy way: `Installer/Update-Firmware.command`

The script in the download (in Spanish, `Español/Actualizar-Firmware.command`) does the whole job:
it finds `Sl3-2.0.1f2.zip` in `~/Downloads` or downloads it from inMusic's servers, or failing that from
the Internet Archive (using only a zip with the SHA-256 above, whichever it came from; if both fail, it
opens the first link for a browser to fetch),
extracts the firmware, installs it for `sl3flash` (asks for administrator approval), checks the box with
`sl3flash --check` and asks before writing. It runs from the download (which carries
`tools/firmware` beside it), with the package's `/usr/local/bin/sl3flash`, or from `Installer/` in a
checkout, with the checkout's own `make flash` build if there is one. The SL 3 Control Panel carries
it too, with the extractor and the install helper: its "Update Firmware…" button and "Restore
Firmware…" (for a box with no firmware) open it in Terminal. A box on firmware older than 2.50 opens
the panel on the update, in a view the size of its notices; audio keeps working, and "Not Now" shows
the full panel, whose firmware row, in red, keeps the button.

## Writing it over USB, with `sl3flash`

`sl3flash` programs the EEPROM through the box's own USB command interface, as Rane's driver did:

- **a running box** directly (a firmware update);
- **a box with no firmware** after first loading Rane's bootstrap, a small EEPROM writer, into its
  RAM over EP0 (the EZ-USB `0xA0` request). The bootstrap then enumerates exactly like a running
  box (it answers version 2.25) and is programmed the same way.

The commands go through this project's HAL driver, so the driver must be installed. Only the
image's 0x38C0 bytes are written; the phono sensitivities the box keeps at 0x3FC0-0x3FC2 are left
alone. Before writing, `sl3flash` saves the whole EEPROM to `sl3-eeprom-backup-<date>.bin` in the
current directory. It verifies every block as it writes and the whole image afterwards, and only
then marks the EEPROM bootable (`0x16`); if anything fails before that, the box keeps running until
it is power-cycled, and running `sl3flash --update` again finishes the job. It doesn't write firmware older
than the box is running, or, for a box on the bootstrap, older than the build of Rane's its EEPROM
still holds (boxes in the field run 2.31; Rane's 2.0.1f2 driver carries 2.50), unless given
`--force`. Nor does it write an image older than Rane's last firmware (2.50) unless given `--force`:
an update is where a box should go, not an older firmware. It writes only Rane's known images, and loads only Rane's bootstrap, unless given
`--force`, and asks before it changes anything unless given `--yes`.

It does only what it's told to by name, one action per run: `--update` writes the firmware; `--check`
says what `--update` would do and changes nothing; `--backup-only` saves the EEPROM to a file and never
writes it. (On a box with no firmware, `--backup-only` first loads Rane's bootstrap into the box's RAM to
read the EEPROM, asking first: that changes the box's state until it is power-cycled, but not its EEPROM.
So `--yes` and `--force` go with `--update` or `--backup-only`, never `--check`.) With no action,
`sl3flash` prints its usage and does nothing.

The protocol is in `docs/SL3-COMMANDS.md` ("Firmware storage and update", and the ⚠ commands).

**Tested on hardware: updating a running box.** An SL 3 was updated from firmware 2.31 to 2.50
(2026-11-17): backup saved, 454 blocks written and checked, the image read back and matched, `0x16`,
the box back answering 2.50; `sl3dump --verify` then matched Rane's image, and the phono sensitivities
were kept. Keep a SOIC-8 clip and a programmer at hand: a box that no longer enumerates at all can only be
recovered by writing the EEPROM chip directly (from `eeprom-image-sl3.bin`, or from the backup `sl3flash`
saved): **`RECOVERY.md`**, not yet tried on an SL 3; tools: `extract-sl3-firmware.py`, `pi/pi-eeprom.py`.

## Usage

```bash
tools/firmware/extract-sl3-firmware.py RaneSL3_2.0.1f2.pkg          # into sl3-fw-out/
sudo tools/firmware/sl3-firmware-install.sh sl3-fw-out/sl3_*_firmware.bin
make flash dump
./sl3dump sl3-eeprom-before.bin     # a backup of a running box's EEPROM
./sl3flash --check                  # check the images and the box; change nothing
./sl3flash --backup-only            # save the EEPROM to sl3-eeprom-backup-<date>.bin; never writes it
./sl3flash --update                 # write the firmware if the EEPROM doesn't already hold it (asks first)
./sl3dump --verify sl3-fw-out/eeprom-image-sl3.bin   # independent check of a running box's EEPROM
```

`sl3flash` reads the images from `/Library/Audio/Plug-Ins/HAL/SL3Device.firmware` (where
`sl3-firmware-install.sh` puts them), or from `--firmware DIR`. It needs no root. Stop any audio
on the SL 3 and quit sl3panel, the SL 3 Control Panel and Serato first: they talk to the box
through the same driver channel.

## Files
- `extract-sl3-firmware.py` — de-obfuscate the firmware out of your own copy of Rane's Sl3Api
  (from the package, the expanded package, or the binary); checks the Rane header's length and
  CRC-32 and the SHA-256 of the known build. Produces the final image and the bootstrap (for
  `sl3flash`) and `eeprom-image-sl3.bin` (for `sl3dump --verify`, or the chip).
- `sl3flash.m` — the over-USB flasher.
- `RECOVERY.md` — writing the EEPROM chip directly, with a SOIC-8 clip and a Raspberry Pi, for a box that no longer
  enumerates.
- `pi/pi-eeprom.py` — safety-gated read / write / verify of the EEPROM from a Pi; `pi/test-pi-eeprom.py` checks
  its guards against a simulated chip (`make pitest`).
- `sl3-firmware-install.sh` — install firmware images next to the HAL driver for `sl3flash`.
- `test-sl3flash-args.sh` — `sl3flash`'s argument rules, on a build that stops after parsing them, so it
  reads no image and touches no device (`make flashargstest`).
- `rane-attached.sh` — the check that no Rane USB device is attached, failing closed (it also stops when
  the USB device tree can't be read), for any script that exercises more of the flasher than its
  read-only `--check`: such a script sources it before building or running anything, and refuses while a box
  is attached. `Update-Firmware.command` doesn't: it's the tool for updating an attached box.
  `test-rane-attached.sh` tests the check against a stand-in `ioreg` (`make flashargstest`).
- `test-sl3flash-unknown-image.sh` — `sl3flash --update` refuses an image that isn't Rane's known build
  without `--force`, tested with a copy of the installed image changed on the fly (nothing of Rane's is
  committed), on a build whose box is a stand-in. It runs `--update`, so it sources `rane-attached.sh` first
  and runs only with no Rane device attached (`make flashimagetest`). It keeps what it prints in
  `build/flashimagetest-<date>-<time>.txt`.
- `test-sl3flash-standin.sh`, `test-sl3flash-standin.m` — every way out of `sl3flash`, on a build whose box
  is a stand-in (`make flashstandintest`); it refuses while a Rane device is attached, and keeps what it prints in
  `build/flashstandintest-<date>-<time>.txt`. `test-fx2flash-standin.h` and `test-fx2flash-standin.inc.m`, the same in
  the SL 2's, are its box with no firmware, for loading the bootstrap.

Outside this folder: `tools/sl3dump.m` reads the EEPROM of a running box over USB (backup and
verify), and `tools/SL3Passthrough.{h,m}`, shared by both tools, sends commands to the box through
the HAL driver.

## Licensing
The firmware is proprietary Rane / Serato code, extracted only for interoperability with hardware
you own. Do not commit the extracted images or redistribute them — supply your own copy of the
official driver.
