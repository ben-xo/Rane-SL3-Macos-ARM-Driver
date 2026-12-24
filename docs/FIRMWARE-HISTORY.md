# Firmware history

Every firmware Rane released for the box, where it came from, which one is best, and how owners were offered
it. It is the background to "Work toward the best available firmware" in `AGENTS.md`: the drivers and panels
build toward the best firmware Rane released, and offer the update to a box that runs older. The structure and the method are the same in the four Rane
drivers; each driver's block below is its own box's.

Facts only: versions, packages, dates and where they were found. The firmware itself, Rane's code and its keys
are not in this repository and never go in it (`CONTRIBUTING.md`, section 11).

## How it was found

- **The packages.** Every Rane driver package for the box that can still be found was downloaded and unpacked,
  Mac and Windows, without running or installing anything. Most come from inMusic's CDN
  (`https://cdn.inmusicbrands.com/rane/legacy-product-downloads/<file>`), which still serves Rane's legacy
  downloads; the file names come from Rane's download pages as the Wayback Machine kept them. Serato's
  installers that bundle Rane's drivers were read the same way.
- **The images.** Each package was searched for Rane's firmware images. An image was identified by its header:
  the product ID and the version it names, with its body's CRC checked. Images found more than once were
  compared by SHA-256, so the same build in two packages is known to be one build.
- **The dates.** The date on Rane's download page where the package was listed there; otherwise the newest file
  date inside it, marked "built". Rane's release notes inside the packages, Serato's release notes and Rane's
  knowledge base give the rest.
- **How owners were offered it.** Read from Rane's control panels (their strings and layouts) and from Serato's
  applications (which Rane functions they load), with Serato's and Rane's support pages.

## How to read the tables

- **Firmware:** the version the box reports (HID `0x01`) once it runs it. **Bold** is the best: the newest Rane
  released, and the one the driver builds toward.
- **Package:** Rane's name for the driver package that carries it, or the application that does.
- **Platform:** the system the package installs on.
- **Date, Source:** when it was released, and where that is known from.
- **Loader:** what runs in the box when it has no firmware to run, and the bootstrap Rane's software loads into
  it to write firmware. Neither is firmware an owner chooses; both are listed so a version seen in the driver's
  log can be placed.

<!-- per-device { -->
## The SL 3

### Every firmware Rane released

| Firmware | Package | Platform | Date | Source |
|---|---|---|---|---|
| 1.09 (reported) | none found | – | – | One owner's report (Serato forum, discussion 2027446, 2 Apr 2025): Rane's 2.0.1f2 control panel showed "Firmware Version 1.09" and offered 2.50. Perhaps what the first boxes shipped with in 2009; nothing confirms it, and Rane's driver 1.3.2f3 (Mar 2011) fixed "Firmware version not formatted correctly", so a misread can't be ruled out |
| 2.30 | Serato Scratch Live 2.1.0 | Mac, Windows | 12 Aug 2010 | Serato's notes: "Included SL 3 firmware update v2.30 … Please update your firmware from the Hardware tab on the setup screen." Inside Scratch Live itself; no package with it was found |
| 2.31 | Serato Scratch Live 2.2.0 | Mac, Windows | 13 Jan 2011 | Serato's notes: "New firmware for the Rane SL 3, version 2.31 … available on the setup screen" |
| 2.31 | SL 3 driver 1.3.2f1 | Mac | 20 Jan 2011 | Rane's notes: "Upgrade to latest firmware (2.31)". Not found itself; 1.3.3f1 below carries 2.31 |
| 2.31 | SL3 ASIO 1.3.0f11 (x86, x64), and its API kits | Windows | built 18 May 2011 | `SL3_Asio_x86_1.3.0f11.zip`, `SL3_Asio_x64_1.3.0f11.zip`, `RaneAsioSl3x86Ver1.3.0f11.zip`, `RaneAsioSl3x64Ver1.3.0f11.zip` |
| 2.31 | SL3 CoreAudio 1.3.3f1 | Mac | built 4 Feb 2013 | `SL3_CoreAudio_1.3.3f1.zip`, `Sl3-1.3.3f1.zip` |
| 2.31 | SL3 1.3.3f1 inside Serato Scratch Live 2.5 | Mac | 15 Jul 2013 | Scratch Live 2.5's installer (the same package) |
| **2.50** | SL3 CoreAudio 1.3.4f1 | Mac | built 18 Dec 2013 | `Sl3-1.3.4f1.zip`. Rane's knowledge base (Feb 2014): the SL 3 needs this update for Serato DJ 1.6, from the driver's control panel |
| 2.50 | SL3 ASIO 1.3.4f1 (x86, x64) | Windows | built 19 Dec 2013 | `RaneAsioSl3x86Ver1.3.4f1.zip`, `RaneAsioSl3x64Ver1.3.4f1.zip` |
| 2.50 | SL3 CoreAudio 1.3.5f1 | Mac | 5 Sep 2014 | `Sl3-1.3.5f1.zip` |
| 2.50 | SL3 ASIO 1.3.5f2, Rane's last for Windows | Windows 7 SP1 to 10 | 5 Sep 2014 | `RaneAsioSl3Ver1.3.5f2.zip` |
| 2.50 | SL3 CoreAudio 1.3.6f1 | Mac OS X 10.7.5 to 10.10.5 | 12 Dec 2014 | `Sl3-1.3.6f1.zip` |
| 2.50 | SL3 CoreAudio 2.0.0b3 | Mac | built 22 Mar 2016 | `Sl3-2.0.0b3.zip` |
| 2.50 | SL 3 CoreAudio 2.0.1f2, Rane's last; Serato DJ Pro 2.5.5 bundles the same package | Mac OS X 10.11.4 and later | 19 Jul 2016 (built 18 Jun 2016) | `Sl3-2.0.1f2.zip` |

Every 2.31 above is one build, and every 2.50 another, byte for byte. Scratch Live 2.3.0's notes (11 Aug 2011) also
name SL3 ASIO 1.2.0f20 and Core Audio 1.3.0f2, and Rane's notes list Core Audio 1.3.0b3 (Apr 2010) to 1.3.2f7 (Sep
2012); those shipped inside Scratch Live installers and weren't found. By Rane's notes they carry 2.31 or older.

### The best: 2.50

Firmware 2.50 is Rane's last for the SL 3. Every SL 3 package from Dec 2013 to Rane's last driver, 2.0.1f2, Mac and
Windows, carries it, and none carries anything newer. Unlike the SL 2's, it reached Windows too: Rane's last Windows
driver, ASIO 1.3.5f2, carries 2.50.

### The loader

- **No firmware:** a box whose EEPROM isn't marked bootable (after an update that didn't finish) enumerates as the
  EZ-USB's default device, with the same IDs and bcdDevice (`0x0000`) as the running firmware but no strings, and
  waits for a host to load code into it (inferred from the EZ-USB's documented behaviour; not seen on a box).
- **Rane's bootstrap: 2.25.** One build, 6,605 bytes, the same in every SL 3 package, Mac and Windows, 2011 to 2016.
  Rane's software loads it into a box with no firmware to write the firmware. It enumerates exactly as the firmware
  does, and answers HID `0x01` with 2.25 (measured).

### What owners were offered, and how

- **Scratch Live (to 2.5, 2013):** its own updater, an "Update Firmware" button in Setup > Hardware, shown when a
  Scratch Live release carried newer firmware for the box: 2.30 in 2.1.0, 2.31 in 2.2.0. From 2.3.0 (Aug 2011) Rane's
  drivers came with it; Scratch Live 2.5 still loads Rane's Sl3Api for the box's firmware version, and whether its
  later releases updated the SL 3 themselves isn't known. Scratch Live is a 32-bit Intel application, so it runs on
  no Mac this driver supports.
- **Rane's control panel (the System Preferences pane, 2011 to 2016):** the route from Rane after that. It is
  passive: an owner had to open it, from System Preferences or from a button in Serato's Audio tab. Its "Update
  Firmware" button turned active when the panel's embedded firmware was newer than the box's, and one click started
  the update. Unlike the SL 2's, the SL 3's panel has no boot-mode check and no automatic start. Driver 1.3.2f1 to
  1.3.3f1 offered 2.31; 1.3.4f1 and later offered 2.50. In 2025 an owner found it offering 2.50 to a box reporting
  1.09, with Serato "not prompting".
- **Serato DJ and Serato DJ Pro (to 2.5.5):** never offered firmware: they load none of Rane's firmware functions.
  They showed driver notices, and a button that opened Rane's control panel. Serato DJ 1.6 needed 2.50, by Rane's
  knowledge base.
- **This driver:** the SL 3 Control Panel opens on the update for a box on firmware older than 2.50, and opens at
  the end of a double-click install; `sl3panel status` flags such a box too.
  `Installer/Update-Firmware.command` (the panel's "Update Firmware…") writes 2.50 from Rane's 2.0.1f2 package with
  `sl3flash --update` (`tools/firmware/README.md`). On a running box it writes the EEPROM through the firmware's own
  commands (`0x17`, `0x02` for each block, `0x16`), so the route needs a firmware that has them:
  - from 2.31: proven, on a box (2.31 to 2.50);
  - from 2.30 and from 1.09: inferred, not proven. No image of either has been read; they go the same way only if
    they have those commands and enumerate as 2.31 does. A firmware without them can't be updated over USB: only
    a box with no firmware takes Rane's bootstrap, and getting there needs `0x17`. Then the EEPROM is written
    directly, with a SOIC-8 clip and a programmer;
  - a box with no firmware: Rane's bootstrap into its RAM, then the image. Rane's sequence, read, and tested on a
    stand-in only.
<!-- } -->
