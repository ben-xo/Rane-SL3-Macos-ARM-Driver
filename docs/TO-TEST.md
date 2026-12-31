# To test

What is still to be tested on a box, as a plain list. When a run tests an item, take it off here, and put what
it found where the item points. Questions a tester's run answers have their own IDs in `docs/OPEN-QUESTIONS.md`;
the items here name them. This is the only place for "still to test": the READMEs, the installer, the kit, the
panels, the tests' output and the source state what the driver does (`docs/PHRASES.md`, "What is still to be
tested").

## SL 3 <!-- per-device: the devices -->

<!-- per-device { -->
### Setups

- More Macs, macOS versions, USB ports and hubs (SYS-01), and more Intel Macs (SYS-02).
- The right-hand channels 2, 4 and 6, each by itself through a loopback (BOX-05).
- A USB 2 Mac (the 2010 MacBook Air): glitch tests at the 6 ms input safety offset, idle and busy, at both rates;
  a 120 s glitch test at 6 ms under memory load (`memload`, both threads), and Serato DJ Pro 2.5.5 under that load
  (`docs/SL3-AUDIO-ENGINE.md`, the USB 2 part of the input safety offset).
- On that Mac: hwtest's restarts with no "Capture enqueue refused" (bug catalogue entry 52); `sl3dbg stall 150`
  with no playback restart (entry 53); `sl3panel status` straight after a connect: "Early Read" not "not judged yet"
  (entry 55); `sl3panel safety 1.5`, then `sl3panel status` and the Control Panel's
  warning, then `sl3panel safety 6` (entry 58).

### The driver

- The SL 3's clock against nominal 44.1 and 48 kHz, in ppm, and the timeline tracker's phase error
  (`docs/SL3-AUDIO-ENGINE.md`, "Design", the clock).
- A validate run on the 1.5.1 branch: hwtest's glitch, restart and thru tests (bug catalogue entries 43, 44, 46,
  47 and 48).
- The settle check after a slow DSP boot at connect (firmware 2.31): the driver's "had lost the decks' routing: put back"
  line, with the routing and the rate put back. So far it has done so after a Mac sleep.
- What a clean stream's debug counters show, the packet count among them (bug catalogue entry 38).
- The clock read from frame numbers on a box (`sl3dbg oldclock 1`; bug catalogue entry 40).
- `sl3dbg stall 100`, then `150`, during a stream: no "N ms not captured", no playback restart (bug catalogue
  entries 50 and 51).
- A replug with coreaudiod's log open: no "the object is not valid" line (bug catalogue entry 60).
- A connect, an unplug and replug, and a stream's start: no "was refused" line in the driver's log (bug catalogue
  entries 85 and 86).
- A box that restarts while streaming: its clients start again (bug catalogue entry 65).
- Serato DJ Pro 2.5.5 and `sl3apitest` with this Sl3Api, and `tools/lifecycle.sh`'s listen step (bug catalogue entries
  69 and 83).
- The input safety offset by a configuration change, the device staying listed (`sl3dbg cfgsafety 1`;
  `docs/SL3-AUDIO-ENGINE.md`, "Still open").
- The Control Panel while a box is plugged in: "The SL 3 isn't ready" shows for no more than a moment while the
  driver lists it.
- The Control Panel's About box, on macOS 12 and on a newer one: the app's version, and its link opens the project's page.
- The Control Panel's button beside a warning, on macOS 12 and on a newer one: it opens the warning's explanation with the
  mouse, from the keyboard (with Keyboard navigation on) and with VoiceOver, and the explanation stays open as a count
  climbs.
- Input counted by its cause (bug catalogue entry 87), with the debug build: with a good cable, over the longest run, and
  after a sleep, `sl3panel status` says "Input Damaged : none" and no stream's stop logs "packets that failed". With
  `sl3dbg errpkts 20` in a stream, damaged goes up by one, and the stop logs 20 packets; with `sl3dbg lose 50`, missed goes up
  by one; neither adds to late. After an unplug in mid-stream, the stop's line, if there is one, counts none of the
  packets the unplug failed.
- With Serato DJ Pro 2.5.5 and timecode: no thru burst at the mixer after a replug mid-stream or at Serato's
  launch (bug catalogue entry 35); Serato opens each deck as it was left, over several launches (entry 45).
- Shorter transfers or a smaller write guard, for up to ~1 ms less output latency (ENG-03).

### The flasher

- How a box with no firmware enumerates (USB-01), and `sl3flash` restoring it (FW-02); it can't be produced but by
  an interrupted update.
- `Installer/Update-Firmware.command`, and the Control Panel's "Update Firmware…" and "Restore Firmware…", writing
  a box end to end (FW-03).
- The update to 2.50 from 2.30, and from 1.09, on an owner's box: `sl3flash --check` first, then the update in an
  approved run plan. Only the update from 2.31 has run (`docs/FIRMWARE-HISTORY.md`, "What owners were offered, and
  how").

### The tests themselves

- macOS's question about the microphone, on a user account that hasn't been asked: `make hwtest` and the test kit announce
  it, wait, and carry on once it's allowed; whether it stays on screen after the first stream gives up (180 s on a
  tester's Mac); and its buttons' names, in English and Spanish.
- The same, refused: both say so, and how to allow it.
- `tools/mic.sh`'s `mic_status` on macOS 12: one of its four answers, not "not known".

### Timings

- The whole test kit, on an SL 3 (`docs/COMMUNITY-TESTING.md`; README.md gives none until then).
- `Diagnostic-Capture.command` with an SL 3 attached (`docs/COMMUNITY-TESTING.md`, "Timings").
<!-- } -->
