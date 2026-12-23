# To test

What is still to run on hardware, as a plain list. Each item names where its result goes. Questions only a run
can settle stay in `docs/OPEN-QUESTIONS.md`; this list is the runs themselves.

## SL 3

### Timings
- [ ] The whole test kit (`Test-Kit.command`) with an SL 3, timed; then `Installer/README.txt`, `LEEME.txt` and
      `Test-Kit.command` give the time.
- [ ] `Diagnostic-Capture.command` with an SL 3 attached, timed (`docs/COMMUNITY-TESTING.md`, "Timings").

### The audio engine, on this Mac (USB 3)
- [ ] The SL 3's clock against nominal 44.1 and 48 kHz, in ppm, and the timeline tracker's phase error
      (`docs/SL3-AUDIO-ENGINE.md`, "Design", the clock).
- [ ] A validate run on the 1.5.1 branch: hwtest's glitch, restart and thru tests cover bug catalogue entries 43,
      44, 46, 47 and 48.
- [ ] Entry 38: what a clean stream's debug counters show (the packet count), with the debug build.
- [ ] Entry 40: `sl3dbg oldclock 1` during a stream; at the stop the log says how far the clock was from
      `currentMicroframeWithTime:`.
- [ ] Entries 50 and 51: `sl3dbg stall 100`, then `150`, during a stream: no "N ms not captured", no playback
      restart.
- [ ] Entry 60: unplug and plug in the SL 3 with coreaudiod's log open: no "the object is not valid".
- [ ] The input safety offset by a configuration change (`docs/SL3-AUDIO-ENGINE.md`, "Still open"): `sl3dbg
      cfgsafety 1`, `sl3panel safety 4` with an app holding the device idle.
- [ ] Shorter transfers or a smaller write guard, up to ~1 ms less output latency: a maintainer's build, measured
      with `rtlat` (OPEN-QUESTIONS ENG-03).

### On a USB 2 Mac (the 2010 MacBook Air)
- [ ] Glitch tests at the 6 ms input safety offset, idle and busy, at both rates (`docs/SL3-AUDIO-ENGINE.md`,
      the USB 2 part of the input safety offset).
- [ ] A 120 s glitch test at 6 ms under memory load (`memload`, both threads); and Serato DJ Pro 2.5.5 under
      that load.
- [ ] Entry 52: hwtest's restarts, with no "Capture enqueue refused".
- [ ] Entry 53: the short check: `sl3dbg stall 150` with no playback restart.
- [ ] Entry 58: `sl3panel safety 1.5`, then `sl3panel status` and the Control Panel's warning; then
      `sl3panel safety 6`.

### With Serato DJ Pro 2.5.5
- [ ] Entry 35: no thru burst at the mixer after a replug mid-stream or at Serato's launch, with timecode.
- [ ] Entry 45: Sl3Api's part: Serato opens each deck as it was left, over several launches.

### The box itself
- [ ] The right-hand channels 2, 4 and 6, each by itself through a loopback (OPEN-QUESTIONS BOX-05).
- [ ] The settle check after a slow DSP boot at connect, on firmware 2.31 (OPEN-QUESTIONS ENG-02).

### Firmware (maintainers only, as an approved run plan)
- [ ] How a box with no firmware enumerates (OPEN-QUESTIONS USB-01), and `sl3flash` restoring it (FW-02).
- [ ] `Installer/Update-Firmware.command`, and the Control Panel's "Update Firmware…" and "Restore Firmware…",
      writing a box end to end (FW-03).
