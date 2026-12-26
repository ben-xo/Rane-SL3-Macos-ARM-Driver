# Rane SL 3 — EEPROM recovery / un-brick guide <!-- per-device: the box -->

How to bring a box back when it won't enumerate — including the worst case, a
**bricked boot EEPROM** (the box never finishes enumerating: no vendor/product ID, and it
never recovers on its own).
Not yet tried on an SL 3: its EEPROM's part is inferred from the size its firmware reads, as no SL 3 has been opened for this guide. <!-- per-device: what is proven -->

> The firmware itself is proprietary Rane/Serato code and is **not** included here. You
> extract it from **your own** copy of the official driver (see Step 1). The tools in
> this folder are the driver's own.

## Background (30 seconds)
<!-- per-device { -->
The SL 3's USB controller is a **Cypress EZ-USB FX2LP**. It has no internal flash — its
firmware lives in an external **I²C EEPROM** at bus address **0x51**. Its part and its place on
the board aren't confirmed (inferred from the image size): the firmware reads up to `0x3FC2`, so
it holds at least 16 KiB (a 24LC128 or larger), and the FX2 boots a 2-byte-address EEPROM at 0x51.
<!-- } -->
At power-up the FX2 ROM reads EEPROM byte 0:
- `0xC2` → load firmware from EEPROM and run it → the box enumerates running its firmware
  (the healthy state)
- `0xC0` → identity only, wait for a host firmware download (bootloader mode)
- no/invalid EEPROM → FX2 falls back to its **mask-ROM default device `04b4:8613`**

A brick = byte 0 is `0xC2` but the firmware body is garbage, so the FX2 boots nonsense
and never comes up. The fix is to rewrite the EEPROM with a correct image. A *corrupt
EEPROM* is always recoverable this way — the FX2's boot ROM is mask ROM and a bad image
can't damage it. **Physical damage is another matter entirely:** the reflash procedure
below is electrically hazardous, and a wiring or voltage slip can destroy the FX2 or the
board permanently. Read the warning before you start.

(An over-USB flasher, `sl3flash`, can program the EEPROM of a box that still enumerates — see <!-- per-device: the flasher -->
`README.md` in this folder. This guide is the direct EEPROM reflash, which fixes every case
including a hard brick.)

---

## Which situation are you in?
Check the USB tree (macOS `ioreg -p IOUSB -l -w0 | grep -iA6 rane`, or `system_profiler
SPUSBDataType`; Linux `lsusb | grep 1cc5`):

<!-- per-device { -->
| What you see | State | Fix |
|---|---|---|
| "Rane SL 3", running its firmware | healthy | nothing to do |
| No name, `idVendor` 7365 and `idProduct` 1 (`1cc5:0001`) | C0: identity only, no firmware | `Update-Firmware.command`, or `sl3flash --update`, should write the firmware over USB |
| A blank FX2: `idVendor` 1204 and `idProduct` 34323 (`04b4:8613`) | no or blank EEPROM | `sl3flash --update --blank-fx2` should take it as the SL 3 over USB (see below) |
| A device with no VID/PID that never finishes enumerating | **bricked** (C2 + garbage) | **reflash the EEPROM directly** (below) — USB recovery can't reach it |

`ioreg` gives the IDs in decimal, as above. A box with no firmware has no name, so a search for "rane" finds
nothing. A running SL 3 has the same IDs, and `bcdDevice 0x0000` too: its name is what tells it.

`--blank-fx2` takes any FX2 with a blank EEPROM, whatever it belongs to: be sure it's the SL 3, and connect
only that one.

Neither has been tried on an SL 3 with no firmware. If they don't work, reflash the EEPROM (below).
<!-- } -->

The direct-EEPROM reflash below fixes *all* of these and is the surest route, but comes at your own risk, as there is a non-zero risk of damaging your hardware if you do not follow the procedure with care.

---

## Direct EEPROM reflash (Raspberry Pi + SOIC-8 clip)

> ⚠️ **Physically risky — read before you start.** Reflashing fixes a *corrupt EEPROM*
> reliably, but you are clipping onto a live, fine-pitch chip and powering it yourself. An
> **electrical** mistake — 5 V instead of 3.3 V, a reversed or misaligned clip, a slipped
> probe shorting two pins, or leaving the box on USB while the Pi also powers it — can
> **permanently destroy the FX2 or the board, and no reflash can undo that.** Unlike a bad
> firmware image, hardware damage is not recoverable. Work unhurried on an unpowered board,
> and **double-check voltage, clip orientation, and that USB is unplugged before applying
> power** (full checklist under "Safety" below). If you're not comfortable doing this, don't.

### You need
- A Raspberry Pi (any with a 40-pin header; the GPIO I²C is **3.3 V**, which matches)
- A **SOIC-8 test clip** + jumper wires
- Your own copy of one of Rane's SL 3 drivers for the firmware (`README.md` says where to get <!-- per-device: the driver to extract from -->
  them): `RaneSL3_2.0.1f2.pkg`, or an `Sl3Api` binary from one <!-- per-device: the driver to extract from -->

### Step 1 — build the firmware image (on a Mac, from your own driver copy)
<!-- per-device { -->
Give the extractor Rane's package, an `Sl3Api` binary, or a folder holding either:
```bash
python3 extract-sl3-firmware.py RaneSL3_2.0.1f2.pkg sl3-fw-out
```
It writes **`sl3-fw-out/eeprom-image-sl3.bin`** (0x38C0 bytes): the EEPROM's contents with the
boot byte `0xC2`, up to the phono sensitivities the box keeps at `0x3FC0`, which a write leaves alone.
It self-checks the Rane header, the CRC-32 and the known build's SHA-256.
<!-- } -->

### Step 2 — prepare the Pi (once)
```bash
sudo raspi-config nonint do_i2c 0      # enable the GPIO I2C bus
sudo reboot                            # /dev/i2c-1 appears after reboot
sudo apt install -y i2c-tools ; pip3 install smbus2   # (--break-system-packages if needed)
```
Copy `pi/pi-eeprom.py` and `eeprom-image-sl3.bin` to the Pi. <!-- per-device: the image -->

### Step 3 — wire the clip (the box UNPOWERED — not plugged into USB)
The Pi powers the chip through the clip; never have USB and the Pi powering it at once.

| EEPROM pin | → | Pi header |
|---|---|---|
| 8 VCC | → | pin 1 (3V3) — **3.3 V, never 5 V** |
| 4 VSS | → | pin 6 (GND) |
| 5 SDA | → | pin 3 (GPIO2 / SDA1) |
| 6 SCL | → | pin 5 (GPIO3 / SCL1) |

The pins are the same on every 24-series EEPROM in a SOIC-8 package: 1 A0, 2 A1, 3 A2,
4 VSS, 5 SDA, 6 SCL, 7 WP, 8 VCC.
<!-- per-device { -->
On the SL 3 the chip's place and straps aren't confirmed. Find the SOIC-8 EEPROM by the FX2,
and before clipping on, check with a continuity probe: 7 WP to GND (writes enabled), 1 A0 to VCC
and 2 A1, 3 A2 to GND (address 0x51). Leave clip pins 1/2/3/7 unconnected.
<!-- } -->

### Step 4 — flash it (on the Pi)
```bash
python3 pi-eeprom.py scan                    # expect 0x51
python3 pi-eeprom.py check                   # want "bus looks quiet"
python3 pi-eeprom.py read bricked-dump.bin   # keep a dump of the whole chip (confirms the brick)
```
<!-- per-device { -->
```bash
python3 pi-eeprom.py write eeprom-image-sl3.bin   # backup → quiet-gate → confirm → fast-fail → write → verify
```
<!-- } -->
`write` won't proceed unless the bus is provably quiet, makes a timestamped backup first,
aborts after the first page if the chip is write-protected or contended, and
full-verifies after writing. Worst case is a clean refusal, never a half-written chip.
It writes and verifies only the image's bytes, from address 0: anything the box keeps in
the chip past the image is left as it was.

### Step 5 — test
Shut down / disconnect the Pi, **remove the clip**, then plug the box into USB. Confirm:
```bash
ioreg -p IOUSB -l -w0 | grep -iA6 rane      # macOS (system_profiler may be sandboxed/empty)
```
You want **"Rane SL 3"**, running its firmware — a recovered box. <!-- per-device: the healthy box -->

---

## Safety / gotchas
- **3.3 V only.** Never put 5 V on the chip or the box's supply rail.
- **One power source.** The box off USB whenever the Pi is clipped on.
- **In-circuit contention:** powering the chip via the clip back-feeds the board rail and
  can wake the FX2 onto the bus. The `check`/quiet-gate catches this; if `write` keeps
  failing verify, **desolder the EEPROM** and program it on a breadboard (`--addr 0x50` if you
  strap A0 low there), then resolder.

## Don't re-brick it
A healthy reflash depends on a complete, verified write. `pi-eeprom.py` guards this:
it refuses to write unless the bus is provably quiet, backs up the current contents first,
fast-fails if the first page doesn't take, and full-verifies after writing — so the worst case
is a clean refusal, never a half-written chip. If verify ever fails, re-run `write` (it's
idempotent); if it keeps failing, desolder the EEPROM and program it on a breadboard.
`pi/test-pi-eeprom.py` (`make pitest`) checks these guards on the host, against a simulated chip.

## Files here
- `pi/pi-eeprom.py` — read / write / verify the boot EEPROM from a Pi (safety-gated); its device block gives the
  box's chip size, image length and write page
- `extract-sl3-firmware.py` — build `eeprom-image-sl3.bin` from your own driver copy <!-- per-device: the extractor -->
- `sl3flash.m` — the over-USB flasher (see `README.md` in this folder) <!-- per-device: the flasher -->

This guide is the same in the SL drivers that have one, but for its lines marked per-device (`tools/shared.txt`).
