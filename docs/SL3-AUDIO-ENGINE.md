# SL 3 audio engine: low-latency streaming design, measurements and bug catalogue

This document describes how the SL 3 HAL plug-in (`plugin/SL3Device.m`) moves audio between CoreAudio and the
box, and how it handles the box coming and going and talking to clients (Serato, Rane's control panel). The
driver is the SL 2 driver's engine (pepeleedj/Rane-SL2-Macos-ARM-Driver, `docs/SL2-AUDIO-ENGINE.md` there)
with the SL 3's hardware in its place: the design, the reasoning and the SL 2's bug catalogue apply as they
stand, and this document gives the SL 3's differences and its own catalogue. The SL 3's protocol is in
`docs/SL3-COMMANDS.md`.

> **Fixing a playback or capture bug? Start here.**
> 1. Build and install a debug driver: `make install DEBUG=1`, and the test tools: `make latency`.
> 2. Connect a stereo loopback cable from Left Deck Out to Left Deck In (channels 3 and 4), with the Left deck's
>    LINE/PHONO switch on **LINE** (`tools/latency/README.md`).
> 3. Run `tools/latency/restartcheck.sh` and `tools/latency/dptest.sh 60`. Both print PASS or FAIL. The driver's
>    counters should read as in [Testing](#testing).
> 4. Reproduce stalls and errors on demand with `tools/latency/bin/sl3dbg` (stall the USB queue, error capture
>    packets), and read the driver's log with `tools/latency/logq.sh`.
> 5. The [bug catalogue](#bug-catalogue) gives each past bug's symptom and regression test; the SL 2's
>    catalogue covers the shared engine.

## Results

Measured on an SL 3 running firmware 2.31, through one USB hub, with a loopback cable from Left Deck Out L
to Left Deck In L (channel 3, line level), debug build, `make hwtest ARGS="--loopback"` (2026-11-17):

| SL 3 | IO buffer | Unreported latency | Est. DVS round trip | Glitches |
|---|---|---|---|---|
| 48 kHz | 32 / 45 / **48** / 64 frames | 3.0 ms | 7.8 / 8.4 / **8.5** / 9.1 ms | — |
| 48 kHz | 128 / 256 / 512 frames | 3.0 ms | 11.8 / 17.2 / 27.8 ms | none in 30 s idle and 30 s with every core busy (`dptest.sh`) |
| 44.1 kHz | 32 / 45 / 48 / 64 frames | 3.1 ms | 8.1 / 8.7 / 8.8 / 9.5 ms | — |
| 44.1 kHz | 128 / 256 / 512 frames | 3.1 ms | 12.4 / 18.3 / 29.9 ms | none in a 10 s check |

48 frames at 48 kHz is Serato's IO buffer for the SL 3, so Serato DJ Pro gets an **8.5 ms** DVS round trip.
The early read's least margin was 1.17 ms at the 1.5 ms input safety offset, through a 20 ms completion
stall. Glitches were seen in two 30 s runs out of about twenty (18 and 101, residuals 0.01–0.19 against a
0.4 tone) while other work ran on the Mac, with every driver counter clean (no late writes, nothing
unscheduled, sent − captured within 2, no early-read differences); they couldn't be reproduced with
every core busy, during a full rebuild, or after click tests, and a later 8-minute hwtest run was clean.
Their cause is open; nothing the driver measures moved.

The box runs with no `0x37` heartbeat: 30 s glitch tests at full level, decks on USB audio throughout.

**Confirmed on the hardware** (one SL 3, 2026-11-17; debug build unless stated):
- **On firmware 2.31**: the round trip at every IO buffer from 32 to 512 frames at both rates, the latency
  to report, the early read's margin, that the box takes predicted OUT packet sizes (sent − captured within
  2), no heartbeat needed, the packet sizes (5/6 frames at 44.1 kHz; 6 at 48 kHz with about 0.5% of 5s and
  7s as the box corrects its clock), the channel order (a loopback on each deck: 1 = Aux L, 3 = Left Deck L,
  5 = Right Deck L, each with an 11.8–11.9 ms round trip at 128 frames and a clean 20 s glitch test).
- Each deck's LINE/PHONO report (`0x38`; the box doesn't debounce, so readings can flicker for ~0.2 s while
  a switch moves), unplug and replug idle and mid-stream (every deck back on thru, volume and mute kept,
  coreaudiod unaffected), every deck switched to USB and back through Sl3Api.
- **The settle check after a Mac sleep**: the USB suspend turned the box's yellow light off, and after the
  wake the driver logged "a deck was on USB audio with nothing streaming: back to thru" and "the box was at
  44100 Hz: set to 48000 Hz", as the 2.31 firmware's DSP boot predicts. `make hwtest` has a step for it
  (skipped while something holds a PreventSystemSleep assertion, as Internet Sharing does).
- **The release build** (`make install`): on firmware 2.50 the box-only tests pass, a 60 s glitch test is
  clean, the round trip at 48 frames / 48 kHz is 8.6 ms (the debug build's), and it logs no `DBG` lines.
- **A 30-minute soak**: a tone through the loopback for 1798.8 s at 48 kHz, IO buffer 512, firmware 2.50, one
  USB hub: 0 glitches, 0 level drops, 0 HAL overloads, 0 timestamp gaps and 0 input dropouts. The release
  build was 1.4.0 from before its code review's fixes; no later build has had a soak.
- **Firmware 2.50**: the box tested was updated from 2.31 with `sl3flash` (verified against Rane's image,
  phono sensitivities kept). On 2.50 the full `make hwtest ARGS="--loopback"` passes, 24 of 24 (the same
  round trips as on 2.31: 8.5 ms at 48 frames / 48 kHz; the Mac sleep step included), and the `0x39` thru
  report arrives.

**No stale audio at stream start** (entry 30, fixed; an SL 3 on firmware 2.50 through two USB hubs, a Mac
with an Apple M5 Pro (Mac17,9) on macOS 27.0.1, 2026-12-02): before the fix (the 1.4.0 driver), every
silent stream after one that played a tone began with some of it: 10–11 frames in 10 of 10 at 48 kHz,
6–11 frames in 5 of 5 at 44.1 kHz. With the first capture transfer discarded, debug build: `startcheck`
0 of 10 at each rate; 40 two-second streams at each rate all clean, sent − captured max 1–2 frames, no
odd packets; the round trips at every IO buffer size within 0.1 ms of the table above; `make hwtest
ARGS="--loopback --no-physical"` 20 of 20. Release build: the same `hwtest` 14 of 14 (the debug-only
tests skipped), with the same round trips; and the full `make hwtest ARGS="--loopback"`, physical steps
included, 19 of 19 (each deck's LINE/PHONO switch, thru and the rate after a Mac sleep, replugs idle
and mid-stream, volume and mute kept across a replug).

For comparison, the same engine on the SL 2 (loopback Left Deck Out L to In L, line level, 44.1 kHz unless
noted):

- **Unreported latency** is the delay beyond what the HAL's timestamps account for, found by playing clicks
  and locating them in the captured input (`tools/latency/rtlat.c`).
- **Estimated DVS round trip** adds the HAL's own per-cycle gap (safety offsets and IO buffers). It
  approximates input jack → application → output jack, for an application that responds in the same IO cycle.

| SL 2 driver | IO buffer | Unreported latency | Est. DVS round trip | Glitches under load |
|---|---|---|---|---|
| Baseline, before the latency work | 128 frames | 76 ms | ~105 ms | — |
| Deep schedule + early capture read, measured | 128 frames | 2.9 ms | **12.2 ms** | none in 10 min, idle and all cores loaded |
| Deep schedule + early capture read, measured | **64 frames** | 2.9 ms | **9.3 ms** | none in 150 s with six x264 encodes running |
| Deep schedule + early capture read, 48 kHz, release build | 64 / 128 frames | 2.8 ms | **8.9 / 11.6 ms** | none in a 30 s check, idle |
| Deep schedule + early capture read, release build: Serato's 1 ms | **45 frames** | 2.8 ms | **8.3 ms** | none in 60 s idle and 150 s with six x264 encodes |

The two boxes come out within a few tenths of a millisecond of each other: the SL 3's own part of the round
trip (its FIFOs, DSP and converters) is 73–74 frames at either rate.

**Serato's "USB buffer size" is the CoreAudio IO buffer size.** Serato DJ Pro (2.5.5, from its code) turns
the setting into frames, rounded to the device's alignment (Serato's description of the SL 3 gives 48 frames,
at 48 kHz, the only rate it uses for the SL 3), and sets `kAudioDevicePropertyBufferFrameSize` through
PortAudio, restarting its stream. It tells neither Sl3Api nor the box. So it is the "IO buffer" in the tables
here, which counts twice in the round trip; the input safety offset (counted once) is separate from it.

## Background

What macOS does with any box is in `docs/PLATFORM.md`: the HAL's timeline, how late USB completions can be, and the
platform facts worth knowing. This is the SL 3's own USB side.

- The SL 3 is a USB 2.0 high-speed device with isochronous endpoints: OUT 0x06 (asynchronous) and IN 0x82
  (implicit feedback). Both have `wMaxPacketSize` 126, which is 7 frames of 18 bytes (6 channels of packed
  24-bit samples) per 125 µs microframe; at 44.1 kHz the box sends 5 or 6 frames a microframe, at 48 kHz 6.
  On a full-speed (USB 1.1) link the box offers only its HID interface, and there is no audio.
- The driver uses `IOUSBHostPipe` transaction-list transfers of 8 packets, which is 1 ms each.
- *Implicit feedback* means the box tells the host how many frames to send by how many it sends: OUT
  packet sizes should follow IN packet sizes. Linux's `snd-usb-audio` runs the box this way too, the OUT
  sizes copied from IN: playback and two-deck DVS in Mixxx had no glitches "so far" [reported: #2,
  firmware 2.50].

## Design

### 1. Timeline clock (`clk_*`)

Its code is `plugin/engine/clock.inc.m`, and following the box's clock `plugin/engine/clock-track.inc.m`, the same in
the four Rane drivers, which `plugin/SL3Device.m` includes.

- **The timeline is a line:** sample `g_clk_sample` at host time `g_clk_host`, advancing one sample every
  `g_clk_tpf` host ticks.
  - It starts when streaming starts and never jumps.
  - It is published under a sequence lock, because `GetZeroTimeStamp` reads it on the HAL's IO thread.
    Readers on the IO thread are bounded: after 64 tries they use the last good copy rather than spin.
  - A period boundary once given to the HAL keeps its host time, whatever the line's rate does since (`clk_zero`, entry 43).
- **`clk_track` keeps it on the box's clock.** Every 2048 captured frames it re-anchors the line where it is,
  so the line stays continuous. It sets the rate to the box's measured average plus a correction that pulls
  the line onto the box's real captured-frame count over 2 s. (On the SL 2, which runs about −105 ppm
  against nominal 44.1 kHz, the tracker holds the phase error under 2 frames.)
- **Times are bus times.**
  - A capture transfer's frame number gives its time on the bus, through a (microframe, host time)
    reference from `currentMicroframeWithTime:` (on macOS 12 to 15, which don't have it, from when
    `frameNumberWithTime:`'s number changes: entry 40). This is refreshed at most every 0.5 ms and read through a
    bounded sequence lock (`dp_ref_*`; `usb_frame_time` and `dp_frame_at` convert both ways).
  - Completion `timeStamp`s are not used. They record when the stack processed the transfer, which can be
    many ms after the bus.
  - The `frameNumberWithTime:` and microframe counters were checked to agree.

### 2. Capture

- **Placement on the timeline:**
  - The first captured frame goes at the timeline position matching its bus time (`g_cap_base`). Every
    later frame follows it contiguously in the input ring.
  - Capture publishes how far it has written (`g_cap_head`). ReadInput reads the ring at the HAL's input
    sample time, and returns silence for any position capture has not written yet, or wrote so long ago that
    the ring may have wrapped over it. A late capture therefore costs a short gap, never old audio.
- **Frames the host doesn't receive are filled with silence.** The box clocks a frame of audio whether or not
  the host gets it. An errored packet, or USB frames with no capture request queued (see below), are filled
  with silence at the box's measured rate (carrying the fraction of a frame to the next fill) and counted as
  captured. The ring, the clock tracker and the playback steering then all count what the box clocked.
- **A stream's first capture transfer (1 ms) is discarded.** When capture starts (alternate setting 1),
  the box's FX2 commits two IN packets of its buffer's stale contents itself (90 and 108 bytes, 5 and 6
  frames; `docs/SL3-COMMANDS.md`, "Audio streaming"): the end of the previous stream's audio, which
  clients would hear again at the start of the next stream. The driver selects alternate setting 1 at
  every stream start; Rane's kext selects it once, when it loads. On the SL 4, whose FX2 does the same, a
  packet of an odd length or one longer than the transfer asked for (`kIOReturnOverrun`) sometimes
  follows within the same millisecond. The timeline is placed on the first live packet after that, by
  its bus time, so the discard doesn't add latency (measured unchanged on the SL 3 and SL 4). Throughout a
  stream, a packet that isn't whole frames within one frame of the nominal count (5 or 6 at 44.1 kHz,
  5–7 at 48 kHz) is treated as errored and filled with silence at the nominal size (`cap_bytes_live`),
  the frame counts Rane's kext takes as audio; the early reader leaves such a packet to the completion.
  Entry 30 below.
  - So is each transfer after it until one is whole: eight packets that came, are live audio and were written
    (`cap_packet_written`). At most 16 in all (`CAP_START_MAX`), after which the stream starts with what there is, as on a
    connection that damages every transfer. A normal stream starts from its second transfer. Its code is
    `plugin/engine/capture-start.inc.m`, the same in the four Rane drivers. Entry 90.
- **Capture survives a long completion stall.** Each of the capture transfers is re-queued from its own
  completion: 256 (`CAP_NXF`), so a stall up to about 250 ms loses nothing. A request refused for a frame more than 64
  ahead waits until it is 64 ahead (`CAP_FAR`). After a stall longer than the queue, the next frame has passed: the request is re-anchored
  `DP_START_LEAD` frames ahead of the bus, and the frames skipped are filled when the next completion
  arrives (logged as "Capture: N ms not captured").
- **ReadInput doesn't wait for completions (the early read).**
  - [early-read.html][early-read] shows it in an interactive diagram: GitHub shows the page as code, so download it and
    open it in a browser.
  - Completions are delivered late: capture handlers ran at most 1.5 ms after their frame's bus start
    99.99% of the time, but up to 7.6 ms idle, and 12–18 ms with the Mac swapping
    [measured on an SL 2]. An input that waited for them would need a safety offset that long, and a longer
    stall would still leave a gap.
  - The data itself is on time. The controller writes each packet into the transfer's buffer during the
    packet's own microframe: measured, every packet was in memory before its microframe ended, with
    heap and `ioDataWithCapacity:` buffers alike [measured on an SL 2; that the data is there before the
    completion, on an SL 3 too].
  - So ReadInput, on the HAL's real-time IO thread, reads the packets that have arrived since the last
    completion out of the queued buffers and places them in the ring itself (`cap_read_early`), once
    their microframe has been over for one more microframe (a packet can be caught part-written during
    its own).
  - A packet's frame count is only reported with its completion, so each buffer is filled from a template
    before it is queued, and the early reader finds where the written part of a packet ends by counting
    the bytes at the end of its slot that still match the template. Each 24-bit sample slot in the
    template holds `0x7EPPPP` or `0x81PPPP`: the top byte alternates between the ends of the range from
    channel to channel and from frame to frame, and the low 16 bits are the sample's position in the
    buffer plus one. The top bytes stay one step in from full scale, so audio clipped at `0x7FFFFF` or
    `0x800000` doesn't match them. A whole frame of real audio matching it would need all six channels
    at alternating near-full-scale values, at the exact values for that position; silence, ordinary
    audio, clipping and test tones don't come near. (Simulated: silence, a sine, full-scale noise and a
    clipped square wave, 200 000 packets each, gave no miscounts; full-scale noise put 0.3% of packets
    on the off-boundary path.) The SL 2 marks with `0xFF` and counts frames by the pad byte of each
    sample, which is always 0 there; the SL 3's samples are packed in 3 bytes, with no pad.
  - If the written part ends on a frame boundary, that is the frame count. If not (a frame caught
    part-written, or the last frame's last bytes happen to match the template, which takes a channel-6
    sample just short of full scale), the packet is counted from the kernel's `completeCount` if the
    kernel has filled it in, or left to the completion. A packet
    with no frames is left to the completion (missing or errored), as is one the kernel has already marked
    errored in the transaction list, which it updates in our array 0–2 ms after the microframe, or one
    whose `completeCount` disagrees with the template.
  - The early reader starts from the completions' progress (the next USB frame, and the timeline position
    of its first frame) and places frames where the completion will. The completion stays in charge: it
    writes the same frames again and keeps the clock tracking, steering, meters and silence fills. If it
    placed frames differently, the early reader's position for that frame no longer matches and it
    starts again from the completion's.
  - A buffer is tagged with its USB frame while queued and 0 while it is refilled. The early reader checks
    the tag before and after each packet, so a refilled buffer never reaches the ring.
- **The input safety offset is 1.5 ms by default.** Measured on the SL 3 (firmware 2.31): the least margin was
  1.17 ms idle and 0.75 ms over long runs, through a 20 ms completion stall with no gap. The SL 2's figures:
  - On the SL 2, with the early read, the least margin (how far ahead of the read the captured frames
    reached) was the offset less about 0.35 ms idle, and less 0.75–0.9 ms under load. At 1 ms the margin
    under load fell to 0.23 ms; at 1.5 ms it stayed 0.6–0.73 ms (5 min idle, 5 min all cores busy, six
    x264 encodes). The margin depends on the Mac's USB controller and on the settle time, not on the box.
  - It is a setting (`sl3i`, 0.5–20 ms; the SL 3 Control Panel and `sl3panel safety <ms>` set it), kept in
    the plug-in's storage, which the HAL keeps across restarts.
  - The HAL only reads safety offsets when it sets the device up, so the setting changes only with nothing
    streaming. The driver then takes the device out of the device list for half a second, which sets it up
    again (`relist_device`). The value the property reports changes only at that moment, so it is always
    the value the HAL is using.
- **Where the early read doesn't work, the driver says so.**
  - Each stream judges the early read once it has a second of capture and ReadInput has asked for half a
    second of it (`early_read_judge`; an app that only plays doesn't read input, and leaves it unjudged).
    It works if it placed frames, and the completions placed at most 5% of the transfers it read from
    differently. It counts transfers, not frames, because one errored packet can shift hundreds of the frames
    after it. This needs no signal at the inputs: silence is all zero bytes, distinct from the marks.
  - If it doesn't work (a USB controller that copies the data in only at completion, or a box that writes
    its packets differently from what the marks expect), the driver logs it and reports it in the status,
    and the SL 3 Control Panel asks for an
    input safety offset of 8 ms, which covers completion delivery. The driver doesn't change the setting by
    itself: applying it takes the device out of the device list for a moment, which apps holding it idle
    (or the system's default output) would see as the device going away. Changing the setting has the next
    stream judge afresh. `sl3dbg noearly 1` *(debug)* switches the early reader off to test this.
- **On a USB 2 (EHCI) controller the driver chooses a longer offset by itself: 6 ms, and reads only finished packets early**
  (`g_late_input`). Only older Macs have one; every other Mac keeps 1.5 ms.
  - An SL 3 on a 2010 MacBook Air with macOS 12.7.6, at this offset: every hands-on test, the test kit and Serato DJ Pro
    2.5.5 passed, with the early read off [measured, 2026-12-17]. The figures below are an SL 2's.
  - It is decided when the box is opened, from the controller's class in the registry (`AppleUSBEHCI` among the box's ancestors),
    before the device is listed. So no app sees it change, and nothing changes while a stream runs. If the box
    opens only at a retry, the device is set up again then.
  - A setting somebody chose comes first. Setting the driver's own value gives the choice back to it.
  - Measured with an SL 2 on a 2010 MacBook Air with macOS 12.7.6, 40 s tests, idle and busy, at both rates: 2 ms, 13 to 31
    glitches; 4 ms, 1 to 5; 6 ms, none. Without the early read the offset covers how late macOS delivers each 1 ms transfer,
    which doesn't depend on the box.
  - What load it takes, at 6 ms [measured with an SL 2: the same Air, the debug build, a 128-frame buffer, a glitch test on a loop
    while each load ran, 20 s per load at 6 to 12 ms and 120 s at 6 ms, 2026-12-18]: idle, one or
    both cores busy, and `log show` run over and over gave no input glitch. A load saturating memory bandwidth (both cores, 3.3 to
    3.5 GB/s) gave about 2 brief glitches a minute, now and then with a stall of 57 to 131 ms. 8, 10 and 12 ms did no better: the
    glitches come from rare long stalls in completion delivery, which no offset a DJ would accept covers, so 6 ms stays. Serato in
    REL hears such a glitch as a dropout and a small lasting slip (the DVS test on the same Air). The stalls are macOS's, not the
    box's, so the SL 3 is expected to take the same [inferred]. The user docs therefore say only what was measured: heavy
    background work on an older Mac can cause brief input dropouts; close other apps while playing. Not measured: Serato itself
    under these loads, and any other kind of load (disk, other USB traffic, graphics), so the user docs give no examples of one.
  - The fill template can't give a packet's length there. A packet is written in whole 64-byte blocks, and the rest of its last
    block holds audio of earlier packets (where it could be traced) [measured with an SL 2], so one that ends inside a block reads
    as longer than it is (entry 89). Every SL 3 packet does: 90, 108 or 126 bytes. Going by its marks alone, about 70% of the
    frames the SL 2's driver placed there at 48 kHz were wrong.
  - So ReadInput takes a packet only once the kernel has finished it, with the kernel's count (`cap_frames_ready`): with the SL 2,
    up to about 0.8 ms after the packet's microframe ends. Each of its samples must have replaced its mark too. A completion
    handler started late no longer makes a gap: with the SL 2, stalls of 20 and 60 ms (`sl2dbg stall`) made none, and the least
    margin at 6 ms was 5.0 ms. The glitches under load above were measured with the early read off. None of this has been
    measured with an SL 3 there yet.
  - Each stream is judged there too, by the frames placed differently alone: over 5% of transfers, and the early read is off
    until the box is connected again, which the log says. The offset allows for that.
- **Input health is reported.** The status (`sl3s`) carries the offset in use, the early read's judgement,
  how often input came too late to use since the device was set
  up (the box connected, or the offset changed: what is late at another offset says nothing about this one),
  how often the Mac missed input since the box connected, and when it last did (input that never
  came, which no offset helps), how often input was damaged on the way, and when it last was, and how many USB hubs the box is behind
  (its ancestors in the I/O Registry that are USB devices). The SL 3 Control Panel warns about the early
  read, and about damaged, missed and late input, and shows the hub count. A high-speed hub
  adds no latency that matters here (it forwards packets within microseconds, inside the 125 us
  microframe schedule); the SL 2's figures were measured through two.
- **Input that goes wrong is counted by its cause.** The HAL gets silence for all of it, but the cure differs:

  | Cause | What happened | How the driver knows |
  |---|---|---|
  | Late | it came whole, after the HAL had asked for it | ReadInput came up short, and the completion then placed a good packet there |
  | Missed | the Mac didn't collect it | a gap in the USB frames captured, or a packet that failed with an error of the Mac's own |
  | Damaged | it was damaged or lost on the way | a packet's status (`docs/PLATFORM.md`, "What a failed input packet's status means") |

  - ReadInput can't tell why it came up short, so it only notes where the input stopped, in one atomic step
    (`cap_fault_short`). The completion that places that frame decides (`cap_fault_late`): a good packet was late; silence
    the driver put there itself was damaged or missed, and is counted as that alone, with the good frames behind it that it
    held up.
  - Each cause counts at most once a second, so "3 times" means the same for each: a brief fault, which a person hears as
    one, counts once, and a constant one keeps climbing. The log has every gap, and at a stream's stop one line with the
    packets that failed, by status.
  - A failed packet counts only once a good one follows it: an unplug can fail the requests still queued, and that is no
    fault of the cable. The stream's start doesn't count either (input is late only once playback has started and capture
    has caught up with ReadInput), nor what is unresolved when a stream stops.
  - An SL 3 with nothing to send doesn't look damaged: it answers with an empty packet, which came whole and isn't
    counted (docs/SL3-COMMANDS.md, "Audio streaming"). Its firmware (2.31 and 2.50) switches the capture endpoint off only
    when the Mac selects setting 0, and before it leaves the bus: for `0x1a` or `0x1b`, or with the USB power gone [read].

**Where the code is.** The counts by cause (`cap_fault_*`, `cap_count`) are `plugin/engine/capture-faults.inc.m`, the same in the four Rane
drivers, which `plugin/SL3Device.m` includes.

The completions' progress, which the early reader reads (`cap_prog_*`, `pfc_get`), is `plugin/engine/capture-progress.inc.m`,
the same in the four Rane drivers, which `plugin/SL3Device.m` includes.

The samples, both ways, are `plugin/engine/samples.h`, the same in the four drivers: `plugin/SL3Mix.h` sets the SL 3's
format, `SAMPLE_S24` (a packed 24-bit integer, 3 bytes, low byte first, no pad byte), and includes it. `sample_out`
clips each playback sample to full scale (a NaN to 0), rounds it to 24 bits and stores its three bytes;
`cap_frame_to_float` scales each captured sample to a float (the SL 3's samples break no assumption it counts). The
format is fixed when the driver is built, so the IO thread makes no call or branch for it.

### 3. Playback: deep schedule with late writes (`dp_*`)

Its USB frame clock (`dp_ref_*`) is `plugin/engine/frame-clock.inc.m`, and its start and steering (`dp_start`,
`dp_track_capture`) `plugin/engine/playback-start.inc.m`, the same in the four Rane drivers, which `plugin/SL3Device.m`
includes.

**The approach.**
- 256 transfers of 1 ms are kept queued ahead (`DP_SLOTS`), on USB 3 and EHCI controllers alike, in buffers from
  `-[IOUSBHostObject ioDataWithCapacity:]`, zero-filled when submitted. A slot whose
  request the controller refuses for a frame more than 128 ahead (`DP_FAR`) gives the frame back and stays out for the
  rest of the stream, so the schedule is as deep as the controller allows.
- WriteMix writes each sample straight into the queued transfer that will carry it, while that transfer is
  still at least 1 USB frame (1 ms, `DP_WRITE_GUARD_FRAMES`) from starting.
- Completions only queue new transfers at the far end of the schedule. So a stall in completion delivery does
  not interrupt the audio unless it outlasts the queue: about 250 ms at small IO buffers (the 256 ms queued, less how far
  ahead the HAL writes, about two IO buffers plus the safety offset).

**Why late writes work.**
- The controller reads a transfer's buffer when the transfer starts, not when it is submitted. Apple DTS
  describes this as the intended use of the isochronous API (developer forums thread 853369), while noting
  that exactly when a controller reads the buffer is implementation-specific.
- It was verified on the SL 2: 59,473 transfers were written 1–2 frames before their start, with 0 missed,
  and the tone written into them came through continuously. It is the Mac's controller that reads the
  buffer, so the same holds for the SL 3; `dptest.sh`'s `late` and glitch counts confirm it.

**The schedule ring.**
- `g_dp_sched[1024]` (`DP_SCHED_N`) is indexed by USB frame. For each queued frame it holds the timeline position of its
  first sample, each packet's sample offset, its cumulative sent count and its buffer.
- An entry is published, with its frame number as a sequence-lock tag, only after its enqueue succeeds.
- WriteMix finds a sample's frame by estimating from the **newest published frame** (`g_dp_newest`) and
  stepping. It takes no locks and makes no IOKit calls.

**Timing budget.**
- A schedule's first frame (`dp_anchor`) carries the timeline position `DP_OUT_LATENCY_MS` (1.5 ms) before
  that frame's start. Every sample then plays 1.5 ms after its timeline position.
- The HAL writes each sample `DP_OUT_SAFETY_MS` (2 ms) ahead of "now". Together these 3.5 ms cover the up-to-
  1 ms span of positions within a frame plus the 1 ms guard, leaving 1.5 ms of margin for a late IO thread.

**Packet sizes.**
- Sizes are fixed when a transfer is queued, up to 256 ms before it plays, so they cannot be copied from
  capture packets.
- They are predicted from the clock tracker's rate and steered so that the cumulative frames sent through
  each USB frame stay `DP_RESERVE` (2) ahead of the cumulative frames captured through it (`dp_track_capture`,
  over about 1 s): the box's playback reserve, which a stream's first packets carry as silence (entry 47). The
  captured count includes silence-filled frames (see Capture).
- The SL 2 accepts predicted sizes. The sent − captured difference stays within ±2 frames of the reserve. Rane's SL 3
  kext copied each capture packet's size to the next OUT packet; the SL 3 accepts predicted sizes too
  (measured on firmware 2.31 and 2.50: sent − captured within 2, `dptest.sh`).

**Refusals and recovery.**
- A refused enqueue publishes nothing. Its timeline positions move to the next frame, so the audio stays
  continuous, and it is not counted as sent, so the steering makes up the frames the box missed.
- A slot is never lost: after 4 refusals it is retried 2 ms later.
- If the schedule runs dry, it re-anchors 8 frames ahead of the bus (`DP_START_LEAD`). That only happens
  when it reaches less than 4 frames ahead (`DP_DRY_LEAD`), after a stall of nearly the schedule's length.

**Several clients.**
- When a second application plays to the device, the HAL calls WriteMix from more than one IO thread in
  turn. The calls never overlap and never repeat a timeline position: each carries the full mix for its
  stretch.
- So WriteMix overwrites; it does not mix. This was measured on the SL 2 with Serato and a second client
  playing together, and both were heard.

**Stream start and stop.**
- Each stream has a generation number (`g_stream_gen`), bumped when it starts and when it stops. Every USB
  completion and retry carries the generation it was queued in and does nothing once it has moved on, so
  work left over from a stopped stream never touches the next one.
- `dp_stop` switches the schedule off and waits for any WriteMix still inside `dp_write`.
- `usb_release_audio` aborts the pipes, waits for the USB queue (`dispatch_sync`), and aborts them again:
  a handler that checked the generation just before the stop can queue one more transfer after the first
  abort, and nothing can queue one after the wait. It then frees the buffers and pipes **on the USB
  queue**, so no completion handler is still using them, then puts the interfaces back to alternate
  setting 0 and destroys them. The playback and capture buffers come from their interfaces'
  `ioDataWithCapacity:` (`dp_alloc`, `cap_alloc`) and keep them claimed until they are freed; the
  capture buffers are freed only once the early read is out of them (`cap_release`). Every failure path
  of `usb_open_all` uses the same function.

### 4. Reported properties

| Property | Value |
|---|---|
| Output device latency | 1.5 ms and 2 samples (the box's playback reserve, entry 47) |
| Output safety offset | 2 ms |
| Input device latency | 44 frames (measured on the SL 3) |
| Input safety offset | 1.5 ms (the default setting; 8 ms recommended where the early read doesn't work) |
| Output stream latency | 32 frames |
| Input stream latency | 0 |
| Zero-timestamp period | 16384 frames |

The output latency and safety offsets come from the design (the 1 ms transfers and write guard, and the 2 samples of
reserve). The input
device latency is the SL 3's own, from `rtlat`: the box adds 73–74 frames beyond the output latency, so with
the output stream's 32 frames the input device reports 44. The total, 144 frames at 44.1 kHz and 150 at
48 kHz, is a few frames over the measured, on the safe side: 140 at 44.1 kHz, and 138–139 and, at 48 kHz, 143–146
without the reserve's 2.

### 4a. Output volume (`vol_*`)

Its code is `plugin/engine/volume.inc.m`, the same in the three SL drivers, which `plugin/SL3Device.m` includes after
the SL 3's own sizes and tables (`kVolNames`, `kVolObjs`, the level range).

The SL 3 has no known volume control of its own: Rane's software sets no level, and among the control bytes
the box passes to its DSP none is known to be a level (bytes 4 and 6 of each deck's block, 0–127, power-up
value 96, are unidentified; worth testing). So, as on the SL 2, the driver scales the samples itself: a
master **Output Volume** and **Output Mute**, which the menu-bar slider and the volume keys use, and a
**volume for each of the six output channels**, shown per channel in Audio MIDI Setup. All run from −64 to
0 dB, with the bottom silent. The slider follows CoreAudio's standard volume curve (its "2 over 1" transfer
function: the slider position is the square of the level's position in the dB range), as the Mac's built-in
output and Apple-driven USB interfaces do, so half-way is about −19 dB and each volume-key step is about 2 dB near the top and 3 dB around the middle.
The steps get coarser towards the bottom, where the last one goes from −48 dB to silence, as on the
Mac's own outputs. A channel's gain is the master's times its own; without the master the volume
keys would move only channels 1–2, the Aux deck.

- **Where:** in `ProcessMix`, on the mix of all clients, just before WriteMix. It adds no buffering and moves
  no timing. At 0 dB, unmuted, no sample is touched. A change of level ramps over 5 ms for the full range.
- **Every client follows it, Serato included.** The HAL saves the volume and mute per device and sets them
  again when the device reappears.

### 5. Sample-rate changes

- Rates change through `RequestDeviceConfigurationChange` / `PerformDeviceConfigurationChange`.
- `0x31` from a client over `sl3h` to the other supported rate is routed the same way: the box only gets it
  from Perform, so the HAL's rate and the box's change together.
- The zero-timestamp seed is bumped, so the HAL resyncs.
- **48 kHz by default**, as Rane's driver set it, and the rate Serato DJ Pro 2.5.5's description of the SL 3
  asks for. The chosen rate is kept in the plug-in's storage. The firmware resets the box to 44.1 kHz at
  power-up, though one box on 2.50 read 48 kHz before any `0x31` ("Still open"), so the driver sets the rate
  at every connect, whatever the box comes up at.
- The box is set to the device's rate at connect and at every stream start, and the settle check
  (`rate_reconcile`) sets it back if it is found at another.

**Where the code is.** The rate policy is `plugin/engine/rate.inc.m`, the same in the four drivers: on the SL 3 the
host owns the rate (`RATE_BY_BOX 0`).

### 6. Connect, disconnect and status

- **The device is listed only while a box is attached, once its first open has settled.** The plug-in's device
  list, owned objects and UID lookup include the device only then: once `connect_box` has opened the box, or tried
  every time and failed (a box that won't open is still listed, and its status says it isn't connected), so the HAL
  sets the device up with what the open learnt, such as the controller's input safety offset. `hal_sync` tells the HAL
  (`PropertiesChanged`) whenever the listing differs from what it was last told (`g_hal_listed`). A box with no
  firmware running keeps the device listed from its arrival, so clients can read `boot_mode` from the status.
- **A box with no firmware** (its EEPROM marked not bootable, after an unfinished firmware update) enumerates
  as the EZ-USB's default device with the same vendor and product IDs, and the same `bcdDevice` (0x0000), as
  the running firmware: the SL 2's test (`bcdDevice` 0x0100 vs 0x0000) can't tell them apart. Only the
  firmware's descriptors carry strings, so the driver treats a box with no product string as having no
  firmware (`loader_if_no_strings`, in its row of the box table) and never opens it. (Inferred from the EZ-USB's behaviour; not observed.)
  Rane's firmware loader (the bootstrap, loaded by `sl3flash` onto such a box) enumerates exactly like the
  firmware and answers `0x01` with 2.25: the driver reports it as boot mode, sends it nothing at connect, and
  won't stream from it.
- **Opening the box at connect**, as on the SL 2: open once and keep it; look again for the HID interface
  every 100 ms for up to a second; retry a refused first open. A step refused once that interface is open (a pipe,
  clearing its halt, a buffer, the first read) ends the open and undoes it, so the next try starts from scratch
  (`usb_open_hid`; entry 85).
- **At connect, with nothing streaming,** the three decks are put on analogue thru, or as before a replug
  mid-stream, and the box is given the driver's rate. (The box powers up with every deck on USB audio on USB
  power alone (input PD4 high), and with the Aux deck on USB audio and the Left and Right decks on thru on
  external power (PD4 low) [read: `0x2274`, table `0x242C`; docs/SL3-COMMANDS.md, "Control bytes"]. One box
  powered up the second way [reported by an SL 3 user, #2]; its power source wasn't stated, but the
  firmware gives that routing only on external power.) The routing goes as soon as the HID pipes are open and the
  firmware version (`0x01`) shows the box isn't running Rane's firmware loader, before the rest of the
  status: the loader enumerates exactly like the firmware, so only its version tells them apart. Then the
  link speed is checked (`0x0a`): at full speed the log says so.
- The decks' policy below is `plugin/engine/deck.inc.m`, the same in the three SL drivers. A deck's command comes from the
  box's facts (`deck_write`: on the SL 3, `0x33` to its output-source byte, 8 + 6 per deck, 0 for thru and 1 for USB
  audio). The SL 3's `0x39` report gives every deck at once (`DECK_REPORT_ALL`), so a change the driver has only half
  made is held back from clients (`report_for_clients`).
- **A settle check** runs 2 s after connecting and 4 s after the Mac wakes: the rate is sent again if `0x30` reports
  another (`rate_reconcile`); the box's reports are turned on again (`0x36`), streaming or not, in case the try at
  connect was lost; and with nothing streaming the control bytes are read (`0x32`) and any deck whose routing differs
  from what the driver knows (`g_routing_known`: what it set, or what a client set through it, caught by `deck_catch`;
  not the box's reports, which also come from its DSP starting up) is put back. Each correction is logged.
- **The decks' thru is set at two moments only** (`g_decks_set`). The first stream to start takes the decks off
  thru: to USB audio or, for Serato, to how it left them (entry 45). 1 s after the last one stops
  (`STOP_WAIT_MS`) they go back on thru. Nothing in between changes them: a second client, one of two stopping,
  a stop shorter than that second, a rate change or a replug. What the DJ or an app sets meanwhile stays (entry 46).
- **Status.** At open the driver enables the box's unsolicited reports (`0x36`; the box clears this at every
  enumeration and drops reports raised while it is off), then reads the control bytes (`0x32`) and the
  overload flags (`0x35`). The reports keep them current: `0x38` each deck's LINE/PHONO switch (one physical
  switch per deck), `0x39` each deck's output source and the external-power input, `0x34` the six overload
  flags. The `sl3s` status carries them per deck, in the box's order Aux, Left, Right.
- **Unplugging while streaming.** The stream stops (nothing is sent to the box), and the client count is
  reset: the device leaves the HAL's list, and a client using it again after a replug sends a new StartIO.
  Observed on an SL 2: the HAL does send a StopIO shortly after the device disappears; it is logged and ignored.
  If a client was streaming, each deck's thru state is remembered: a box back within 30 s gets that
  routing at connect and at the next stream start, and goes back on thru if no stream starts within 5 s.
- **StartIO fails** (`kAudioHardwareNotRunningError`) when no box is attached or the box can't be opened, rather than
  running a timeline with no box behind it.

**Where the code is.**

How the driver reads the HID IN pipe is `plugin/engine/hid-rules.inc.m`, the same in the four drivers: a refusal is
0xFD to 0xFF (`reply_refused`; the SL 3 sends only 0xFF); the awaited reply is its command or a refusal with its tag, or
a rejection while an EEPROM write (0x02) is awaited (`reply_is_awaited`); and a report that isn't is the box's own when
its tag bytes [1..3] are zero (the SL 3's) or 1C C5 00 (the other boxes') (`report_is_boxs`), else a reply that came
too late.

What the driver reads from a box it has just opened is `plugin/engine/hw-status.inc.m`, the same in the four drivers:
the version first (`hw_read_version`: 0x01, and `version_is_loader` for Rane's firmware loader), then
`refresh_hw_status`: the USB link (0x0a), the serial string, the USB ports (0x45, which the SL 3 doesn't have: its
firmware answers it, as any command it doesn't have, with 0xFF at once, so `port_a` and `port_b` stay 0, and nothing is
logged), and on a box running its firmware the reports turned on (0x36) and the state it reports (`box_read_state`:
the control bytes, 0x32, and the overload flags, 0x35).

Every read and write of a USB buffer goes through a second mapping of its memory, the driver's own (`iobuf_map`,
`plugin/engine/io-buffer.inc.m`, the same in the four drivers, and in their firmware flashers). On macOS 12 to 14 the
kernel takes the buffer's own mapping out of the process as the box goes, before the driver hears of it: a use of `bytes`
or `mutableBytes` after that crashes the driver. The driver's own stays until it lets go of it (`iobuf_unmap`), and the
requests are still given the buffer itself. Entry 91.

Closing the box and telling the HAL the device list changed (`usb_release_hid` to `notify_device_list_changed`) is
`plugin/engine/usb-close.inc.m`, the same in the four drivers. What a USB device is to the driver comes from the box
table, `plugin/engine/models.inc.m`: one row per model (the SL 3 has one), with its product ID and name, no bcdDevice
test (0x0000 with its firmware running or not), a box with no product string taken as having no firmware
(`loader_if_no_strings`), and the version Rane's loader answers (2.25); `svc_model`, `svc_kind`, `svc_name`,
`usb_match_pid` and `version_is_loader` read it. The box arriving and leaving, the settle check after
connecting and after a wake, and setting the device up again for a new input safety offset (`connect_box`,
`on_usb_added`, `on_usb_removed`, `settle_check`, `on_power`, `relist_device`) are `plugin/engine/lifecycle.inc.m`, also
the same in the four drivers. (`take_other_model` is for a driver of several models: the SL 3's has one
model.) Its part for the decks and the rate at connect (`box_before_open`, `box_connected`), the
decks at an unplug (`box_leaving`, `box_left`) and what the settle check checks (`settle_box`) is
`plugin/engine/deck.inc.m`. A removal knows the device the driver has open by its registry entry ID (`g_dev_regid`, set when the
device is opened and cleared when it closes), which a terminated service still has, so it needs no lock. A box that is
attached but not running its firmware is one state: the device is listed in boot mode, the box gets no routing, no rate
and no settle check, and isn't streamed from. It is recognised from USB before it is opened (`svc_kind`: a box with no
firmware, whose descriptors have no strings, which is never opened), or from its version once it is open
(`version_is_loader`: Rane's firmware loader, the RAM-loaded EEPROM writer, which enumerates exactly like the firmware
and answers 2.25; `g_loader_open`). The hot-plug notifications, the scan of what is attached and the search for the box
to open all use one matching dictionary (`usb_matching`: the SL 3's vendor and product IDs); as it starts, the driver
logs each SL 3 that search finds ("USB at start: sees Rane SL 3 (1cc5:0001), bcdDevice 0x0000", with ", in its loader"
after a box with no firmware, as the SL 3's bcdDevice doesn't tell it), or that it finds none.

The shared code also handles boxes with two USB ports (`TWO_PORTS`, `port_report`, `other_computer_left`); the SL 3 has
one.

### 7. The HID path for clients (`sl3h`, `sl3s`, `sl3q`, `sl3m`, `sl3i`, `sl3d`, `sl3t`, `sl3c`)

- **`sl3h`:** writing a 64-byte command sends it to the box and keeps the reply for the calling process; the
  next read returns it once, and a read never sends anything. The driver tags each request with its own
  sequence number and puts the client's tag back in the reply. Every command waits for its reply except
  `0x06`, which gets none; a reply of `0xFF` with the request's tag means the box refused the command. No
  opcode is blocked (Rane's software has no gate either), so EEPROM-writing commands can be sent: see
  `docs/SL3-COMMANDS.md`.
- **`sl3q`:** the box's unsolicited reports (`0x34`, `0x38`, `0x39`) and the driver's own events (`0x4F`:
  sample rate), kept in a ring of 256 with a read position per client process. The driver tells the HAL each time it
  queues one (`prop_notify`), so a client listening to `sl3q` reads it at once.
- **`sl3s`:** the status: the SL 2's fields (connected, streaming, rate, version, serial, LINE/PHONO and thru
  per deck, frame counts, boot mode, debug build, input health), then the SL 3's: the overload flags, the
  external-power input and the USB state. Fields are only ever added at the end. Its layout is `plugin/RaneStatus.h`,
  the same in the four drivers: the SL 2's bytes 0 to 135 (the SL 3's USB link and power supply among them, as 32-bit
  fields at the SL 2's places), then `status_layout` (`RANE_STATUS_LAYOUT`, 'RST1'), the box's own rate as it last
  said or was set to, the model's product ID, whether a stand-in runs, the open device's USB registry entry ID, the SL 3's
  overload flags at byte 160, and the damaged input. A client reads those only in a packet that long with that mark; the driver,
  Sl3Api, `sl3panel` and the Control Panel build from the one header and are installed together. The serial is the
  USB serial string, `SL3.01.00` on every SL 3 (the box has no per-unit serial). The driver tells the HAL when the box opens or
  closes and when its boot mode changes (`prop_notify`, after every store of those).
- `prop_notify` tells the HAL from a queue of its own, as the places these change often hold `g_mutex` inside a HAL
  call and the `sl3s` getter takes it; changes made before it is told share one call; and only while the HAL has the
  device listed (before then, and while it is out of the list, a client finds the change when the list changes). A
  phono sensitivity changing is told the same way (`PROP_SETTINGS`, `PROP_NOTIFY_SETTINGS`), for `sl3c`, and so is a
  deck's thru (`PROP_THRU`, `PROP_NOTIFY_THRU`), for `sl3t`. `sl3i`'s value in use is in the status, and `sl3d` is only written, by
  Sl3Api.
- **`sl3i`:** the input safety offset setting, in microseconds. Writing it is refused while a stream runs.
- **`sl3m`:** level meters per client process: the peak of each of the 6 inputs as captured and 6 outputs as
  sent (after the volume) since that client's last read.
- **`sl3d`:** Serato's decks. Sl3Api writes it inside Serato DJ Pro 2.5.5, when Serato reads a deck's output source
  (`ask_for_decks`). A write puts the decks back as Serato left them, from the plug-in's storage, unless a stream has
  already set them, and keeps them so when Serato's stream starts (`app_decks`; bug catalogue entry 45). A read returns 1
  from that write until the decks go back on thru, 0 otherwise.
- **`sl3t`:** the decks' thru. Reading it gives each deck's thru as the status has it, one byte a deck (1 analogue thru,
  0 USB audio), while the box is connected. Writing [deck, 1 or 0] sets that deck by hand, as a client's own command
  does: `deck_write` (its output-source control byte, with `0x33`), then `deck_manual` (entry 84). The status waits for
  the box's report. The driver tells the HAL when a deck's value changes (`deck_status`): the box's report, the driver's
  own setting. Refusals: no box or Rane's loader open (not running), a value not 2 bytes (bad size), a deck or value out
  of range (illegal), not taken (unspecified). The SL 3 Control Panel switches a deck through it, and listens to it so
  its switches follow a change made elsewhere at once; it reads the decks from the status. Serato and `sl3panel` send
  their own commands over `sl3h`, as with Rane's driver.
- **`sl3c`:** the phono sensitivities, the settings the SL 3 keeps itself, in its EEPROM (control bytes 3, 9 and 15;
  step n is 2.5 + 0.5·n mV). No report carries them, so the driver takes them from each `0x32` of its own
  (`note_controls`, the one place they are noted): at the open, in the settle check, and after any `0x33` that covers
  bytes 3, 9 or 15 and that the box took, a client's over `sl3h` (`covers_sens`) or one written through `sl3c`. Reading
  it gives one byte a deck, 0 to 15, while the box is connected, its firmware runs and they are known on this
  connection; the driver forgets them at the open (not at the close, so a close announces nothing), and a box that
  doesn't answer the open's `0x32` leaves them unknown. Writing [deck, step] sends one `0x33` to that deck's byte, then
  reads the control bytes again. The driver tells the HAL when one changes, or when they first become known on a
  connection. Refusals: no box or Rane's loader open (not running; a read is also refused while they aren't known), a
  value not 2 bytes (bad size), a deck or step out of range (illegal), not taken (unspecified). The firmware writes
  bytes 3, 9 and 15 to its EEPROM after any `0x33` where they differ from what it holds, the driver's own deck writes
  included: so a box whose EEPROM holds a step over 15 (which the firmware reads as 5) has 5 written there once. The
  SL 3 Control Panel reads and sets the sensitivities through it, and listens to it so its pickers follow a change made
  elsewhere (Rane's control panel, `sl3panel sens`) at once.
- **No heartbeat.** The driver doesn't send `0x37`. The OpenSL3 driver sent one every 100 ms, believing the
  box plays USB audio only while it gets one; the firmware has no watchdog or timer that could act on it,
  Rane's kext never sends it, and the same belief proved false on the SL 2. `make hwtest`'s glitch test runs
  with none. It is sent only when a client asks (Serato's hardware check, below).

### 8. Sl3Api (`tools/Sl3Api.m`)

- A replacement for Rane's `Sl3Api.framework` 2.0.1f2, the library Serato DJ Pro 2.5.5, Rane's "SL 3 Audio
  Control Panel" and its `Sl3SettingsService` load. Newer Serato versions don't load it.
- Every exported function matches Rane's (compared with its disassembly) in arguments, results and return
  codes: 0 ok, 1 the reply was for another command, 2 unknown parameter, 4 no box / no driver / no reply,
  8 a handle that isn't open or a bad argument. (Rane's Sl3Api has no separate "not connected" code: the
  SL2Api's 12 doesn't exist here.) Handles are 1, 2, 3… never reused; callbacks are per handle.
- It exports Rane's names and no others: the 26 C functions and five C++ functions of Rane's Sl3Api 2.0.1f2's API
  (`tools/api-exports/Sl3Api.txt`, from `nm -gU` of its x86_64 slice). `make api` checks each slice against that list
  (`tools/check-api-exports.sh`, shared with the other Apis).
- Serato 2.5.5 imports seven: `sl3_open` (once, when it sees the box on USB; it never calls `sl3_close`),
  `sl3_close`, `sl3_driver_timer` (its genuine-hardware check: an 8-byte `0x37` challenge, compared with its
  own computation; it ignores the return code and doesn't retry), `sl3_get_usb_port_status` (it reads only the
  first word), `sl3_get_audio_controls` and `sl3_set_audio_controls` (each deck's output source, one byte at
  offset 14, 20 or 8 for its decks Left, Right, Aux; byte = !thru), and `sl3_set_thrustate_callback`.
- Sl3Api listens, with no polling: to IOKit for the box's USB device arriving and going, as Rane's monitor thread did,
  and to the driver's `sl3q` and `sl3s`, which the driver says have changed (`prop_notify`). The box's reports are read
  when `sl3q` changes and passed to every open handle's callbacks on Sl3Api's own queue: `0x34` overload (6 bytes),
  `0x38` LINE/PHONO (3), `0x39` output sources (4). When the driver has a box open that the clients haven't been told
  of (also 20 ms after a first open), Sl3Api calls the port-status callbacks with `{1, 0}`, as Rane's
  `HandleDeviceConnected` does; `{0, 0}` ("gone") only when the USB device they were told of goes: a failed status read,
  a device-list change, a coreaudiod restart or the driver closing and opening the box again tells them nothing. It
  sends the box neither `0x45`, which the SL 3 refuses, nor `0x13`: Rane's Sl3Api sends neither.
- The handles, the driver's device and status, commands, the events and that connect sequence are the shared Api core,
  `tools/RaneApiCore.inc.m`, the same in the four drivers (without `CMD_PORT_STATUS` or `CMD_BOOT_DEVICE` here);
  `tools/Sl3Api.m` keeps Rane's Sl3Api exports and its report dispatch. `make apicoretest` runs Sl3Api on the core
  against a stand-in driver and box.
- While the box is in the USB registry and the driver is loaded but hasn't opened it yet, a command waits up
  to 2 s for it (SL 2 catalogue entry 43; Serato checks once and doesn't retry).
- `sl3_get_parameter(0)` reads the rate from the box (`0x30`); `sl3_set_parameter(0, rate)` sets it through
  CoreAudio. The buffer-milliseconds calls keep the control panel's latency value and report the driver's real
  output latency plus safety offset.
- Firmware update and `sl3_set_alt_product_id` (`0x1a`, re-enumerate as product ID 0x0003) are deliberately
  not implemented, and `sl3_is_C0_device` stays 0, so the control panel never starts an update.
  `tools/firmware/sl3flash` does that with safeguards.
- Every exported call is logged at debug level:
  `log stream --level debug --predicate 'subsystem == "com.rane.sl3api"'`.
- `sl3apitest` (`make apitest`) loads the framework from Serato's path and checks the seven calls as Serato
  makes them. Run it as `arch -x86_64 ./sl3apitest` (Serato 2.5.5 is Intel-only) as well as natively.
- **Tested with Serato DJ Pro 2.5.5** and three turntables with control vinyl, on an SL 3 with firmware 2.31
  (2026-11-17): the box is recognised with all three decks; the hardware check passes (Serato opens the
  library, checks the port status, sends the challenge, then opens a second handle, registers its thru
  callback and reads each deck's output source); REL and ABS follow the records on every deck; thru per
  deck; the 1 ms USB buffer (48 frames, an 8.5 ms DVS round trip); timecode at −9 to −11 dBFS on every
  input; a replug with Serato open is picked up again with the decks in their mode (§ bug catalogue 13);
  quitting Serato puts every deck back on thru. During one 5-minute session one millisecond of capture was
  missed (filled with silence, one 3-frame input dropout), during a burst of `0x34` overload reports.

## Bug catalogue

Each entry: symptom → cause → fix → how to test for it again. Tests marked *(debug)* need a debug
build; *(hook)* uses `tools/latency/bin/sl3dbg`.

An entry that names only another box was seen there. "Its entry N" is in that box's catalogue, and isn't needed to
follow the entry here. What is still to run on an SL 3 is in `docs/TO-TEST.md`, by entry number.

**The shared engine.** The SL 2 driver's catalogue (`docs/SL2-AUDIO-ENGINE.md` there, entries 1–44) covers
the engine this driver shares: the timeline, capture, the deep schedule, teardown, connect and status
handling, the passthrough, and the early read. All of it came to the SL 3 in the commit that rebuilt the
driver on that engine; each of its regression tests applies here, with channel 3 for the loopback.

**Before that commit** the SL 3 driver (from the OpenSL3 project) had, among the SL 2 catalogue's bugs: a
shallow playback queue refilled from completions (SL 2 entries 7, 11), timestamps from completion stamps
(15), no write head on the input ring (21), teardown off the USB queue (22–24), no input safety offset
setting or early read (44), and the heartbeat below.

### SL 3

1. **A 0x37 heartbeat every 100 ms, thought to be needed for USB audio.**
   - Cause: the belief, from probing, that a deck plays USB audio only while the host sends `0x37`. The
     firmware has no watchdog or timer; Rane's kext never sends `0x37`. (Decks going silent when a host stops
     is the output-source bytes left on USB with no audio streaming.)
   - Fix: no heartbeat, as on the SL 2 (its entry 29).
   - Test: `make hwtest ARGS="--loopback"`: "glitch test, 30 s, no heartbeat".
   - In the commit that rebuilt the driver.
2. **The SL 2's bootloader test can't tell an SL 3 with no firmware from a running one.**
   - Cause: both enumerate with `bcdDevice` 0x0000 (the SL 2's firmware uses 0x0100).
   - Fix: a box with no product string has no firmware (`loader_if_no_strings`); Rane's loader by its version, 2.25.
   - Test: needs a box with no firmware (after an interrupted `sl3flash`): the status says boot mode.
   - In the commit that rebuilt the driver.
3. **The SL 2's early-read marks don't work on the SL 3's samples.**
   - Cause: the SL 2 counts arrived frames by each sample's pad byte, always 0 in its 4-byte samples; the SL 3's
     are packed in 3 bytes.
   - Fix: buffers filled with `0xA5`; a slot still all mark hasn't arrived; the last frame counts once its last
     sample no longer reads as the mark. (Replaced by a position template: 15.)
   - Test: `make hwtest`: "early capture read working", and *(debug)* "early capture read" (a 20 ms stall, no gap).
   - In the commit that rebuilt the driver.
4. **Sl3Api's exports didn't match Rane's.**
   - Cause: written without Rane's framework to compare against: any non-NULL handle accepted and handles
     reused; return codes 1 and 4 missing where Rane's gives them; wrong signatures for
     `sl3_set_alt_product_id` and the firmware calls; a 2 + len byte `0x33`; callbacks from status polling.
   - Fix: every export as Rane's (§8).
   - Test: `sl3apitest`, both slices; Serato DJ Pro 2.5.5 with turntables.
5. **sl3panel took the box from the driver.**
   - Cause: it opened the HID interface itself, which the driver holds whenever it runs.
   - Fix: it goes through `sl3s`, `sl3h` and `sl3i`.
   - Test: `sl3panel` while Serato streams.
6. **The protocol notes listed `0x17` as "probably firmware version".**
   - Cause: a guess from probing. `0x17` marks the EEPROM not bootable.
   - Fix: `docs/SL3-COMMANDS.md`, with every EEPROM-writing command marked; nothing in this project sends
     `0x17` except `sl3flash`.
7. **Rane's firmware loader was reported as running firmware, and sent thru commands at connect.**
   - Cause: boot mode, set from the loader's version, was cleared again after the box was opened; `0x33` at
     connect.
   - Fix: boot mode kept; nothing sent to the loader at connect; no streaming from it.
   - Found by reading the code.
8. **A box that didn't answer `0x01` kept the previous box's version** (so the box back from a flash
   could be taken for the loader, or the loader for the firmware).
   - Fix: the version and USB state are cleared before the box is asked. Found in review. `6134cba`.
9. **An unplug elsewhere cleared the loader's boot mode** (boot mode after a removal came only from boxes
   with no strings).
   - Fix: a removal keeps boot mode if the attached box's version is the loader's. Found in review. `7449d64`.
10. **The early read could take a frame whose last sample was part-written.**
    - Fix: the frame's last byte (its last sample's top byte) decides. Found in review. `0d6cf1b`. (Covered
      by the template since 15: a part-written frame ends off a frame boundary.)
11. **Sl3Api deadlocked if a callback called back into it** (callbacks ran with its lock held).
    - Fix: callbacks are called outside the lock. Found in review. `10edc3d`.
12. **After a Mac sleep the decks were on USB audio and the box at 44.1 kHz** (firmware 2.31's DSP boot).
    - Fix: the settle check, 2 s after connect and 4 s after a wake. Confirmed on the box. `79078e6`.
    - Test: `make hwtest`, "after the Mac sleeps".
13. **After a replug mid-stream, Serato DJ Pro 2.5.5 put every deck in THRU.**
    - Cause: the driver put every deck on thru at connect; Serato, reconnecting by itself, read the output
      sources before restarting its stream and adopted thru (timecode to the mixer).
    - Fix: the routing at an unplug while streaming is restored at connect and at the next stream start
      (box back within 30 s; thru if no stream within 5 s). Confirmed with Serato: the decks stay in REL.
      `5fd6505`.
14. **The status kept a deck's old thru state when a client switched it** (2.31 has no `0x39` report).
    - Fix: the driver's status follows a client's accepted `0x33`. `43bc298`.
    - Removed (12-23): the status follows the box's `0x39` report only. Firmware 2.31's missing report is not worked
      around; the Control Panel shows 2.31 as out of date, with the update (no accommodation of older firmware).
15. **The early read's single-byte mark could match real audio.**
    - Cause: a frame was taken as unwritten when all 18 bytes read `0xA5`, and the last frame counted once its
      last byte didn't. A channel-6 sample with top byte `0xA5` (a loud negative sample, about 1 in 256 of
      loud audio) left the packet to the completion; a frame with all six samples at `0xA5A5A5` would have been
      skipped. Found in review, discussing the mark's blind spots.
    - Fix: a per-position template (alternating `0x7E`/`0x81` top bytes, the position in the low 16 bits),
      the written length found where it stops matching, and the kernel's `completeCount` when that falls off
      a frame boundary. The debug log counts both off-boundary outcomes.
    - Test: `make hwtest` *(debug)*: "early capture read", "early capture read working"; the debug log's
      "early read" line shows frames placed early and the off-boundary counts.
16. **macOS's HID driver could take the command interface, leaving the box unusable until a replug.**
    - Cause: interface 3 is HID-class, and the driver configured the box with its interfaces offered for
      matching, so macOS's HID driver (`AppleUserUSBHostHIDDevice`) could take it whenever it got there first,
      as after a userspace reboot with the box attached (matching runs again while coreaudiod is down);
      every open then failed. Once that driver has used the interface, the box can also drop every command
      on a new pipe (its EP1 data toggle left at DATA1 against the pipe's DATA0). Found on the SL 2.
    - Fix: configure with `matchInterfaces:NO`; if the interface is held anyway, set configuration 0 then 1
      (no matching) once per device opened; clear both EP1 pipes' halt on every open, which resets the
      toggles. `DeviceSeize` doesn't help (the HID driver refuses it).
    - Test: a full `make hwtest` (the interfaces now unregistered). The held case: with the driver out of the
      HAL folder and coreaudiod restarted, configure the box from a tool with `matchInterfaces:YES` (the HID
      driver attaches to interface 3), put the driver back: "held by another driver: setting the box's
      configuration again", and the box answers.
17. **Playback could be switched back on after a stop, and its buffers freed under WriteMix.**
    - Cause: `dp_start` (on the USB queue, from the first capture completion) checks the stream generation
      on entry and sets `g_dp_active` a few steps later; a stop that ran `dp_stop` in between was undone,
      and `dp_release` then freed the schedule's buffers while WriteMix could be writing into them. Found
      in a code review.
    - Fix: `usb_release_audio` runs `dp_stop` again inside its block on the USB queue, before `dp_release`;
      the queue is serial, so no `dp_start` can run between the two.
    - Test: `make hwtest` (restarts, rate changes and the mid-stream replug stop streams); the window itself
      is too narrow to hit on purpose.
18. **A replug that arrived before the unplug was handled left the old box's handles open.**
    - Cause: the removal handler can't ask a removed service what it was, so it decided from what was still
      attached: with a box attached again (the hot-plug queue busy with a settle check, a retry or a HID
      timeout while the box was replugged), it closed nothing, and the open device, HID interface and pipes
      were the departed box's. `usb_ensure_hid` took them as open: commands went to dead pipes and streams
      failed until the next unplug. Found in a code review.
    - Fix: the registry entry ID of the device the driver opens is kept (`g_dev_regid`), and the removal
      handler closes everything when that ID is among the removed, then opens the box that is attached.
    - Test: `make hwtest`'s replugs (the usual order); the race needs the queue held busy across a replug.
19. **HID input could stop for good, or spin on the USB queue.**
    - Cause: `hid_read` ignored a refused enqueue (no read was queued again: every command then timed out
      until a replug), and requeued at once after any completion but an abort, so a pipe that kept failing
      (a halted endpoint) looped on the USB queue that also runs the audio completions. Found in a code
      review.
    - Fix: a refused enqueue is retried after 100 ms; after an errored completion the endpoint's halt is
      cleared and the next read waits 10 ms; a retry goes ahead only on the pipe it was for. Each error is
      logged once, not per retry.
    - Test: `make hwtest` (the HID path throughout); the error paths have no fault hook yet.
20. **With a box with no firmware attached, every Sl3Api call waited 2 s.**
    - Cause: Sl3Api waits up to 2 s for the driver to open a box that is in the USB registry, and stopped
      early only when there was no box or no driver. The driver never opens a box with no firmware (it lists
      it in boot mode), so each command from Serato or Rane's control panel blocked 2 s before failing.
      Found in a code review.
    - Fix: the wait also ends when the driver's status says boot mode.
    - Test: needs a box with no firmware (after an interrupted `sl3flash`): Sl3Api calls fail at once.
21. **A rate change while streaming sent the rate to the box twice.**
    - Cause: `if (was_streaming && !usb_open_all()) … else …` ran the else branch (meant for no stream
      running) whenever the restart succeeded, so the rate (`0x31`) went to the box again and clients got a
      second sample-rate event. Found in a code review.
    - Fix: the restart and the no-stream case are separate branches.
    - Test: `make hwtest`, which sets each rate in turn for its rate-dependent tests (one "Sample rate changed"
      per change).
22. **A client could read a status packet mixed from two updates.**
    - Cause: the `'sl3s'` getter filled the live fields under `g_mutex` but copied `g_st` after unlocking,
      and the box's reports updated `g_st` on the USB queue without any lock, so a client could get thru
      flags from two reports, or a half-written serial or version. Found in a code review.
    - Fix: every write of `g_st` and the getter's copy are made under `g_st_lock` (an `os_unfair_lock`,
      held only for the copy, never across a HID command); the getter returns its copy.
    - Test: `make hwtest` (status reads throughout, `sl3apitest`); the tear itself is too narrow to hit.
23. **A reply arriving as a command timed out could be taken by the next command.**
    - Cause: `hid_read` matched a reply (by command and sequence number), then copied it and signalled
      `hid_cmd` as separate steps. If the command timed out between the match and the signal, the signal
      could land after the next command had cleared old signals, and that command returned the stale reply
      and discarded its own. Found in a code review.
    - Fix: the match, copy and signal, and `hid_cmd`'s setting up and giving up of its wait, are made under
      one lock (`g_reply_mtx`); a reply handed over as the wait runs out is taken rather than dropped.
    - Test: `make hwtest` (every command); the window is too narrow to hit on purpose.
24. **A StopIO left over from before an unplug could stop the stream started after the replug.**
    - Cause: the driver counted clients, not which ones; the unplug resets the count, so a StopIO for a
      pre-unplug session arriving after a replug and a new client's StartIO took the count back to zero and
      stopped the new stream (decks to thru). In testing the HAL sent its StopIO at the unplug, so this needs
      one delayed by seconds. Found in a code review.
    - Fix: clients are kept by ID (`g_io_cids`), cleared at an unplug; a StopIO from a client not counted is
      logged and ignored.
    - Test: `make hwtest`, "unplug and replug, mid-stream"; and Serato streaming across a replug.
25. **The status packet was defined four times, and the copies had drifted.**
    - Cause: the driver, Sl3Api, sl3panel and the control panel's header each declared `SL3StatusPacket`;
      Sl3Api's ended in `overload[8]` where the driver has `overload[6]`, `ext_power` and `usb_state`. A
      field added to the driver had to be copied by hand, and a miss misreads the packet silently. Found in
      a code review.
    - Fix: one definition, `plugin/SL3Status.h`, included by all four (the control panel imports it).
    - Test: everything builds; `sl3apitest`, `sl3panel status` and the control panel read the status.
26. **A second unplug soon after a replug could leave the decks on thru at the next replug.**
    - Cause: the fallback a replug schedules (thru if no stream restarts within 5 s) was matched by
      `g_resume_window`, which moved on only at a mid-stream unplug. Unplugged again within those 5 s, the
      box was away when the fallback fired: it cleared the remembered routing, and the next replug put every
      deck on thru, which Serato adopts. Seen on an SL 2 (SL 2 commits `4e04600`, `c69b7db`).
    - Fix: each replug that restores the routing takes a new window, and every unplug moves the window on,
      so a waiting fallback does nothing; the next replug (within 30 s of the first unplug) restores the
      routing and waits again.
    - Test: stream, unplug, replug, unplug again within 5 s, replug: "Decks routed as before the unplug"
      after each replug, one "No stream restarted" 5 s after the last.
27. **The settle check undid a routing a client chose.**
    - Cause: it compared each deck's source with thru (or the routing kept across a replug), so a deck put on
      USB on purpose with nothing streaming (sl3panel, the control panel, Rane's panel) went back to thru
      2 s after a connect or after the next Mac sleep. Found on an SL 2 (SL 2 commit `88aa514`).
    - Fix: the driver keeps the routing it last set or a client set through it (`g_routing_known`) and puts
      back only a deck that differs from it, as it was. (The SL 2 takes the box's reports as known; the SL 3
      doesn't, as firmware 2.50 reports thru changes and could report its own DSP boot's.)
    - Test: `sl3panel usb`, sleep and wake the Mac: every deck stays on USB, nothing logged; `make hwtest`'s
      sleep step (decks on thru) still passes.
28. **Any failure to open the HID interface reset the box's configuration.**
    - Cause: the open's error was dropped, so every failure on an interface that was there was taken for
      another driver holding it (entry 16), and the box's configuration was set again. Found on the SL 2
      (SL 2 commit `843eb13`).
    - Fix: when the open fails, the interface's `UsbExclusiveOwner` property is read (it named
      "AppleUserUSBHostHIDDevice" when macOS's HID driver held it); the configuration is reset only if someone
      holds it, logging the holder and the error; any other failure is logged.
    - Test: `make hwtest` (normal opens); the held case as in entry 16 logs the holder's name.
29. **Boot mode after a removal came from the version left in the status.**
    - Cause: on a removal, whether the attached box was running Rane's loader was read from the status's
      version, which is only refreshed when a box is opened, so it could be the departed box's. Found on the
      SL 2 (SL 2 commit `8b899c6`).
    - Fix: a flag (`g_bootstrap_open`) set when the open box answers the loader's version and cleared when
      the box is closed; the removal handler uses it.
    - Test: needs Rane's loader running (during an `sl3flash` of a box with no firmware).
30. **Every stream began with the end of the previous stream's audio.**
    - Cause: selecting capture's alternate setting 1 makes the box's FX2 reset its endpoint and commit
      two IN packets of its buffer's stale contents (90 and 108 bytes; FX2 0x1AA9–0x1B0F, the same in
      firmware 2.31 and 2.50): 11 frames, which on the SL 4 were measured to be the end of the previous
      stream's audio. The driver selects it at every stream start, so every stream got them; Rane's kext
      selects it once, when it loads. The driver counted the whole frames of any packet with a success
      status as audio, and placed the timeline on the first. On the SL 4, a packet of backed-up data of
      an odd length, or longer than the transfer asked for (`kIOReturnOverrun`), sometimes followed in the
      same millisecond and moved the timeline 5–14 frames for about 2 s.
    - Fix: the stream's first capture transfer is discarded, and the timeline placed on the next live
      packet by its bus time. A packet that isn't whole frames within one frame of the nominal count is
      treated as errored, in the completion and in the early read (`cap_bytes_live`). Rane's kext takes
      the same frame counts as audio, 5–6 at 44.1 kHz and 5–7 at 48 kHz (it counts frames as length / 18
      and stops its scan at any other count; `docs/SL3-COMMANDS.md`).
    - Found on the SL 4 (its entry 9, SL 4 commit `99fc554`: 5–12 frames of a tone at the start of the
      silent stream after one that played it, in 6 of 6), then in the SL 3's firmware and driver, which
      start capture the same way. Measured on an SL 3 (firmware 2.50, Apple M5 Pro Mac, macOS 27.0.1)
      before the fix: 10–11 frames of the tone in 10 of 10 silent streams at 48 kHz, 6–11 in 5 of 5 at
      44.1 kHz. The odd-length packets the SL 2 and SL 4 show were not seen on the SL 3 (none in 40
      streams at each rate).
    - Test: `tools/latency/bin/startcheck "SL 3" 3 3 10` with the loopback cable (in `make hwtest
      ARGS="--loopback"`): "0 of 10". Debug build: any "odd capture packet" log lines say "discarded at
      stream start", and every stream's `DBG dp result` has sent − captured max 1 or 2 frames.
    - `47f3d6b`, `b6fd661`.
31. **A transaction list that crossed a memory page could panic the Mac.**
    - Symptom: a kernel panic in Apple's XHCI driver (`AppleUSBXHCIIsochronousRequest::update`, a write
      fault). It came within seconds of a stream starting, three times in three runs, on macOS 27.0.1, with an
      SL 2 driver built from this engine.
    - Cause: the playback schedule's transaction lists (8 × 28 = 224 bytes each) were one static array,
      whose position the build fixes.
      - In that build, one list started 0x3f30 into a 16 KiB page, so its last transaction ran onto the
        next page. The kernel faulted writing that transaction's `timeStamp`, at the first bytes of the
        next page [read: the panic reports against the kernelcache, and `nm`].
      - Lists that cross a page with less of the list before the boundary haven't panicked. One rule fits
        every build checked: a list is fatal when 192 bytes or more lie before the boundary [inferred].
      - Any change to the code or data moves the lists, so any build can land on the fatal side. The
        SL 3's 1.4.0 and 1.4.1 builds have a list crossing a page: in the arm64 slice with 104 and 96
        bytes before the boundary; in the x86_64 slice (4 KiB pages) with 208, on the fatal side [read:
        `nm` on the packages committed at the tags].
      - The capture lists were `calloc`'ed, so their placement varied from run to run.
    - Fix: every transaction list, playback and capture, is a `TxList`: one 256-byte block, aligned to
      256. 256 divides every page size, so no list crosses one.
    - Found from the panic reports: the process lists showed an SL 2 stream starting at each panic. The
      faulting address then matched that driver's list layout to the byte. Ported from the SL 4 (its
      entry 11).
    - Test: `make plugin` runs `tools/check-txlists.sh` (`nm`: `g_dp_tx` and `g_cap_tx` aligned to 256
      bytes in every slice), and `make hwtest` runs it on the installed driver before any stream.
    - `c79ff96`.
32. **A transfer could still be queued when a stream's endpoints were removed.**
    - Symptom: none seen. It is a narrow race in the stop path [read].
    - Cause: `cap_submit` and `dp_submit` run on the USB queue. Each checks `stream_live()` and then
      queues its transfer a few microseconds later. The stop moves the generation on and aborts both pipes
      from the HAL's thread. A handler or retry that passed its check just before can therefore queue a
      transfer after the abort has returned. That transfer is still queued when `usb_release_audio`
      selects alternate setting 0 (no endpoints) and destroys the interface.
    - Fix: `usb_release_audio` aborts both pipes, waits for the USB queue, and aborts them again before
      it releases anything. After the wait nothing more is queued, and the second abort takes what was.
    - Found reading the stop path for the analysis of the kernel panics in entry 31. The race can't explain
      those panics, which had another cause.
    - Test: a debug build logs, at each stop, the transfers still queued after each abort
      (`dbg_xf_queued`). `tools/stoplog.sh` reads those lines for `tools/latency/restartcheck.sh` and `make
      validate`, by entry 37's rule.
      The race itself can't be produced on demand.
    - `9824bd6`.
33. **A second SL 3 in its bootloader stopped the working one streaming.**
    - Cause: streaming (`usb_open_all`), thru and the rate at connect (`connect_box`) and the settle check
      were gated on boot mode, which is set when any attached box needs its firmware, not only when the
      box the driver has open runs Rane's loader. [read]
    - Fix: the three gates test the open box (`g_bootstrap_open`, from its `0x01` version); boot mode
      stays for the status and the device list.
    - Found in the alignment audit of the three drivers (the SL 2 had the same gates).
    - Test: two SL 3s attached, one with no firmware (or a device enumerating as `1CC5:0001` with no
      strings): the working one streams, and thru and the rate are set at connect. Not run: it needs a
      second box. With one box, `make hwtest` as before.
    - `2a8c8c9`.
34. **Rane's firmware loader was sent the reports enable and two state reads at connect** (`0x36`,
    `0x32`, `0x35`), though entry 7 says nothing is sent to it.
    - Cause: those three commands came after the loader check, outside it. [read]
    - Fix: only when the open box isn't the loader, as the SL 2 guards its state request. The two queries
      that identify the box (`0x01`, `0x0a`) stay. The loader accepts the three (`docs/SL3-COMMANDS.md`),
      so nothing was known to go wrong.
    - Found in the alignment audit of the three drivers.
    - Test: a box running Rane's loader, watched with a USB analyser or a temporary log line in
      `hid_cmd`: only `0x01` and `0x0a` at connect. Not run: it needs a box with no firmware.
    - `7eb7228`.
35. **After a replug mid-stream, or at a client's launch, the decks could pass thru for a few hundred ms.**
    - Symptom: on the SL 4, an audible burst of the turntables' timecode at the mixer with Serato DJ Pro
      2.5.5, after a replug mid-stream and at every launch [measured: SL 4, 2026-12-03]. The SL 3's
      driver did the same at a stop [read].
    - Cause, two parts:
      - Serato DJ Pro 2.5.5 stops and restarts its stream at launch and around a reconnect. The driver put
        the decks on thru as soon as the last stream stopped, so each of those stops passed thru until the
        restart: 131 ms after a replug, 320 ms at a launch, 194 ms around a rate flip [measured: SL 4
        driver log, 2026-12-03].
      - A box that has just powered up keeps its power-up routing until the host routes it. The driver
        routed it only after all its status queries.
    - Fix: thru at a stop waits 1 s (`STOP_WAIT_MS`, `thru_restore_later`). A stream starting cancels it
      where `usb_open_all` routes the decks to USB, past its failures, so a start that fails still leaves
      the decks to go on thru; an unplug cancels it too. At connect the routing goes as soon as the HID
      pipes are open and the version (`hw_read_version`) shows the box isn't running Rane's firmware
      loader, before the rest of the status (`usb_open_hid`). The loader enumerates exactly like the
      firmware and only `0x01` tells them apart, so the version goes first (as on the SL 2, its entry 46).
    - Found: a booth test of the SL 4 driver 1.4.0 with Serato DJ Pro 2.5.5, and its log. Ported from the
      SL 4 (its entry 12).
    - Test: `make hwtest`, "thru held across a stream restart" (two streams back to back: no thru read in
      between, and one restore logged, after the second). After a replug mid-stream, the driver logs how
      long the routing took ("routed N ms after the box appeared").
    - `efb7a44` (the stop wait), `bbe921e` (routing at connect), `28338a2` (the test).
36. **Playback data from a client that wasn't audio reached the box as a full-scale buzz.**
    - Symptom: a harsh buzz at the mixer, with Serato DJ Pro 2.5.5 left running across a rate change. Seen
      on the SL 4, after a change of its SAMPLE RATE switch: the driver's meters read +680 dB. Not seen on
      the SL 3, whose ProcessMix and conversion were the same.
    - Cause: the client wrote values around 1e34 into its outputs, mixed with small ones. The driver took
      every sample as audio: the volume and the meters used them, and the conversion to the box's integer
      samples clipped them to full scale. A NaN's conversion (`lrintf`) is unspecified in C (today 0 in the
      box's 24 bits, on Apple Silicon and on Intel).
    - Fix: in ProcessMix, before the volume and the meters, a channel whose samples in that IO buffer
      include one that isn't finite or is beyond +24 dBFS (|x| > 16, `MIX_MAX_AUDIO`) is silenced for the
      buffer (`mix_mute_non_audio`). The whole channel, not just the bad samples: the values under the limit
      would still crackle. Overs up to 16 are a client's real audio and clip as before. The conversion
      (`sample_out`) makes NaN 0. Every build logs one line at stream stop if it muted any ("playback: client
      sent N of M samples that were not audio (muted)"). Both functions are in `plugin/engine/samples.h`.
    - Found: on the SL 4, from its meters and driver log (the SL 4's 625c48e). Ported from the SL 2 (its
      entry 85).
    - Test: `make mixtest` (`tools/test-mix.c`, on the host): audio with overs up to 16 untouched; NaN,
      ±Inf and 16.0001 silence only their channel; 1e34 data on outputs 3-4 leaves 1-2 and 5-6 untouched;
      the conversion clips and maps NaN to 0. A client that sends such data on demand isn't available, so
      it isn't tested on the box.
    - `7fc0ed8`.
37. **A stop can find transfers, up to all 192, still queued after the second abort.** Late delivery of completions, and
    harmless: the USB controller has finished with the memory by then.
    - Symptom: a debug build's "DBG stop: 192 transfer(s) queued and not completed after the second abort",
      every transfer of the stream (64 capture, 128 playback), with none queued after either abort. Seen once,
      at the end of dptest's loaded stream at 44.1 kHz: 1 of 212 stops in a validation run, and 1 of about
      1,100 across the SL 2's, SL 3's and SL 4's runs. The stop path is the same in v1.4.3. The next stop
      counted 0, so the transfers did complete, later [measured: the driver's log].
    - Cause: the first of these two [measured and read: "Four stops in one run", below]:
      - The kernel delivered the aborted transfers' completions to the USB queue late, after the release
        block had run: completion delivery stalls for 5–30 ms whatever the priority (`AGENTS.md`, "Platform
        lessons"). Of that range, 5–11 ms about once a minute was measured on an SL 2, and up to 30 ms under load is
        other projects' report (`docs/PLATFORM.md`, "Completion latency"); this stop came under dptest's load. The more
        likely, as the next stop counted 0 [inferred].
      - An abort returned early, without aborting. It can't be ruled out: both aborts passed `error:nil`, so
        a refused abort went unseen.
    - Diagnostics, no change to behaviour:
      - Every build logs an abort that returns NO, with its error ("Stop: the capture pipe's first abort
        failed: …"; `usb_abort`). A line there points to the abort; none, with the debug line below, to
        late delivery. After "USB disconnected", a failed abort is expected and means nothing: the box is
        gone ("Unable to abort IO.", `0xE00002F0`, at every unplug mid-stream).
      - A debug build times the transfers still queued when the buffers are released: "DBG stop: the last
        queued transfer completed N ms after the release" once the count reaches 0 (`dbg_xf_done`), or, if
        it hasn't by the next stream's start, "DBG stop: still N transfer(s) queued X ms after the last
        release, at this stream's start". A time within the 5–30 ms stalls fits late delivery. A count still
        there at the next start means the transfers outlived their buffers' release, which entry 32's
        second abort is there to prevent.
    - With the diagnostics, the next validation run (the same day, the same setup) [measured: the driver's
      log]:
      - One stop of 212 found 1 transfer still queued after the second abort, with none queued after either
        abort, at the end of a 48 kHz stream in hwtest's "the other sample rate". No abort failed, and "DBG
        stop: the last queued transfer completed 0.0 ms after the release": about 4 ms after the first
        abort. Late delivery, of 1 transfer here rather than all 192.
      - At the mid-stream unplug, both of the playback pipe's aborts failed ("Unable to abort IO.",
        0xE00002F0), right after "Rane SL 3 USB disconnected"; the capture pipe's didn't. With the box gone
        that is expected: a failed abort points to the abort only when the box is still attached.
    - Four stops in one run, of 140, on 2026-12-17, with an SL 2 and an SL 4 tested at the same time [measured: the
      driver's log]. Two came 3 s apart in "IO buffer sizes" at 44.1 kHz, two 4 s apart in "stops under stress".
      - 67, 25, 65 and 146 transfers were still counted after both aborts. The last completed 1.7, 0.0, 0.0 and 0.1 ms
        after the release. No abort failed, and none was queued after an abort.
      - The SL 2 had none in 282 stops of that run and the SL 4 none in 101. Later that morning none of the three had
        one, in 107, 135 (SL 3) and 555 stops.
    - Why it is harmless, in a release build too, which stops the same way [read: the code of macOS 27.2.1's
      IOUSBHostFamily; older versions not read]:
      - The kernel holds each transfer's buffer and transaction list itself from the enqueue until the transfer has
        completed in the kernel. Releasing the `ioDataWithCapacity:` buffer here gives up only the driver's own hold.
      - `abortWithError:` is the synchronous abort: "abort should not return until the aborted IO has completed"
        (`IOUSBHostDefinitions.h`). The kernel waits until the pipe has no IO outstanding, then until its completions
        have run, before the abort returns success. So what comes late is only the message that says so, on its way to
        the USB queue.
      - The late handlers see that the stream has ended and return, touching no buffer. The transaction lists are
        static, so they are never freed.
    - Found: this driver's validation run of 2026-12-09 (`make validate`), then a trace of the stop path.
      Ported from the SL 2 (its entry 86).
    - Test: `make plugin` and `make plugin DEBUG=1`, with 0 warnings, check-txlists and check-kernel-buffers.
      The stop itself can't be produced on demand; the lines are read from the next runs' driver logs
      (`tools/latency/restartcheck.sh`, `make validate`).
    - `tools/stoplog.sh` reads them, for `make validate`'s driver-log check and `tools/latency/restartcheck.sh`
      alike. It fails a failed abort with the box attached, a "still" line, a count after the second abort with
      no completion line before the next stream starts, and a completion later than 30 ms (the top of the stall
      range). A count that drained within 30 ms passes, as a note ("N stop(s) delivered a completion late (max
      X ms), none failed"). A stop with the box gone is exempt from the count rules: with the device gone its
      completions may never arrive, so a count proves nothing. A log without the completion lines fails any
      count, as before. The first run with the lines had one such stop (above): a count of 1,
      completed 0.0 ms after the release, and no failed abort.
    - `18ac7b2`.
38. **One glitch in a loopback test on an SL 2, with every driver counter clean.** Not seen on the SL 3. Open: what
    the driver counts to narrow the cause down.
    - Symptom: on the SL 2's debug build at 48 kHz, with an SL 3 and an SL 4 being tested on the same Mac, hwtest's 30 s
      glitch test had 1 glitch and no level drop, and `dptest.sh` failed straight after it. Both passed when they ran
      again with the other boxes idle [measured: the SL 2's validation run of 2026-12-16].
    - Seen: late 0, enqueue refused 0, resyncs 0, no capture error and no gap in the HAL's timestamps in those streams.
      The SL 3 ran the same 30 s test at the same time, through the same engine, and passed, with the same counters
      clean. The SL 4 was starting and stopping 50 streams, each with a 20 ms stall of its own USB queue. That is a match
      in time; the cause isn't known.
    - Diagnostics, debug builds only, no change to behaviour: the playback completion counts the packets whose status
      isn't success (`dbg_dp_count`), which nothing in the driver looked at. The result line at stream stop ends
      "playback packets failed on USB N of M", and the first 8 in a stream are logged with their status and time.
      A count of 0 means the Mac sent every packet. It can't show one damaged on the way: isochronous packets aren't
      acknowledged.
    - Ported from the SL 2's `506b4f3` (its entry 87).
    - Test: `make plugin` before and after gives the same file, byte for byte.
39. **A report from the box that the driver doesn't know left no trace.**
    - Symptom: none seen, which is the fault. Firmware 2.31 and 2.50 can send only the three reports the driver knows
      [read: every place in both that starts one], but one from other firmware, or from a fault, would have gone
      unnoticed.
    - Cause: `hid_read` dropped a report that isn't `0x34`, `0x38` or `0x39` as if it were a late reply.
    - Fix: one of an unknown type is logged once a connection, in every build. Its bytes 1 to 3 are zero, where a reply
      has the low bytes of its tag. It still goes to no client. The code runs only when the box sends a report, so the
      audio path is as it was: in the release build only `hid_read`'s completion and `usb_open_hid` have different
      instructions [measured: both slices' disassembly, before and after].
    - Ported from the SL 2's `cb582fb` (its entry 88), which also logs unknown notes. The SL 3's reports have none.
    - Test: `make reporttest` (`tools/test-reports.m`, the driver's own source on a stand-in for the box), and hwtest's
      "no unknown reports from the box", which fails on any since the driver started. Not run on a box.
40. **On macOS 12 to 15 no stream started.**
    - Symptom: seen on an SL 2 (its issue #59, macOS 12.7.6, Intel): the box opened, and the first app to play or record
      through it got nothing. The log, under CoreFoundation and not the driver's own name: "-[IOUSBHostDevice
      currentMicroframeWithTime:error:]: unrecognized selector". The SL 3's releases since 1.4.0 make the same call [read].
    - Cause: the USB frame clock came from that call alone. Apple's headers for 12.3, 13.3, 14.5 and 15.5 don't have it
      [read]; the newer ones don't say which macOS it is for, so the compiler gives no warning.
    - Fix: the driver asks whether the call is there. Where it isn't, the clock comes from `frameNumberWithTime:`, which gives
      the 1 ms frame's number and the time of the call, anywhere in the frame. Used as it is, that would be up to 1 ms out; so
      the driver asks until the number changes, which is the frame's start (`fn_edge`). Everything that uses the clock is as it
      was, and so is the latency it reports. `make plugin` and the tools' builds fail on a call that isn't known to be on
      macOS 12 (`tools/check-macos-calls.sh`).
    - Measured by the SL 2, on a 2010 MacBook Air with macOS 12.7.6: a call takes 0.008 ms, and 3,300 frame starts in a row lie
      within 0.005 ms (99%) of a straight line. The early capture read waits 0.125 ms. A controller that is asleep gives time 0
      and a number that doesn't change: then there is no clock, and the stream doesn't start.
    - Test: `make faulttest` measures the clock against a stand-in's own frames. `sl3dbg oldclock 1` *(hook)* uses it on any
      macOS, and the log at the stream's stop says how far it was from `currentMicroframeWithTime:`.
    - Ported from the SL 2's `98e0b06` (its entry 89).
41. **An exception from a USB call left the driver locked.**
    - Symptom: seen on an SL 2, after entry 40's exception: the driver answered nothing, an unplug went unnoticed and its panel
      tool hung, until the audio system was restarted. The SL 3's code was the same [read].
    - Cause: the exception left `StartIO` with `g_mutex` locked, and every other way into the driver waits for it.
    - Fix: every USB call made under `g_mutex` is in `usb_open_hid`, `usb_open_all`, `usb_stop_streaming`, `usb_close_all` or
      `hid_cmd`, and an exception ends there. In the first four (`usb_guard`) it is logged, the box is closed, the caller gets an
      error, and the next use opens the box again. In `hid_cmd`, which holds the command lock, it is logged and that command
      fails; the box stays open. The driver is built with `-fobjc-arc-exceptions`, so the interrupted function's interfaces are
      released too. The opened box's registry ID (`g_dev_regid`) is cleared as well, or a second box's unplug could be put down
      to this one (entry 33).
    - Not covered: USB calls made in blocks on the USB queue, the completions' re-queues and the clock's frame calls. libdispatch
      ends the process on an exception that leaves a block, so one there would stop the driver's host process; every method called
      there is one `check-macos-calls` finds on macOS 12.
    - Test: `make faulttest`: each of those calls throws in turn, at a stream's start and stop, an unplug with and without a
      stream, a connect, a rate change and a command; the locks are free afterwards and the next stream starts.
    - Ported from the SL 2's `6fc3271` (its entry 90).
42. **On Intel Macs the driver looked for the box under its older USB entry, which it can't open.**
    - Symptom: seen on SL 2s (its issues #59 and #60): "Failed to open IOUSBHostDevice", 0xE00002C7, at every connect. The SL 3's
      code was the same [read]; with the fix, the SL 3 runs on an Intel Mac (a 2010 MacBook Air, 2026-12-17).
    - Cause: the box was looked for as an `IOUSBDevice`. On Apple silicon one registry entry answers to that name and to
      `IOUSBHostDevice`; on Intel they are two objects, and IOUSBHost opens only the second.
    - Fix: the driver, `sl3flash`, `sl3panel` and Sl3Api all look for `IOUSBHostDevice` (the Control Panel did already), and the
      driver opens only `IOUSBHostInterface` children. The diagnostic lists what each name gives.
    - Test: an SL 2 owner confirmed that the SL 2 driver with this opens the box on macOS 12.7.6.
    - Ported from the SL 2's `74301ef` (its entry 91).
43. **The same clock boundary was given to the HAL with a slightly different host time each time it asked.**
    - Symptom: on macOS 12.7.6, with an SL 2, the HAL skipped an IO cycle about every 46 ms: some 600 glitches in an 8 s test.
      macOS 27's HAL doesn't show it. The SL 3's code was the same, since 1.4.0 [read].
    - Cause: `GetZeroTimeStamp` worked the latest period boundary's host time out again at each call, from the timeline as it was
      by then. `clk_track` corrects the timeline's rate every 2048 captured frames, so the same boundary came back some
      microseconds off.
    - Fix: a boundary once given keeps its host time (`clk_zero`, `g_zts_*`); the next one is on the corrected timeline. The
      timeline and its corrections are unchanged. A correction reaches the HAL at the next boundary, up to 0.37 s later: until
      then its timeline is at most 5.8 samples (0.13 ms) from the driver's for a box 300 ppm off [the SL 2's simulation]. The
      margins are 1.5 ms (input) and 1.0 ms (the write guard).
    - Measured by the SL 2 on macOS 12.7.6, the two answers in turn: 101 skipped cycles in 5 s, and none.
    - Test: `make faulttest` asks while the rate is being corrected: each boundary has one host time. It fails if a boundary is
      worked out again.
    - Ported from the SL 2's `d13a864` (its entry 92).
44. **After a long USB stall, playback could stay silent.**
    - Symptom: seen on an SL 2 on macOS 12.7.6: playback silent for 33 s while the stream went on, every sample from the apps
      counted late. Another restart of the schedule, or a new stream, ended it. The SL 3's code was the same, since 1.4.0
      [read]. Its logs of 2026-12-11 have 12 restarts with gaps of up to 1.3 s, none silent.
    - Cause: a stall that runs the 128 ms schedule dry restarts it (`dp_anchor`), and capture restarts too (`cap_submit`), each 8 ms
      ahead. If capture's first frame is the schedule's first or later, its completion brings the silence filled in for the
      whole gap, and `dp_track_capture` counted all of it as captured since the restart. So `dp_packet_frames` sent up to 7
      samples a packet to catch up on audio the box had never been short of, the schedule's positions ran ahead by as
      much, and every write came too late.
    - Fix: of the filled frames, only those from the restart on count.
    - Shown by the SL 2 on a box, old code against new in turn: with a 200 ms stall soon after a stream's start, the old went
      silent whenever the stall fell between the two restarts, and the new never did, on macOS 12 and on macOS 27.
    - Test: `make faulttest`, on the driver's own code: after a 124 ms gap, sent and captured stay within 60 samples. It fails with
      the whole gap counted.
    - Ported from the SL 2's `7c3ed63` (its entry 93).
45. **Serato DJ Pro 2.5.5 opened each deck as the opposite of how it had been left.**
    - Symptom: a deck left on INT opened on THRU, and one left on THRU opened on INT, each deck by itself, the Aux too: 12 of 12
      decks over five openings on firmware 2.50 [measured: Sl3Api's trace and the driver's log, 2026-12-17]. Seen first on the
      SL 2 (its issue #56).
    - Cause: Serato counts on the box to keep each deck's output source, as Rane's driver leaves it alone. This driver puts the
      decks on thru when nothing streams and on USB audio when a stream starts. Serato reads all three, thru, about 80 ms
      before its stream, and is told they are off thru as its audio starts. Why that turns each deck round is inside Serato
      and not known; how often it is told doesn't matter, the change does.
    - Fix: Sl3Api, inside Serato, asks the driver for the decks as Serato left them when Serato reads a deck's byte
      (`kSL3PropAppDecks`, `ask_for_decks`). The driver puts them back, leaves them alone when the stream starts, and notes them
      when it stops, in the plug-in's storage, so over a restart of the Mac too (`app_decks`, `app_thru_note`). They go on
      thru after that, as for any app, or if no stream starts within 5 s. With another app streaming already, the decks are
      in use and stay as they are. Sl3Api
      knows Serato by its identifier, `com.serato.seratodj`: Rane's control panel reads the same bytes, and opening it must
      not take the turntables off thru.
    - The SL 3's own part: the driver writes the three decks one at a time, and the box reports a half-done state first (the
      Aux changed, the others not yet). Serato has read the decks by then, so that would be a change to it. While the driver
      sets the decks, a `0x39` report that doesn't show the decks it is setting isn't passed on to clients
      (`report_for_clients`); the box fills each report in as it sends it, so the last one is the finished state.
    - Known limit: the decks are noted as the stream stops. A Mac that loses power or crashes in mid-stream opens them as
      they were at the stop before.
    - Test: `make faulttest`, "The decks", with three decks, and the held-back reports. Sl3Api's part needs Serato.
    - Ported from the SL 2's `5159b4a` (its entry 94).
46. **A short stop of an app's audio took a deck off thru.**
    - Symptom: with a deck put on thru by hand while an app streams, the app stopping and starting again within a second, or a
      change of sample rate, put the deck on USB audio, and what played through it went silent [read; the SL 2 has the same
      code].
    - Cause: every stream's start sent all three decks to USB audio, also while the thru of the last stop was still waiting,
      with the decks as the DJ had them.
    - Fix: the decks are on thru or in use (`g_decks_set`), and only a start that finds them on thru sets them. One wait,
      `decks_back_after`, serves a stop, a replug and Serato's asking. After a replug, Serato gets the decks as they were at
      the unplug, not those of an older session.
    - Found by: reading, for the port plans of the SL 3 and SL 4, against the rule for thru: only the first stream to start and
      the end of the last set the decks.
    - Test: `make faulttest`, "The decks": a brief stop, a second app, a rate change and a replug each leave a deck on thru. It
      fails with each part taken out.
    - Ported from the SL 2's `b3010e7` (its entry 95).
47. **The box's playback had no reserve, and could run dry by one sample beside another box.**
    - Symptom: seen on an SL 2: at 48 kHz, with another Rane box streaming on the same USB bus, its audio slipped by one sample
      (a sample of silence) once, 1 to 3 s into a stream: 13 of 15 streams beside an SL 4 (the SL 2's entry 87). Not seen on an
      SL 3; it balances its playback the same way [read].
    - Cause: the driver kept what it sent level with what the box captured. Its balancing lets the box's reserve sink by about
      one sample in a stream's first seconds, and the other box's packets, first on the bus, make this box's arrive later.
    - Fix: `DP_RESERVE`, 2: a stream's first two packets carry a sample more each, and `dp_packet_frames` steers sent −
      captured to 2, not 0. In every build. Each sample plays 2 samples (0.04 ms) later, and the output latency reported
      includes them. The SL 3 has room: a packet carries up to 7 frames, one more than at 48 kHz, and the box's playback
      endpoint is double-buffered at 512 bytes, about 56 frames.
    - Shown by the SL 2: beside the SL 4 at 48 kHz, 13 of 15 slipped without it, 0 of 30 with it; `rtlat` measured the same
      round trip either way.
    - Test: `make faulttest` checks the first packets and the latency reported. `sl3dbg reserve <n>` *(debug)* sets more or
      fewer.
    - Ported from the SL 2's `74652a9` (its entry 87).
48. **On a USB 2 controller, every stream's start counted as late input.**
    - Symptom: on a Mac whose USB controller is EHCI (USB 2 only), the status's count of late input grew by one with every stream, however long, with no
      gap in the audio: with the SL 2, 20 streams of 1 s and 10 s on macOS 12.7.6, one each [measured: 2026-12-17]. hwtest's "early
      capture read working" failed there on it, and the Control Panel would have told the owner to raise the input safety offset, which
      doesn't help.
    - Cause: what counted was any read capture couldn't fill, from the stream's first capture on. On such a controller nothing is read
      early, and the stream's first read comes before its input has caught up with it: that read isn't late input, the stream is
      starting.
    - Fix: a read capture can't fill counts only once capture has filled one in this stream (`g_rd_served`). That alone isn't
      enough: entry 88.
    - Test: `make faulttest`, "damaged, missed, late": nothing before capture has caught up, one for a short read after; both fail on
      the code before.
    - Ported from the SL 2's `80aa1e1` (its entry 96).
49. **On a USB 2 controller, the HAL could keep the 1.5 ms input offset after coreaudiod started with the box attached.**
    - Symptom: not looked for on the SL 3: its log on the Monterey Mac gives the driver's 6 ms, not what the HAL read. The SL 4 saw it after an
      install: a round trip of 8.8 to 9.1 ms at 64 frames, the 1.5 ms figure, while its driver logged and reported 6 ms; at 1.5 ms that
      Mac's input comes too late [measured, 2026-12-17].
    - Cause: the HAL reads the input offset as it sets the device up. When coreaudiod starts with the box attached, that can be before
      the box is open, so before the driver knows it is on a USB 2 controller (`g_late_input`), and it reads 1.5 ms. The driver set the
      device up again only for an open on a later attempt, and compared its own two values, not what the HAL had read.
    - Fix: the driver notes the input offset the HAL last read (`g_hal_safety_us`), and after every open of the box sets the device up
      again if that isn't its choice (`relist_if_hal_stale`). A stream running then puts that off (a device can't be set up again under
      it), so it is tried again once nothing has streamed for a second, where the decks go back on thru: not at the stop itself, as an
      app's brief stop would lose the device. The driver logs when a stream puts it off, as that stream's input has the HAL's offset.
    - Why setting it up again, not a configuration change: a no-op one doesn't have the HAL read the offsets again
      (`docs/PLATFORM.md`, "Platform facts worth knowing"). Whether one that changes the offset does was never measured; testing
      it is for 1.5.1.
    - Test: `make faulttest`: the HAL reads 1.5 ms, the box opens on USB 2, and the HAL then reads 6 ms; with a stream running at the
      open, it reads 6 ms a second after the stream stops. Each fails on the code before.
    - Ported from the SL 2's `56fd750` and `b11f04b` (its entry 98).
50. **On a USB 3 controller, a busy Mac could miss the SL 3's input for moments: "N ms not captured".**
    - Symptom: seen on an SL 2 (its issue #59, a MacBookPro13,2, Intel, macOS 12.7.6, a USB 3 controller, 1.5 ms offset): over about
      20 minutes, input missed 26 times, gaps of 5 to 108 ms, in bursts that came with load (`log show`, a video in a browser), audible
      in REL. The SL 3's driver queued capture the same way [read].
    - Cause: a gap is USB frames with no capture request queued. The driver kept 64 requests of 1 ms queued, each re-queued from its
      own completion, so a completion stall of more than about 60 ms left the next frame passed [inferred: the gaps put the stalls at
      about 60 to 170 ms]. The input safety offset can't cover it: the input was never collected.
    - Fix: 256 requests on a USB 3 (XHCI) controller (`CAP_NXF`), well inside what the xHCI specification allows (isochronous
      transfers up to 895 ms ahead, its section 4.11.2.5, as Linux's `xhci_get_isoc_frame_id()` has it; Apple's driver may take
      less); 64 on an EHCI one (`CAP_NXF_EHCI`), taken then to refuse a request 63 frames ahead (it doesn't: entry 52). A request refused for a
      frame more than 64 ahead (`CAP_FAR`) waits until it is 64 ahead and asks for that frame again, logged once a stream, so a
      controller that takes less keeps what it takes.
    - Test: `make faulttest`: 256 requests queued, those a stand-in refuses as too far ahead asked for once more and taken; 64 on
      EHCI; it fails on the code before. On a box: `sl3dbg stall 100` and `150` during a stream, a gap before, none after.
    - Ported from the SL 2's `c30036f` (its entry 99).
51. **On a USB 3 controller, a stall over about 110 ms could still break the output, and left Serato's REL playing late for good.**
    - Symptom: seen on an SL 2 (its #59's Serato DVS test, run B), with capture already 256 deep (its entry 99): stalls of 130, 150
      and 165 ms gave output dropouts of 30, 49 and 65 ms, and Serato's track in REL then played 20, 40 and 57 ms late for the rest
      of the run [measured on an SL 2, 2026-12-18]. The SL 3's driver queued playback the same way [read].
    - Cause: the playback schedule held 128 ms, so a longer stall emptied it and it restarted (`dp_anchor`), passing over the
      positions of the frames that got nothing. The driver keeps time through that: with a plain player instead of Serato, stalls of
      150, 165 and 130 ms passed over 41, 53 and 15 ms and the output came back on time (offsets within 0.1 ms) [measured on an
      SL 2]. The lasting delay is Serato's own response to the output's gap, so the cure is not to have the gap.
    - Fix: 256 transfers on a USB 3 (XHCI) controller (`DP_SLOTS`), the depth capture has there, and 128 on EHCI (`DP_SLOTS_EHCI`),
      what is known to work there. A slot whose request is refused for a frame more than 128 ahead (`DP_FAR`) gives the frame back,
      with its packet sizing as it was, and stays out for the stream, logged once: the schedule keeps within what the controller
      takes, with no frame left without a transfer.
    - Test: `make faulttest`: 256 slots; with a stand-in refusing playback more than 150 frames ahead, 143 taken and 113 left out
      once, the frames and their positions in a row; 128 on EHCI; it fails on the code before. On a box: `sl3dbg stall 150` during
      a stream leaves no playback restart.
    - Ported from the SL 2's `8c3c0af` (its entry 100).
52. **On a USB 2 controller, a stream's stop could log "Capture enqueue refused … 63 ahead", and hwtest's restarts failed on it.**
    - Symptom: on the 2010 MacBook Air (EHCI, macOS 12.7.6) with an SL 3, 5 such lines in the 87 streams of its 1.5.0 test run, each
      0.01 to 0.07 s before "Streaming stopped" [measured: 2026-12-17]; with an SL 2 on the same Mac, 7 in 143 streams, and hwtest's
      "restarts" failed when one fell in its streams.
    - Cause: the stop turns the stream off (`g_io_running`), then aborts the pipes; a capture completion already running re-queued
      its request into that window, and the abort refused it. Every refusal came at the end of its stream; "63 ahead" was just a
      steady-state request's distance [measured]. Not a limit of the controller: on the SL 2, with debug hooks, it took capture 96
      and 256 deep and playback 256 deep, refusing nothing, and refused frames fell evenly over the frame counter's cycles.
    - Fix: a request refused once the stream has stopped is the stop's own: capture and playback return without a word.
    - Test: on the Air, hwtest's restarts with no such line. The debug hooks 0xF0, 0xF1 and 0xFC set the next
      stream's depths and lead for experiments like this.
    - Ported from the SL 2's `65a5379` (its entry 101).
53. **On a USB 2 controller, a stall over about 120 ms could still break the output.**
    - Symptom: on the 2010 MacBook Air (EHCI), playback held 128 ms there (entry 51), so a longer stall emptied it. Shown with an
      SL 2; the SL 3's driver held the same.
    - Cause: 128 and capture's 64 were kept for EHCI as all that was known to work, and for refusals later explained as the stop's
      own (entry 52).
    - Fix: 256 for both on every controller (`DP_SLOTS`, `CAP_NXF`); the far-ahead guards (`DP_FAR`, `CAP_FAR`) stay for a
      controller that takes less. Shown first on the Air with an SL 2 and debug hooks: 6 streams at 256 and 256, no refusal and no
      glitch; 3 with a 150 ms stall, no playback restart and nothing unscheduled, the input late as silence (no early read on EHCI).
    - Test: `make faulttest`: 256 for both on EHCI too. On the Air with an SL 3: the short check.
    - Ported from the SL 2's `7279632` (its entry 102).
54. **A period boundary could still get two host times, when `GetZeroTimeStamp` ran as the clock's line changed.**
    - Symptom: none seen; found by reading. The condition entry 43 fixes, which on macOS 12 skips an
      IO cycle.
    - Cause: `clk_zero` checked the sequence lock, then read the time. A `clk_set` in between took its own, later time, stored
      the boundary at that time on the old line as given (N), and changed the line; the reader's time could then be past
      boundary N+1, which it returned with the old line's host time, and every later call worked N+1 out on the new line.
      It needs a boundary (every 16384 frames) to fall in those few instructions, so it is very rare [inferred].
    - Fix: the time is read inside the checked section, before the sequence is read again: a `clk_set` that takes its time
      after the reader's changes the sequence first, so the reader tries again.
    - Test: both builds, `make faulttest` (its zero-timestamp checks run from one thread, so they can't make the race).
    - Ported from the SL 2's `417c957` (its entry 103).
55. **On a USB 2 controller, the status said the early read was "not judged yet" until a stream had captured for a second.**
    - Symptom: `sl3panel status` and the diagnostic showed "Early Read: not judged yet" on an EHCI controller after every connect
      and every change of the input safety offset, and for good with an app that only plays.
    - Cause: the driver knows at open that the early read isn't possible there (`g_late_input`), but only `early_read_judge`,
      after a second of capture, stored that (`EARLY_NONE`); a connect and a new offset setting stored "not judged".
    - Fix: the open stores `EARLY_NONE` when it finds an EHCI controller, and a new offset setting keeps it there.
    - Test: `make faulttest`: on EHCI, a new setting leaves the state "not possible"; on another controller, "not judged" until
      the next stream; the first fails on the code before. On the Air with an SL 3: `sl3panel status` straight after a connect, not
      yet run.
    - Ported from the SL 2's `d252114` (its entry 104).
56. **A HID read that completed after its pipe's abort threw could read through a released buffer.**
    - Symptom: none seen; found by reading. The driver's host process would crash.
    - Cause: `hid_read`'s completion read `g_hbuf_in` first and checked that its pipe was still the open one after. When
      `abortWithError:` throws, `usb_fault` releases the HID side with the read still queued, and a report from the box then
      completes it: a NULL buffer, or the next connection's.
    - Fix: the completion returns first if it was aborted or its pipe is no longer the open one, before it reads anything.
    - Test: `make faulttest`: the stand-in completes the HID read queued before an unplug whose abort or destroy throws, with a
      report; on the code before, a segmentation fault.
    - Ported from the SL 2's `81a0445` (its entry 105).
57. **A failed store of Serato's decks was silent and never tried again.**
    - Symptom: none seen; found by reading. After a restart, Serato's decks would come up from
      an older stored value with no trace why.
    - Cause: `app_thru_note` noted the decks in memory, then ignored `WriteToStorage`'s result; the next stop saw no change and
      wrote nothing.
    - Fix: a failed write is logged once and tried again at the next stop, the decks changed or not (`g_app_thru_unsaved`).
    - Test: `make faulttest`: a stand-in store that fails, then works: the value is stored at the next stop.
    - Ported from the SL 2's `03a77fd` (its entry 106).
58. **On a USB 2 controller, an input safety offset kept from an older version went unremarked, and the status said it allowed for the missing early read.**
    - Symptom: none seen; found by reading. 1.4.x stored its
      offset whether or not anyone chose it (hwtest's offset test put 1.5 ms back), and a stored offset comes before the
      driver's own. On a USB 2 Mac that means 1.5 ms, not 6, with no early read, while `sl3panel status` said "the input safety
      offset allows for it" and the Control Panel said nothing.
    - Fix: the Control Panel warns when the early read isn't possible and the offset is under the driver's own, naming it;
      `sl3panel status` marks an offset that is a setting, with the driver's own beside it, and says "use an input safety
      offset of N ms" instead of "allows for it" when it is under it.
    - Test: `make controlpaneltest`: the warning on USB 2 at 1.5 ms, none at 6 ms, and the one for an early read that doesn't
      work. On the Air with an SL 3: `sl3panel safety 1.5`, then the status.
    - Ported from the SL 2's `f327d45` (its entry 107).
59. **On macOS 12 to 15, a frame start overdue and not found was looked for again at every completion, each look holding the USB queue up to a frame.**
    - Symptom: none seen; found by reading. On a loaded Mac, where the looks are interrupted, the
      USB queue would spend much of its time looking, while it also delivers the audio completions.
    - Cause: after 500 ms with none found (`FN_OVERDUE_MS`), `dp_ref_from_frames` waits up to 1.3 ms for the next; one not found,
      or too wide to use, left nothing to say it had just been tried, and the next completion, often in the same millisecond,
      looked again.
    - Fix: after an overdue look that finds none it can use, the next waits `FN_RETRY_MS` (2 ms).
    - Not changed: the stream's first reference isn't held to `FN_WIDTH_MS` if none is found as tight (entry 92); whether the
      Air's frame starts are ever all that wide is entry 40's open measurement (`sl3dbg oldclock`'s counts there).
    - Test: `make faulttest`: with the frame number stuck after an overdue look, the next 5 completions ask for it 0 times, one
      after 2 ms does.
    - Ported from the SL 2's `0df6d3c` (its entry 108).
60. **Each time the device was added to the HAL's list, the driver told the HAL its DeviceIsAlive had changed, before the HAL knew the device.**
    - Symptom: [inferred for the SL 3] one "PropertiesChanged: the object is not valid" line in coreaudiod's log at each
      connect and each set-up-again, an error-looking line in every diagnostic. No audio effect. [measured on the
      Sixty-series driver, which has the same code: macOS 27.0.1.]
    - Cause: `notify_device_list_changed` sent `kAudioDevicePropertyDeviceIsAlive` on the device whichever way the list
      changed; while the device is being added the HAL hasn't set it up, so it has no such object.
    - Fix: DeviceIsAlive only when the device leaves the list (`device_published()` false); the plug-in's device list and
      owned objects change both ways, as before. The Sixty-series driver's fix, carried over (unification audit, 12-23).
    - Test: `make faulttest`: the stand-in HAL counts DeviceIsAlive by whether the device was listed; after the device is set
      up again, once while unlisted and never while listed (on the code before, FAIL). On a box: replug with coreaudiod's log
      open, no "the object is not valid".
    - Ported from the SL 2's `e54e635` (its entry 109).
61. **An open that failed after its HID pipes left the box looking open, and mute to commands.**
    - Symptom: [read; no case seen on a box] after a HID buffer allocation failed, every later open returned at once, so
      no buffer was allocated, no read queued and no status read: every command failed until an unplug.
    - Cause: `usb_open_hid_do` took the box for open when the device, the HID interface and both pipes were there; the
      buffers come after the pipes.
    - Fix: the box is open only once the open has got to the end (`g_hw_connected`). An open that failed part way is
      undone, and the next starts from scratch (entry 85). Found by the four drivers' lifecycle comparison (the same code
      in all four).
    - Test: `make faulttest`: each of the stand-in's two buffer allocations fails in turn (nil); the open fails, and the
      next allocates both, queues the read and marks the box connected.
    - Ported from the SL 2's `a88a09f` (its entry 111).
62. **Retries and settle checks ran against whichever box was attached by then, and a settle check could open one.**
    - Symptom: [read; no case seen on a box] after an unplug and a replug within 2 s, the first connection's settle check
      ran against the second, and its retries, if it was still retrying, ran beside the second's. A settle check on a box
      that wasn't open (after a fault, say) opened it, without the routing an open at connect sends, and without a relist
      check.
    - Cause: `connect_box`'s retries and `settle_check` checked only that a box was present; `settle_box` opened the box
      with `usb_ensure_hid`.
    - Fix: each connection has a number (`g_conn_gen`), counted up by each arrival and by the reopen of a restarted box;
      the retries, the settle check after connecting and the one after a wake carry the number of the connection they are
      for, and do nothing for another. The settle check runs only on a box that is open. Found by the four drivers'
      lifecycle comparison (the same code in all four).
    - Test: `make faulttest`: with a newer connection started, a settle check for the older sends nothing and its retry
      opens nothing; for the current one it runs; on a box attached and not open it opens nothing.
    - Ported from the SL 2's `b9f6e41` (its entry 112).
63. **A stream could start on a box being unplugged.**
    - Symptom: [read; no case seen on a box] a client's StartIO between an unplug's notification and its close opened the
      departing box's interfaces and queued transfers on it; the close then stopped that stream and recorded it for a
      resume.
    - Cause: `on_usb_removed` cleared `g_box_present` before taking `g_mutex`, and `StartIO` never checked it: it opened
      whatever box was still open, or could be found.
    - Fix: the unplug clears `g_box_present` under `g_mutex`, and `StartIO` refuses (`kAudioHardwareNotRunningError`) when
      it is false, so a stream either starts before the unplug, which stops it, or not at all.
      Found by the four drivers' comparison (the same code in all four).
    - Test: `make faulttest`: with a stand-in box open but `g_box_present` false, StartIO is refused and opens nothing; with
      it true again a stream starts (on the code before, the stream started).
    - Ported from the SL 2's `f5c386b` (its entry 113).
64. **The device was listed before the box was open, and after a refused first open, with the last connection's input safety offset.**
    - Symptom: [read; no case seen on a box] the HAL could read the device in its list from the moment a box arrived,
      before it was open; when the first open was refused (about 1 connect in 30), the HAL was told the device was there
      and set it up with the input safety offset of the previous connection's controller, then had to be set up again
      after the retry opened the box.
    - Cause: `on_usb_added` set `g_box_present`, which lists the device, before `connect_box`, and told the HAL after the
      first try whatever its result.
    - Fix: a box running its firmware is listed once its first open has settled (`g_box_settled`): when `connect_box`
      opened it, or after its last try. `hal_sync` tells the HAL whenever the listing differs from what it was last told
      (`g_hal_listed`, noted in `notify_device_list_changed` before the HAL is told). A box with no firmware running is
      listed at arrival, as before.
    - Test: `make faulttest`: a try that fails with one left tells the HAL nothing and lists nothing; the next, which
      opens the box, lists it and tells the HAL once; a last try that fails lists it once too.
    - Ported from the SL 2's `e80323b` (its entry 114).
65. **A box that restarted while streaming left its clients on a dead stream, and its new device's arrival sent commands to the old one.**
    - Symptom: [read; no case seen on a box] when a box restarts, its new USB device can arrive before the old one is
      removed. The arrival then routed the decks and set the rate through the old device's pipes (each command timing
      out), and the removal closed the old device and opened the new one without telling the HAL: the device stayed
      listed, its clients' stream had ended with the old device, and nothing told them to start again.
    - Cause: `on_usb_added` ran `connect_box` for any arrival, and `connect_box` found the old device still open; the
      removal's reopen kept the device listed throughout, so no notification was sent.
    - Fix: an arrival while a device is open (`g_dev_regid`) sends nothing and waits; the old device's removal opens the new
      one as a new connection (`connection_begin`, which the arrival uses too: the early read judged afresh and the input
      losses counted afresh, as the SL 3's own reopen did before the shared code) and, if clients were streaming, sets the
      device up again (`relist_device`), so the HAL tells them and they start again.
    - Test: `make faulttest`: with a stand-in box open, a new device's arrival (a service with a product name, as the
      running firmware has) sends no command and starts no connection (on the code before, the routing went to the open
      box). The removal's half needs a device still attached, which the stand-in can't report: on a box, restart it while
      streaming (`docs/TO-TEST.md`).
    - Ported from the SL 2's `8ae8028` (its entry 115).
66. **After a replug, the offset the HAL had read for the previous setup was compared with the new one's.**
    - Symptom: [inferred; no case seen on a box] after the box moved between a USB 2 and a USB 3 port, the relist check after
      its open could find the HAL's last read (for the old setup) different from the driver's choice, and set the device
      up again for nothing, or skip one it needed until the next idle second.
    - Cause: `g_hal_safety_us`, the offset the HAL last read, was kept across the device leaving the list.
    - Fix: `notify_device_list_changed` forgets it (-1: not read) when it tells the HAL the device has left the list; the
      HAL reads it again when it sets the device up. Found by the four drivers' lifecycle comparison (the same code in all
      four).
    - Test: `make faulttest`: after an unplug the offset read is forgotten, and the relist check after it does nothing (on
      the code before, the old read was kept).
    - Ported from the SL 2's `2416423` (its entry 116).
67. **A box arriving with its firmware cleared boot mode while another, with no firmware, was still attached.**
    - Symptom: [read; no case seen on a box] with a box with no firmware attached, a second box running its firmware
      arriving set the status's `boot_mode` to 0 until the next removal, so the firmware tools couldn't see the box
      needing its firmware.
    - Cause: `on_usb_added` set `g_boot_mode` false for every arrival with firmware.
    - Fix: the arrival leaves boot mode as it is; each removal works it out again from what is still attached
      (`scan_attached`), which covers every way out of boot mode (the device with no firmware going, or Rane's loader's).
      Found by the four drivers' lifecycle comparison (the same code in all four).
    - Test: `make faulttest`: with boot mode on, a box with firmware arriving leaves it on (on the code before, FAIL).
    - Ported from the SL 2's `bdf3f11` (its entry 117).
68. **A box that restarted dropped out of the device list for a moment without the HAL being told.**
    - Symptom: [read; no case seen on a box] when a box restarted and its new device arrived before the old one's removal,
      the removal marked the box gone (`g_box_present` false) while it closed the old device, then present again to open
      the new one. A HAL read of the device list in between found no device, though nothing had told it the device had
      gone or come back.
    - Cause: the SL 3's own removal handler cleared `g_box_present` before it knew whether a box was still attached.
    - Fix: the shared removal (`on_usb_removed`, `plugin/engine/lifecycle.inc.m`) clears it only when no box running its
      firmware is still attached, as the SL 2, SL 4 and Sixty did; the reopen keeps the device listed throughout. Lifecycle
      design C12.
    - Test: `make faulttest`: a restart while idle (the removed device the open one, a box with firmware still attached)
      never stores false to `g_box_present`, tells the HAL nothing, keeps the device listed and opens the new device as a
      new connection. With the removal changed back to the old form (marked gone, then present again), it FAILs.
69. **Sl3Api told a client that opened with the box attached nothing until the box went or came.**
    - Symptom: [read; no case seen] a client that opened Sl3Api with the box attached, and set its port-status callback,
      got no call until the box was unplugged or plugged in. Rane's Sl3Api calls it with `{1, 0}` at connect, the first
      after an open included.
    - Cause: Sl3Api recorded the box's state at the first open without a callback, on the reading that Rane's connects
      inside the first open, before a callback can be set. Rane's `ASl3ApiState::HandleDeviceConnected` (2.0.1f2, x86_64
      `0x3c8a`) runs from its monitor thread's device-added notification, after the open, and calls each client's port
      callback with `{1, 0}`.
    - Fix: Sl3Api on the shared Api core (`tools/RaneApiCore.inc.m`), whose first poll, 20 ms after the open, finds the box
      and calls every handle's port callback, as the SL 2's, SL 4's and Sixty's Apis do. The core asks the box `0x45` only
      where it defines `CMD_PORT_STATUS`; the SL 3 refuses `0x45`, and its connect reports `{1, 0}`, as Rane's. Sl3Api's
      exported symbols are unchanged (31). From the SL 2's c74ab2f.
    - Test: `make apicoretest`: two handles, 1 and 2, each with its callbacks; `{1, 0}` at connect, with neither `0x45`
      nor `0x13` sent; `sl3_get_usb_port_status` `{1, 0}`; a `0x39` report decoded to each handle once; the box going
      (`{0, 0}`) and coming back; closing; handle 3 after the last close. With the core asking `0x45`, the connect case
      FAILs. Serato DJ Pro 2.5.5 and `sl3apitest` on the box: `docs/TO-TEST.md`.
70. **The samples were converted by code of each driver's own, in four forms.**
    - Symptom: none: the same conversions, written four times over (the SL 2's and SL 4's word for word, the SL 3's
      and the Sixty's by their formats), so a fix to one reached the others only by hand.
    - Fix: `plugin/engine/samples.h`, shared, replaces the conversions in each driver and its mix header: the box's
      `<BOX>Mix.h` sets `SAMPLE_FORMAT` (S24 on the SL 3), and the header gives `sample_out`, `cap_frame_to_float` and
      `cap_frame_to_float_live`, chosen when the driver is built. Every conversion keeps its arithmetic. check-package's
      check 19 covers `plugin/engine/*.h` too. From the SL 2's 5272879 (its entry 121).
    - Test: `make mixtest`: the SL 3's clipping and known samples, and -1 to 1 out and back within two 24-bit steps,
      the early reader's conversion the same (11 PASS). The driver before and after (per-function disassembly, release
      and debug, both slices): identical.
71. **A firmware that answered the loader's version would have been taken for the loader.**
    - Symptom: none seen. The driver took any box answering `0x01` with 2.25 for Rane's RAM-loaded firmware loader
      (the bootstrap): loader mode, and no audio.
    - Cause: `version_is_loader` compared the version only. The loader also answers its own build stamp (`0x01`'s
      `[7..10]`, `0x4AD8F353`; docs/SL3-COMMANDS.md, the `0x01` row), which no firmware shares. Found by the bug review
      of the shared model code. From the SL 2's 330d7b0 (its entry 122).
    - Fix: the row's `bootstrap_stamp` (`SL3_BOOTSTRAP_STAMP`); `hw_read_version` reads the stamp, and a box is the
      loader only if version and stamp both match. It makes the update path's own recognition exact.
    - Test: `make faulttest`, the SL 3's row: 2.25 with the stamp is the loader; 2.25 with the 2.50 firmware's stamp, or
      none, isn't; 2.31 and 2.50, each with its own stamp, aren't. The stamp checked against Rane's loader image
      (stored at 0x800) and the 2.50 firmware's against its own.
72. **A box opened by a HAL thread before its arrival ran was never connected, nor any box after it.**
    - Symptom: none seen; the window is narrow. With a box's arrival held up on the hot-plug queue, a client's
      passthrough command (Serato DJ Pro 2.5.5, the panel, the flasher's version poll), a rate change or a configuration
      change opened the box from a HAL thread. Its arrival then waited for that device's removal as for an old one's: the
      device was never listed, and after the unplug every later arrival waited the same way, until coreaudiod restarted.
    - Cause: the open searched for a box whenever none was open, whether or not the hot-plug queue had begun a
      connection; and `on_usb_added` deferred on any open device, without comparing its registry entry ID with the
      arriving one's. Found by the lifecycle bug review, with a probe. From the SL 2's 9503329 (its entry 123).
    - Fix: `find_box_service` returns nothing until the hot-plug queue has begun a connection (`g_box_present`), so only
      it starts one; `on_usb_added` defers only for another device than the open one, and leaves the open one alone when
      it is already connected (the old one's removal came first and opened it).
    - Test: `make faulttest`: a box asked for before its arrival is neither searched for nor opened; the arrival of the
      device that is open connects it if it wasn't, and does nothing if it was. The "new device while the old one is
      open" case now tests the comparison (its two IDs differ).
73. **A box unplugged during a relist: the HAL was told the device left a second time.**
    - Symptom: none heard. Unplugged within the half second a relist takes (after a connect on USB 2, a safety-offset
      change, or a restart while streaming), the HAL got a second DeviceList change, and an IsAlive change for a device it
      had already dropped (the "object is not valid" case `notify_device_list_changed` avoids); the log said "Device set
      up again" for a device that wasn't.
    - Cause: the relist's delayed block told the HAL unconditionally. Found by the lifecycle bug review, with a
      probe. From the SL 2's 4786f76 (its entry 124).
    - Fix: the block ends with `hal_sync()`, which tells the HAL only if the listing changed (and applies the offset when
      it lists the device), and logs "set up again" only if the device is listed.
    - Test: `make faulttest`: a box unplugged during a relist, the HAL told once (fails before); and a box that restarts
      while streaming, the device out at once and back half a second later, its clients counted from zero.
74. **While a restarted box's new device waited, the old connection's settle check still talked to the old device.**
    - Symptom: none seen. With the new device's arrival first and the old one's removal later, a settle check queued at
      the old connect (+2 s) or at a wake (+4 s) falling between them sent HID commands to the dead device, each waiting
      out its timeout under `g_mutex` on the hot-plug queue, which delayed the removal and with it the new device's open.
    - Cause: the arrival that defers didn't end the old connection, so its queued work still passed the connection
      number check. Found by the lifecycle bug review, with a probe. From the SL 2's 6080dec (its entry 125).
    - Fix: the deferral moves `g_conn_gen` on, which ends the old connection's queued work; the removal starts the next
      connection as before. Commands from HAL threads (the passthrough) can still reach the old device until its removal;
      they are bounded by their timeouts.
    - Test: `make faulttest`: the old connection's settle check sends nothing once the new device waits (fails before).
75. **A restarted box's waiting device was never connected if something else closed the old one first.**
    - Symptom: none seen. With a restarted box's new device waiting for the old one's removal, a USB error that closed
      the old device first (`usb_fault`) left that removal not "ours": nothing was reopened. The box stayed listed but
      closed, with no connect-time setup (idle routing, rate) and no settle check, until a StartIO or a passthrough command
      opened it.
    - Cause: only the removal of the device that was open opened the waiting one. Found by the lifecycle bug review,
      with a probe. From the SL 2's fd7d318 (its entry 126).
    - Fix: the deferral keeps the connection number it ended and the old device's registry entry ID
      (`g_waiting_gen`, `g_waiting_old`); while no connection has started since, a removal that finds the old device no
      longer open opens the new one. Not keyed on "present and nothing open" alone, which any USB removal on the Mac
      would meet after a box that failed all its tries.
    - Test: `make faulttest`: the old device closed by a USB error, its removal still opens the new one (fails before).
76. **A client's deck change the box didn't report was undone at Serato's next launch, or after a replug.**
    - Symptom: on firmware 2.31, which sends no `0x39` for a client's `0x33`, the DJ's deck choice in Serato DJ Pro 2.5.5
      was put back as it had been at Serato's next launch, or when the cable was knocked mid-stream and the box came back.
    - Cause: `app_thru_note` (how Serato left its decks) and `box_leaving` (the routing to put back after a replug) read
      the status's `thru`, which follows the box's reports only. Found by the decks review. From the SL 2's
      8b60dc0 (its entry 127).
    - Fix: both read `g_routing_known`: what the driver set, what a client set through it (`deck_catch`), and the box's
      reports where those are the routing. The status still shows only what the box reported. One path for every box: the
      driver's own knowledge, not a branch for old firmware.
    - Test: `make faulttest`: a client's deck change the box doesn't report is kept as Serato's and put back after a
      replug (fails before). The deck cases' "the DJ sets the decks" step is now a client's command through the driver,
      then the box's report.
77. **The driver noted decks as set that the box hadn't taken.**
    - Symptom: none seen. A deck command that timed out or was refused (a box still starting up) was noted as done: the
      status showed a routing the box never confirmed, the log said "Analogue thru restored" or "Serato's decks put
      back", and Serato's kept decks and a replug's resume copied it.
    - Cause: `deck_write` ignored `hid_cmd`'s result, and `set_thru` returned true whatever happened. Found by the decks
      review. From the SL 2's 1ea27d5 (its entry 128).
    - Fix: `deck_write` returns whether the box took the deck (the SL 3 answers its `0x33`); `set_thru` notes only the
      decks it took, and if any wasn't, returns false and marks the decks owed. Owed decks are kept on every box, and the
      settle check sets them.
    - Test: `make faulttest`: deck commands the box doesn't take leave the known routing and the status as they were, are
      owed, and are set by the settle check. The fault harness's stand-in now takes deck commands as the box does (their
      tag back), and refuses them on request (`decks_refused`).
78. **Decks owed to Serato while idle were dropped by the settle check, and its stream then got every deck on USB.**
    - Symptom: none seen. Serato DJ Pro 2.5.5 asked for its decks and the box didn't take them; the settle check that
      followed, before Serato's stream started, put every deck on thru and dropped Serato's claim; its stream then put
      every deck on USB: the inversion `app_decks` exists to prevent.
    - Cause: with nothing streaming, the settle check paid owed decks by running the idle routing again, whatever they had
      been owed for. Found by the decks review. From the SL 2's c3235cf (its entry 129).
    - Fix: the settle check sets the owed decks as they were asked for, streaming or not; a later setting replaces them, so
      they are always the latest.
    - Test: `make faulttest`: Serato's decks owed while idle are set by the settle check as Serato's, and its stream keeps
      them (fails before).
79. **Owed decks were tried again only by the settle check, so decks owed after it were never set.**
    - Symptom: none seen. Decks the box didn't take at a stream's start long after the connect stayed on thru for the whole
      stream, with timecode to the mixer; at a stop, they stayed on USB with nothing streaming. Decks owed to Serato as it
      asked waited for the settle check even once its stream had started.
    - Cause: the settle check runs 2 s after a connect and 4 s after a wake, and nothing else tried owed decks again.
      Found by the decks review. From the SL 2's b32f6fd (its entry 130).
    - Fix: owed decks are tried again 500 ms later, up to four times, for as long as no other setting has been made and the
      box is the same connection (`owed_retry_later`); and a stream's start sets decks owed to it (Serato's). The settle
      check stays as a backstop.
    - Test: `make faulttest`: Serato's owed decks are set as its stream starts, and a stream's owed decks within a second.
80. **Serato's stream starting more than 5 s after it asked for its decks got every deck on USB.**
    - Symptom: none seen; the gap between Serato's asking and its stream isn't measured (a slow launch or library load).
      The decks went back on thru after 5 s, Serato's claim was dropped, and its stream then put every deck on USB, the
      Serato DJ Pro 2.5.5 inversion `app_decks` exists to prevent, for any deck Serato had left on thru.
    - Cause: the claim lasted only the 5 s wait; the stream's start didn't know whose stream it was. Found by the decks
      review. From the SL 2's a5b1c4d (its entry 132).
    - Fix: the right hold is Serato's own stream. The driver keeps the device's clients with their processes
      (`SL3_AddDeviceClient`, `SL3_RemoveDeviceClient`; `deck_client_added`), and the process that asked (`app_decks`,
      from the property write's process ID); `SL3_StartIO` notes the starting client (`g_starting_client`). The decks
      still go back on thru after 5 s, so turntables reach the mixer while Serato loads; when that process's stream
      starts, it gets its own decks, however late; another app's stream gets USB audio; the claim ends with the process's
      last client.
    - Test: `make faulttest`: Serato's stream starting long after it asked gets its own decks; another app's stream after the
      same wait gets USB audio; once Serato's process has gone, nothing is kept.
81. **A closed Api handle's callback could still run after its close returned.**
    - Symptom: none seen. The Api core calls each handle's callbacks on its poll queue from a copy of the open handles; a
      handle closed meanwhile, on the client's own thread, still had its callback called after `sl3_close` returned. A
      client that freed what its callback reaches on close (on quitting, or switching device) would crash.
    - Cause: `close_handle` didn't wait for the poll queue. Rane's library has the same window, wider (it walks its client
      map with no lock while its close erases from it): not a regression, but it breaks "no handle used after close".
      Found by the Api core review, with a harness. From the SL 2's 2e158c8 (its entry 133).
    - Fix: `close_handle` waits for the poll queue (`dispatch_sync`), unless called from it (a callback closing a handle):
      every block on the queue is a `POLL_Q_BLOCK`, which notes its thread. Written with calls known on macOS 12
      (`pthread_self`), and as a macro, not a function returning a block (that would need `objc_retainBlock`).
    - Test: `make apicoretest`: a handle closed while another's thru callback runs gets none of its callbacks once its
      close has returned (fails before).
82. **A box the driver never opened was waited for on every Api call.**
    - Symptom: none seen. If the driver can't open an attached box (macOS refuses the open, or something else holds the
      device), every Sl3Api command waited the full 2 s for it before failing: a client calling on its main thread would
      stall 2 s a call for as long as the box stayed so.
    - Cause: `ready_hal_device` waits up to `READY_WAIT_MS` for the driver to open a box that has just arrived, and nothing
      remembered that the wait for this same arrival had already timed out. Found by the Api core review. From
      the SL 2's 0b4b7fb (its entry 135).
    - Fix: `usb_registry_entry` gives the box's registry entry ID; the entry whose wait timed out is kept
      (`g_ready_timed_out`), calls for the same arrival return at once, and a new arrival (a new entry ID) is waited for
      again.
    - Test: `make apicoretest`: a box the driver doesn't open is waited for once (2 s), not again for the same arrival, and
      again for a new one (fails before).
83. **One failed status read told Sl3Api's clients the box had gone.**
    - Symptom: none seen on a box. The Api core polled the driver every 15 ms and took any poll that didn't find the box
      open (the status read failing once, the device list changing, coreaudiod restarting, the driver closing and
      opening the box again) for the box gone: every client got `{0, 0}`, then a fresh connect, as if it had been
      unplugged.
    - Cause: "gone" came from the driver's status, not from the USB device; Rane's libraries say it only when IOKit
      says the device has gone. Found by the Api core review. From the SL 2's 5c678bc (its entry 136).
    - Fix: no polling. IOKit's notifications for the box's USB device (arrival, removal: the only "gone", and only for
      the device the clients were told of, by its registry entry ID, which the status now carries); the driver tells
      the HAL when its queue or status changes (`prop_notify`), and the core listens to both and to the device list,
      moving its listeners to the device as the list changes and reading the queue as it does. Every event is handled
      on the core's queue (`EVENT_Q_BLOCK`). The connect sequence runs once for each device the driver opens; a
      different device open first says "gone" for the old one.
    - Test: `make apicoretest`: a failed status read and a reopen of the same device tell nothing; only the told
      device's removal is "gone"; a restart's new device first gives `{0, 0}` then its port; the listeners follow a list
      change and read what was queued meanwhile; a handle closed in the `{0, 0}` callback from IOKit doesn't deadlock;
      nothing asked with no handle open. On a box: `tools/lifecycle.sh`'s listen step (`docs/TO-TEST.md`).
84. **A deck switched by hand could be switched back by the driver's own paths.**
    - Symptom: none seen on a box; each window is short. A deck the DJ switched through a client (Serato, `sl3panel thru`
      or `usb`) went back to how the driver had it:
      - when switched while the settle check, after a connect or a wake, was reading the box's state;
      - when switched before an owed retry, up to 2 s after the box refused a setting;
      - when switched between a replug mid-stream and its stream's restart, up to 5 s.
    - Cause: a client's command updated only the routing the driver knows (`deck_catch`), and three automatic paths keep
      their own copy of the decks and write it back. The settle check compares the status with its copy from before its
      read, and a setting by hand didn't count as one made meanwhile (`g_thru_sets`). The owed retries put back
      `g_owed_thru`. A replug's restart puts back `g_resume_thru`. Ben's rule: "First onto the stream and last dj off the
      stream are the only times modes are set or reset automatically. All other settings are manual." Found by the
      fresh-eyes probe of the thru property's plan (12-25), as the property would have the same gaps. From the SL 2's
      9af9873.
    - Fix: one place for a setting by hand, `deck_manual` (shared `plugin/engine/deck.inc.m`), which `deck_catch` calls.
      It updates every copy: the routing the driver knows, the owed decks, a replug's decks and the settle check's count
      of settings.
    - Test: `make reporttest` (shared `tools/test-reports.inc.m`), each through `deck_catch`: a deck set by hand during
      the settle check, before the owed retry, and before a replug's stream restarts is kept. Each FAILs on the earlier
      `deck.inc.m`. Release driver: only `deck_catch` changes, function by function in both slices (the rest differ
      only in addresses).
85. **A USB call refused as the box was opened was ignored, and the box taken for open.**
    - Symptom: [read; no case seen on a box] a refused halt clear or first read was passed over: the open went on, no reply
      could arrive, and the box counted as connected with no version, serial or status. A refused configuration or pipe
      ended the open with no line in the log. And after a refused try at taking the HID interface back from another driver,
      the driver didn't try again until a replug.
    - Cause: the results of `configureWithValue:` and `clearStallWithError:` weren't read; a refused first read was left to
      the retry that serves an open box (`hid_read`), 100 ms later; and `g_hid_reconfigured` was set before the
      configuration was. An open that failed kept its HID interface for the next try, which can't work on an interface
      that has gone (setting the configuration again ends the interfaces open on it).
    - Fix: a refused step ends the open, with a line in the log saying which. Once the HID interface is open,
      `usb_open_hid` then undoes it all (`usb_release_hid`), and the next try, 100 ms later at connect, starts from scratch.
      While that interface is still to come, the device is kept, as before. The box accepts a halt clear on both HID
      endpoints, on firmware 2.50 and 2.31 and in Rane's loader [read: their disassembly], so checking the result refuses
      no working box. A read refused later, on an open box, is still tried again. Found by DJTTN, in a patch for the SL 4
      driver; the same code in all four.
    - Test: `make faulttest`, where the stand-in now refuses calls as well as throwing: each pipe, halt clear and buffer and
      the first read refused in turn; a refused configuration, then a HID interface that appears late; and an interface
      held by another driver with the configuration refused (each fails on the code before).
    - Ported from the SL 2's `a57244d` (its entry 138).
86. **A refused streaming setting was logged as "Failed to open Isoch pipes".**
    - Symptom: [read; no case seen on a box] when macOS or the box refused an audio interface's alternate setting 1, which
      has the isochronous endpoint, the stream didn't start and the log said only that. Which interface it was, and that
      the setting was refused rather than the endpoint missing, was lost.
    - Cause: the results of `selectAlternateSetting:` weren't read; the pipe asked for next wasn't there.
    - Fix: `open_isoch_pipe` selects the setting and opens the pipe, and logs which of the two failed, on which interface.
      As before, the audio interfaces are let go and the box stays open. Found by DJTTN, in the same patch as entry
      85's.
    - Test: `make faulttest`: the playback and the capture setting refused in turn: StartIO fails, the log names the
      interface, and the next stream starts on the same open box (fails before).
    - Ported from the SL 2's `5f3112c` (its entry 139).
87. **Input damaged on the way was counted as late, and missed input as both.**
    - Symptom: [read; not seen on a box] with a poor cable, plug, port or hub, some of the input's packets arrive damaged.
      The driver put silence in their place, as it should, and said nothing of them: a release build logged nothing. If
      ReadInput had wanted the frames by then, the status counted late input, and the Control Panel advised a longer input
      safety offset, which can't help. Missed input counted as late too, many times over, as each IO cycle counted.
    - Cause: the count was of ReadInput's symptom, a read it couldn't fill, not of what caused it.
    - Fix: each fault is counted by its cause, late, missed or damaged, at most once a second each
      (`plugin/engine/capture-faults.inc.m`; "Input that goes wrong is counted by its cause", above). The Mac's own
      controller errors count as missed. A stream with failed packets logs one line at its stop, with their statuses.
    - Test: `make faulttest`, "damaged, missed, late": each cause alone counts only itself, a mix counts each, constant faults
      count once a second, and an unplug, a stream's start and another stream's short read count nothing (fails before). On a
      box: `sl3dbg errpkts 20` *(hook)* makes packets damaged, `sl3dbg lose 50` *(hook)* missed ones.
    - Ported from the SL 2's `54ebc9b` (its entry 140).
88. **On a USB 2 controller, a stream's start still counted as late input.**
    - Symptom: [not seen on an SL 3] with the SL 2 on a 2010 MacBook Air (EHCI, macOS 12.7.6), hwtest's "early capture read
      working" failed with input late once in its 3 s. In 47 of the SL 2's streams there, every one of the 26 with IO buffers of 32
      to 128 frames counted one at its start, and 12 of the 21 with larger ones, at both rates [measured with the SL 2, 2027-01-01].
      The Control Panel would have told the owner to raise the input safety offset, which doesn't help. The SL 3's driver had
      the same guard, and starts playback with the same code.
    - Cause: once about 8 ms of input has come, `dp_start` queues playback's 256 slots on the queue that handles capture's
      completions. That took about 25 ms with the SL 2 there, with the count of captured frames standing still. Nothing is read
      early on such a controller, so a read in that time comes up short. Entry 48's guard had opened on a read just before it,
      which capture could fill. What the HAL gets is silence, next to the silence each stream starts with.
    - Fix: the guard (`g_rd_served`) opens only on a read capture can fill once playback has started (`g_dp_started`). The start
      still takes as long: only the count changes.
    - Test: `make faulttest`, "late input: a stream whose playback hasn't started yet": a short read before playback has started,
      and one just after, count nothing (both fail on the code before); one after capture has caught up counts. On a box: hwtest's
      "early capture read working" on a Mac with a USB 2 controller.
    - Ported from the SL 2's `60f288e` (its entry 141).
89. **On a USB 2 controller, a completion handler started late made a gap in the input.**
    - Symptom: [seen with an SL 2; not measured with an SL 3] on a 2010 MacBook Air (EHCI, macOS 12.7.6), 12 of 13 runs of 30 s
      with the SL 2 Control Panel open had 3 to 16 gaps, and none of 8 with it closed had any [measured with the SL 2, 2027-01-01]; the SL 2's
      1.5.0 the same. Input Late went up with them, and each new count had the panel draw its window again, which made the next
      gap. The SL 3's driver left the early read off there in the same way, and the panel is the same app.
    - Cause: ReadInput waited for the completion handler there, and the handler was started up to about 30 ms late while the
      panel drew its window. The USB side was on time: in all 488 late reads traced, the kernel had already finished every
      packet wanted. The early read was off there because the marks gave wrong lengths: the rest of a packet's last 64-byte
      block is written with it, and where its bytes could be traced they were audio of earlier packets.
    - Fix: on such a controller ReadInput reads the packets the kernel has finished, by the kernel's count (`cap_frames_ready`). A
      packet with no count yet, an error, or a sample that still has its mark is left to the completion. The SL 3's samples have
      no pad byte (c.f. the SL 2), so a sample has replaced its mark when any of its three bytes differs from the template's. The
      6 ms offset and the latency are as they were. If over 5% of the transfers read early turn out different at their completion,
      in a stream's first second or so, the driver logs it and reads nothing early until the box is connected again (`g_er_off`).
    - On every controller: a request's packets start with the status `kIOReturnInvalid`, which Apple's header says the kernel
      sets anyway, so a count seen before its status is left to the completion; and a packet whose count isn't whole frames is
      too, as the completion fills it with silence.
    - Test: `make faulttest`, "on a USB 2 controller, the packets the kernel has finished are read before their completion, by its
      count" (it fails on the code before), and the checks after it, and "the early read judged there". On a box: hwtest's "early
      capture read" *(debug)* on a Mac with a USB 2 controller, and `sinetest` with the Control Panel open.
    - Ported from the SL 2's `6e582ec` (its entry 142).
90. **On a USB 2 controller, a stream's second capture transfer could be counted wrong, and too much audio was sent.**
    - Symptom: [not seen on an SL 3: it comes from the code, and from the stand-in in `make faulttest`] on the SL 4, at 96 kHz on
      a 2010 MacBook Air (EHCI, macOS 12.7.6), one stream was silent from 0.56 to 1.97 s after it began, in 45 that were checked
      [measured with the SL 4, 2027-01-01]. None of an SL 3's 140 streams in hwtest on that Mac, 101 at 48 kHz and 39 at
      44.1 kHz, had a failed packet at its start [measured, debug build, 2027-01-01]; that is too few to rule it out.
    - Cause: macOS finished the stream's second transfer about 0.05 ms into its 1 ms, by its own time stamp, where the earliest
      otherwise was 0.84 ms. Its first packet had failed (`kIOReturnOverrun`), and the seven still to come were given as good and
      full, though six still held only the driver's mark [measured on the SL 4]. Why isn't known. Two faults in what the driver
      did with them:
      - the failed packet was filled and counted, though the timeline starts at the first good one after it: 6 frames too many at 48 kHz;
      - the full packets were counted as audio: a frame too many each (at 44.1 kHz a full packet isn't live audio, so
        they weren't).

      With both, the clock read up to 900 ppm fast and 13 frames too many were sent at 48 kHz [measured in `make faulttest`]. Whether
      that would silence an SL 3 isn't known.
    - Fix: `plugin/engine/capture-start.inc.m`, shared: a stream starts from the first transfer, after the one always discarded,
      that is whole, and packets before the timeline's start aren't counted ("A stream's first capture transfer", above). Such a
      stream's input and output start 1 ms later; a normal one's don't change.
    - The SL 3's own check, `cap_packet_written`, is the early read's (`cap_frames_ready`, entry 89): no sample still holds its
      part of the fill template.
    - Later in a stream such a transfer would still be counted as before. None has been seen there. That would need another
      check, as a loud sample can match its template by chance: at a start that costs 1 ms, later it would silence a packet.
    - Test: `make faulttest`, "a stream's start" and the six cases after it, at both rates. On the code before, 8 of the 14 fail.
    - Ported from the SL 2's `e6c430e` (its entry 143).
91. **Unplugging the box could crash the driver, on macOS 12 to 14.**
    - Symptom: on a 2010 MacBook Air (macOS 12.7.6), the driver's process ended by SIGSEGV as the box lost contact, in
      `hid_cmd`'s copy into the command buffer: once as a stream started, and once, in a test that unplugs the box while streams
      start over and over, in a client's command, at the first unplug [both 2027-01-02]. macOS starts the driver again. The code
      was the same in the four drivers, and in the SL 3's since 1.4.3.
    - Cause: the memory of an `ioDataWithCapacity:` buffer is the kernel's, mapped into the process. On macOS 12 to 14 the
      kernel's side of IOUSBHost keeps that mapping itself and removes it as the box's entry stops, whoever still holds the
      object [read in Apple's kernel, 12.6 to 14.6.1]. From then until the driver has closed the box, `bytes` points at nothing. A
      check beforehand can't help: the box can go between the check and the use. From macOS 15 the mapping is the
      process's, and stays until the connection is closed [read in 15.0 to 27.2].
    - Every use was open to it, each shown in the stand-in: a command, a report's completion, capture's completion, early
      read and next request, and playback's write and next request.
    - Fix: `plugin/engine/io-buffer.inc.m`, shared: the driver maps each buffer's pages a second time (`mach_vm_remap`) and reads
      and writes only through that. That mapping holds the memory, so after the box has gone a write goes to memory nobody
      reads, and the request after it is refused. On that MacBook Air, the box's answer to a USB request was read through such a
      mapping, which kept its contents once the buffer was let go of; mapping as many buffers as a stream has took 4.8 ms
      [measured, 2027-01-02].
    - With it: `usb_fault` waits for WriteMix again (`dp_stop`) before it lets go of the playback buffers. Without that, a stop
      whose aborts throw just as playback starts let go of them under it.
    - Not covered: the moment between a buffer being given and its second mapping being made. macOS normally refuses the mapping
      then, and the open fails with a line in the log.
    - Test: `make faulttest`: "the box goes …" at a buffer, a command and in mid-stream (on the code before, each access
      ends the test by a signal), "a stream maps each of its USB buffers once", and "a stop whose aborts throw, as playback
      starts". And the box gone at each USB call in turn, before it and after it, in eight things the driver does, and back or
      not: nothing crashes, hangs or stays locked, and the box that is back opens and streams. On a box: unplug it while
      streaming and while idle, with a client sending commands, on macOS 12 to 14.
    - Ported from the SL 2's `4cd0eb6` (its entry 144).
92. **On macOS 12 to 15, a stream could fail to start on a very busy Mac.**
    - Symptom: none seen on a box. In the SL 2's `make faulttest` on an overloaded Mac, StartIO now and then failed, with "macOS's
      USB frame number didn't change within 4 ms" in the log. It had changed: the driver had missed it.
    - Cause: the stream's first clock reference took three looks for a frame's start, of 1.3 ms each (`dp_ref_from_frames`). Where the
      thread loses its turn in all three, for about 1 ms or more each time, it sees the number go up by two or more and can't say when,
      and the stream was refused.
    - Fix: it looks on while the number changes between looks, for 500 ms at most (`FN_FIRST_MS`), until three frame starts are
      found within `FN_WIDTH_MS`, and else takes the tightest it has. A number that stays the same for 50 ms (`FN_STILL_MS`) is refused.
      Each refusal has its own line in the log. With nothing in the way a start takes as long as before: three frames.
    - `g_mutex` is held meanwhile, as through the whole of a stream's start: another app's start or stop, a command, a status
      read and the hot-plug queue (an unplug, a wake) wait for it. Audio doesn't: no stream runs, and it isn't on the USB queue.
    - Test: `make faulttest`: a start whose first looks each miss the change (refused on the code before), with every call held up by
      1.4 ms, and with one held up by 80 ms; the clock with every call held up by 0.3 ms; and both refusals.
    - Ported from the SL 2's `63768a3` (its entry 145).

## Testing

`make hwtest` runs the hardware tests in one go, in the order that needs the fewest physical steps, and
ends with a PASS / FAIL / SKIP summary (`ARGS="--loopback"` with the stereo loopback cable in, Left Deck Out
to Left Deck In: channels 3 and 4). It covers the status, Sl3Api as Serato calls it, the firmware `sl3flash`
would write, the channels, rate switching, thru switching, thru across a rate change, the phono
sensitivity, the input safety offset setting, the early capture read working (no cable needed), both of the
loopback's channels, the input peaks; at each rate, set in turn: restarts, no stale audio at stream start, glitches with no 0x37 heartbeat
sent (idle and under memory load), IO buffer sizes, the capture packet sizes, the early capture read and
the fault hooks; then the output volume and mute (and that they survive a replug), the level meters,
streams stopped under stress, each deck's LINE/PHONO switch, thru and the rate after a Mac sleep, and
unplug and replug while idle (with `sl3flash` finding no box while it is unplugged) and mid-stream.

The tools are in `tools/latency/` (build them with `make latency`). Its README covers the loopback setup,
what each tool does and the expected results. The main ones:

| Tool | What it does |
|---|---|
| `rtlat` | Round-trip latency through a loopback cable: hidden latency and estimated DVS round trip |
| `sinetest` | Plays a continuous 997 Hz sine through the loopback for N seconds. Flags any break in the sine recurrence (dropout, repeat, skip) and any drop in level |
| `dptest.sh` | `sinetest` for N s idle, then under `memload` (one thread per core, copying over buffers far larger than the cache), with the driver's counters (debug build) and the load applied in GB/s; PASS/FAIL |
| `restartcheck.sh` | Three streams in a row; each must start cleanly and find its clicks; PASS/FAIL |
| `sl3dbg` | Debug build only: stall the USB queue, error capture packets, switch the early read off |

`tools/install-sl3.sh` (run by `make install`) installs a build into the installed driver bundle (the
release package must be installed first) and restarts coreaudiod and the processes that go stale.
`--api` also installs a built Sl3Api into `Sl3Api.framework`, saving the previous one, which
`--restore-api` puts back.

**Debug build.** `make plugin DEBUG=1` defines `SL3_DEBUG`, which the driver passes on as `ENGINE_DEBUG`, the switch its code tests, and which compiles in the streaming diagnostics
(counters, the capture timing histogram, the WriteMix calling-pattern check) and the debug commands
(`sl3dbg`). A plain `make plugin` builds none of it, refuses every debug command, and logs only: driver
start, connect and disconnect, bootloader mode, opens that needed a retry, stream start and stop, sample-rate
changes, capture gaps, refusals and errors. Both builds play through the deep schedule.

**Superseded code, kept in history.** The SL 2 driver's history holds the shallow-queue playback path,
the late-write experiment and the workloop / real-time attempts (`docs/SL2-AUDIO-ENGINE.md` there). This
repository's history holds the OpenSL3 driver this one replaced, and the OpenSL3 bridge and tools.

**Driver counters.** The debug build logs `DBG dp` every ~2 s and a result line at stream stop. They should read:
- `late 0`;
- `unscheduled` flat after start-up;
- `enqueue refused 0`;
- `resyncs 0`;
- `playback packets failed on USB 0` of those completed (the result line only);
- sent − captured within ±2 of the reserve (2);
- `rewritten samples 0`;
- `capture packet errors` rarely above 0;
- `DBG early read`: `completion found 0 different`, `SILENCE (not captured yet) 0`, and a least margin
  above 0.5 ms (at the 1.5 ms input safety offset);
- `DBG capture packet sizes` (at stream stop): 5 and 6 frames at 44.1 kHz, 6 at 48 kHz, and `not live: 0`.

**Debug commands** (`tools/latency/bin/sl3dbg`, handled by the driver, never sent to the box):
- `stall <ms>`: hold the USB queue once, as a completion-delivery stall would. A stall shorter than the
  capture queue (about 250 ms) loses nothing; a longer one leaves
  a gap and a "not captured" line.
- `errpkts <n>`: treat the next n capture packets as damaged on the way (silence, and at the stream's stop the line with the
  packets that failed).
- `capdepth <n>`, `caplead <n>`, `playdepth <n>`: the next streams' capture requests in flight, how far ahead the first is,
  and the playback transfers queued (0: the driver's own), for finding a controller's limits (bug catalogue entry 52). The debug build
  logs each capture refusal with how far ahead it was, the requests in flight and how late the completion before it was handled.
- `lose <ms>`: the next capture request skips that many USB frames, so that much input is missed as after a long stall (the
  "not captured" line, silence, Input Missed), with playback and the USB queue untouched. The gap comes where the capture
  queue ends, its depth later.
- `noearly 1|0`: switch the early capture read off (on), as on a Mac where it can't work: the next
  stream judges it not working.

## Still open

What has been confirmed on the hardware is under "Results".

- **Two glitchy runs** (see Results), cause unknown, not reproduced.
- **The rate at power-up.** The firmware resets it to 44.1 kHz (`0x2259`, docs/SL3-COMMANDS.md), but one box
  on firmware 2.50 read 48000 from `0x30` after a plug-in, before anything sent `0x31` [reported by an SL 3
  user, #2]; a 1 kHz tone also read 919 Hz with the stream declared at 44.1 kHz. Perhaps the box keeps the
  last rate, or that firmware differs from the image read. No behaviour depends on it: the driver sets the
  rate at every connect.
- **Control bytes 4–7 of each deck's block** are passed to the DSP with unknown meaning (two 0–127 values at
  96, two flags at 0). One of them may be a level.
- **The overload flags**: probably the six inputs in channel order. Seen: flag 3 set by the Left deck's
  left input (a loopback cable on that deck with the deck on thru is an analogue feedback loop: the flag set
  and the box's overload light came on; switching the deck to USB broke the loop and cleared it).
- **The firmware tools on a box with no firmware.** `sl3flash` has updated a running box (2.31 to 2.50,
  `tools/firmware/README.md`). A box with no firmware (Rane's loader path, which only an interrupted update
  produces), and `Installer/Update-Firmware.command` and the SL 3 Control Panel's "Update Firmware…" and
  "Restore Firmware…" writing a box end to end, are in `docs/TO-TEST.md`.
- **One missed millisecond of capture with Serato** (see §8), cause unknown. Not HID traffic: 60 s glitch
  tests with 100 and then 500 harmless HID queries a second through the driver (`0x0a`, `0x35`; far more
  than the overload reports' ~30 a second) had no glitch, no capture gap and no input dropout, with capture
  completions no later than usual (8.5 ms at most). A lead not followed: two capture completions delivered
  out of order would show as exactly this (the later one fills the earlier frame with silence).
- The output side (2 ms safety offset + 1.5 ms output latency) is set by the 1 ms write guard and 1 ms
  transfers; shorter transfers or a smaller guard might save up to ~1 ms [untested].
- **A new input safety offset without the device leaving the list.** Today the driver takes the device out of the
  device list for half a second (`relist_device`), which an app holding it idle sees as the device going away. A debug
  build can use a configuration change instead (`sl3dbg cfgsafety 1`: `RequestDeviceConfigurationChange` with its own
  action, the offset applied in `PerformDeviceConfigurationChange`). The test, on a box: with a debug build and
  `cfgsafety 1`, `sl3panel safety 4` with an app holding the device idle; the log must say "the HAL read the input
  safety offset: 4.0 ms" with no device list change, the app must keep the device, and in a stream after it the `DBG early read` lines' least margin must be
  about 3.6 ms, not about 1.1 ms (the margin is the offset the HAL uses less about 0.35 ms idle, as measured on the SL 2;
  `rtlat`'s estimate can't tell, as it adds the offset the driver reports). If it passes, the release build changes over to it.

[early-read]: early-read.html
