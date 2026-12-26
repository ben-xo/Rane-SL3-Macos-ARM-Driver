<!-- per-device { -->
# Rane SL 3 — EEPROM recovery / un-brick guide

How to bring a box back when it won't enumerate — including the worst case, a
**bricked boot EEPROM** (the box never finishes enumerating: no vendor/product ID, and it
never recovers on its own).
Done once, on an SL 2, which has the same USB controller: a box with a bricked EEPROM was recovered this way. Not yet
tried on an SL 3: its EEPROM's part is inferred from the size its firmware reads, as no SL 3 has been opened for this
guide.
<!-- } -->

> The firmware itself is proprietary Rane/Serato code and is **not** included here. You
> extract it from **your own** copy of the official driver (see Step 1). The tools in
> this folder are our own.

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
- no/invalid EEPROM → the FX2 shows up as **a blank FX2, `04b4:8613`**, from its mask ROM

A brick = byte 0 is `0xC2` but the firmware body is garbage, so the FX2 boots nonsense
and never comes up. The fix is to rewrite the EEPROM with a correct image. A *corrupt
EEPROM* should be recoverable this way — the FX2's boot ROM is mask ROM and a bad image
can't damage it.

**Physical damage is another matter entirely:** the reflash procedure below is electrically
hazardous, and a wiring or voltage slip can destroy the FX2 or the board permanently. Read
the warning before you start.

<!-- per-device { -->
(An over-USB flasher, `sl3flash`, can program the EEPROM of a box that still enumerates — see
`README.md` in this folder. This guide is the direct EEPROM reflash, which doesn't
need the box to enumerate: it recovered a hard-bricked SL 2.)
<!-- } -->

---

## Which situation are you in?
Look for the box by its USB IDs, not by its name: a box with no firmware may have none.

```bash
ioreg -p IOUSB -l -w0 | grep -E '\+-o|"(idVendor|idProduct|bcdDevice)"'   # macOS
lsusb | grep -E '1cc5|04b4:8613'                                          # Linux
```

macOS prints each USB device with these numbers in decimal: vendor 7365 is `1cc5` (Rane), and vendor 1204 with
product 34323 is `04b4:8613` (a blank FX2).

<!-- per-device { -->
- **"SL 3", VID `1cc5`/PID `0001`: healthy, running its firmware.** Nothing to do. Its `bcdDevice` is `0x0000`, as it
  is with no firmware: the name is what tells the two apart.
- **No name, VID `1cc5`/PID `0001`: bootloader mode** (`C0`: identity only, no firmware). Run
  `Update-Firmware.command`, from the download, or use the SL 3 Control Panel's "Restore Firmware…". `sl3flash --update`
  should write the firmware over USB too — **or** reflash the EEPROM (below).
- **A blank FX2, `04b4:8613`: no or blank EEPROM.** `sl3flash --update --blank-fx2` should take it as the SL 3 over
  USB — **or** reflash the EEPROM (below). Any other device built on a blank FX2 shows up the same: use it only if
  you're sure it's the SL 3, and connect only that one.
- **A device with no VID/PID that never finishes enumerating: bricked** (`C2` + garbage). **Reflash the EEPROM
  directly** (below): USB recovery can't reach it.

Writing the firmware over USB hasn't been tried on an SL 3 with no firmware.

The direct-EEPROM reflash below writes the chip itself, whatever state the box is in. It comes at your own risk, as
there is a non-zero risk of damaging your hardware if you do not follow the procedure with care.
<!-- } -->

---

## Direct EEPROM reflash (Raspberry Pi + SOIC-8 clip)

> ⚠️ **Physically risky — read before you start.** Reflashing can fix a *corrupt
> EEPROM*, but you are clipping onto a live, fine-pitch chip and powering it yourself. An
> **electrical** mistake — 5 V instead of 3.3 V, a reversed or misaligned clip, a slipped
> probe shorting two pins, or leaving the box on USB while the Pi also powers it — can
> **permanently destroy the FX2 or the board, and no reflash can undo that.** Unlike a bad
> firmware image, hardware damage is not recoverable. Work unhurried on an unpowered board,
> and **double-check voltage, clip orientation, and that USB is unplugged before applying
> power** (full checklist under "Safety" below). If you're not comfortable doing this, don't.

### You need
- A Raspberry Pi (any with a 40-pin header; the GPIO I²C is **3.3 V**, which matches)
- A **SOIC-8 test clip** + jumper wires
<!-- per-device { -->
- Your own copy of one of Rane's SL 3 drivers for the firmware (`README.md` says where to get
  them): `RaneSL3_2.0.1f2.pkg`, or an `Sl3Api` binary from one
<!-- } -->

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

<!-- per-device { -->
Copy `pi/pi-eeprom.py` and `eeprom-image-sl3.bin` to the Pi.
<!-- } -->

### Step 3 — wire the clip (the box UNPOWERED — not plugged into USB)
The Pi powers the chip through the clip; never have USB and the Pi powering it at once.

<!-- per-device { -->
On the SL 3 the chip's place isn't confirmed: find the SOIC-8 EEPROM by the FX2.
<!-- } -->

| EEPROM pin | → | Pi header |
|---|---|---|
| 8 VCC | → | pin 1 (3V3) — **3.3 V, never 5 V** |
| 4 VSS | → | pin 6 (GND) |
| 5 SDA | → | pin 3 (GPIO2 / SDA1) |
| 6 SCL | → | pin 5 (GPIO3 / SCL1) |

<!-- per-device { -->
The pins are the same on every 24-series EEPROM in a SOIC-8 package: 1 A0, 2 A1, 3 A2,
4 VSS, 5 SDA, 6 SCL, 7 WP, 8 VCC. The SL 3's straps aren't confirmed: before clipping on, check
with a continuity probe: 7 WP to GND (writes enabled), 1 A0 to VCC and 2 A1, 3 A2 to GND
(address 0x51). Leave clip pins 1/2/3/7 unconnected.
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

<!-- per-device { -->
It writes and verifies only the image's bytes, from address 0: anything the box keeps in
the chip past the image is left as it was.
<!-- } -->

### Step 5 — test
Shut down / disconnect the Pi, **remove the clip**, then plug the box into USB. Confirm:
```bash
ioreg -p IOUSB -l -w0 | grep -iA6 rane      # macOS (system_profiler may be sandboxed/empty)
```

<!-- per-device { -->
You want **"SL 3"**, with the vendor name "Rane Corporation" — a box running its firmware, recovered.
<!-- } -->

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
<!-- per-device { -->
- `extract-sl3-firmware.py` — build `eeprom-image-sl3.bin` from your own driver copy
- `sl3flash.m` — the over-USB flasher (see `README.md` in this folder)
<!-- } -->

This guide is the same in the SL drivers that have one, but for its lines marked per-device (`tools/shared.txt`).
