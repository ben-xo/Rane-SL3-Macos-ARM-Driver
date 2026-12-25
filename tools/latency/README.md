# Latency and glitch test tools

<!-- per-device { -->
These tools measure what a DJ feels: the round trip from a deck input, through the computer, back out to
the deck output, and whether that audio ever breaks up. They come from the SL 2 driver, where they took
the estimated DVS round trip from ~105 ms to 12.2 ms measured at a 128-frame IO buffer and 9.3 ms at a
64-frame one, with no glitches under load. The SL 3 driver shares that engine: on an SL 3 it measures
11.8 ms at a 128-frame IO buffer and 8.5 ms at Serato's 48 frames (48 kHz; see "Expected results" and
`docs/SL3-AUDIO-ENGINE.md`, "Results").
<!-- } -->

Most of them are the same in the four drivers (`tools/shared.txt`), and the measurement tools work with any
CoreAudio device. The scripts read the driver's log subsystem and its tag from `tools/device.sh`, and the device's name from `tools/facts.sh` (from `tools/device.sh` for a driver with several models).
`dptest.sh` and `restartcheck.sh` take the
loopback from `SL_LOOP_OUT` and `SL_LOOP_IN`, the output played into and the input it comes back on, which hwtest sets, or
`SL_LOOP_CH`, one channel for both. By themselves they use the loop in hwtest's device block, `LOOP_CH` and, where the loop comes back on another channel, `LOOP_IN_CH`: Left Deck L, channel 3. <!-- per-device: the default channel -->
<!-- per-device { -->

`tools/hwtest.sh` reads `SL_LOOP_CH` too (3 if unset), so the loopback can go on any channel, out to in on the same one.
<!-- } -->

## Setup

1. Build the tools: `make latency` (into `tools/latency/bin/`).
2. Connect a **stereo loopback cable** (a red and white pair) from Left Deck Out to Left Deck In, L to L and R to R: <!-- per-device: the loopback, switch and install script -->
   channels 3 and 4 on the SL 3 (channels 1-2 are Aux, 3-4 the Left deck, 5-6 the Right deck). Use nothing else on <!-- per-device: the loopback, switch and install script -->
   that output: the tools send clicks and loud tones into it. One channel is enough for every tool but `chancheck`, <!-- per-device: the loopback, switch and install script -->
   which hwtest runs once to check both. <!-- per-device: the loopback, switch and install script -->
3. Set the Left deck's LINE/PHONO switch to **LINE**. A line-level signal into the phono preamp clips, <!-- per-device: the loopback, switch and install script -->
   and the glitch test then reports a glitch at its first analysed sample. <!-- per-device: the loopback, switch and install script -->

   The cable can stay in after the tests. With nothing streaming the deck is on analogue thru, which <!-- per-device: the loopback, switch and install script -->
   makes a loop through the cable; that is harmless, though the box's overload light comes on (overload <!-- per-device: the loopback, switch and install script -->
   flag 3, the Left deck's left input). <!-- per-device: the loopback, switch and install script -->
4. Install the driver build under test: `make install` (add `DEBUG=1` for the driver's counters and <!-- per-device: the loopback, switch and install script -->
   `sl3dbg`), which builds it and runs `sudo tools/install-sl3.sh`. The script replaces the binary inside <!-- per-device: the loopback, switch and install script -->
   the installed driver, so the release package (`Installer/RaneSL3-macOS-Universal.pkg`) must be <!-- per-device: the loopback, switch and install script -->
   installed first. Run the script directly for its other options: `--api` also installs a built Sl3Api <!-- per-device: the loopback, switch and install script -->
   (`make api`), saving the previous one; `--restore-api` puts that back. <!-- per-device: the loopback, switch and install script -->

## Running everything

`make hwtest` runs the SL 3's hardware tests in one go (`tools/hwtest.sh`) and ends with a PASS / FAIL / <!-- per-device: the box -->
SKIP summary; the full output goes to a log file it names. It runs them in the order that needs the
fewest physical steps:

<!-- per-device { -->
1. with only the box attached: the driver's status, Sl3Api as Serato DJ Pro 2.5.5 calls it (`sl3apitest`,
   both slices), that the box runs the firmware `sl3flash` would write (`sl3flash --check`, which only
   reads the box), the channels CoreAudio publishes and a capture stream delivers, sample-rate switching,
   every deck between USB audio and thru (`sl3panel usb` and `thru`), the decks held on USB audio across a
   stream restart and across a rate change (`ratechange-thru.sh`), the input safety offset setting, the
   early capture read working, and the phono sensitivity;
2. with `ARGS="--loopback"`, which says the loopback cable is in (the tests play clicks and a loud tone
   into Left Deck Out): the loopback's gain (a tone through the cable, read on the driver's meters: no cable,
   or the LEFT (3-4) LINE/PHONO switch on PHONO, fails it), its two channels (a different tone on each at the
   same time: each must come back on its own input and no other) and the input peaks of `sl3panel stream`; then at
   each of the box's rates, which hwtest sets in turn and puts back after: `restartcheck.sh`, `startcheck`
   (no stale audio at stream start), a 30 s glitch test (with no 0x37 heartbeat sent), IO buffer sizes from
   32 to 512 frames (recording the round trip at each), and with a debug build `dptest.sh`, the capture
   packet sizes, the early capture read under a 20 ms stall and the `sl3dbg` fault hooks (a USB stall,
   errored capture packets); then once the output volume and mute (it puts your volume and mute back
   afterwards) and the level meters. With a debug build, with or without the cable, `stopstress.sh`;
3. steps for someone at the box: flipping each deck's LINE/PHONO switch, sleeping and waking the Mac
   (thru and the rate set again afterwards), and unplugging and replugging while idle (with `sl3flash
   --check` finding no box while it is unplugged) and while a (silent) stream runs. They all come last,
   and the loopback cable can stay in. There is no separate gate: the first step, the AUX (1-2) switch,
   waits up to `HWTEST_GATE_WAIT` (default 900 s) for someone to walk to the box, and if nobody flips it,
   every step at the box is skipped. Each later step waits up to `HWTEST_WAIT` (default 300 s) until it
   sees the change, so nothing needs typing. A step nobody does is reported as SKIP with the reason, not as
   a failure. `ARGS="--no-physical"` leaves out the steps at the box, and `--only-<section>` or
   `--no-<section>` any part of the run (`docs/TEST-DESIGN.md`, "Sections").
   Each instruction is two lines: the instruction first, `>>> <text>`, then
   `    (waits up to <n> s for the change; <id>)`. It's the format the SL and Sixty test scripts share, so a
   watcher can grep for `>>>`. The prompts name the LINE/PHONO switches as the box labels them: AUX (1-2),
   LEFT (3-4), RIGHT (5-6). The summary at the end gives the counts, each failure with its reason, what
   wasn't tested and why, and the test configuration (box, firmware, rate, link, hubs, build, macOS).
<!-- } -->

Run it in a Terminal window, so the steps show as they come up. A release build skips the tests that
need the debug build's counters and hooks; run it again with a debug build to cover those.

## Tools

Each tool takes the device, its channels and its rate once, at the start. A channel is its number, from 1, or its name as the
device gives it (`run.h`'s `channel_arg`); a tool without the device's rate stops rather than assume one. `rtlat`, `sinetest`, `startcheck`,
`meters`, `chtone`, `chancheck` and `chrec` stop, saying so (exit status 3), if the device goes away (the box unplugged, the
driver reloaded) or its rate changes while they run, rather than report what they measured after it: run the
tool again. `chrec` with `-` for the WAV only holds a stream open, so it runs on through a rate change and
stops only if the device goes away. `run.h` has this, the same in all four drivers.

They also report as they go: their output is line-buffered, so a pipe gets each line as it's printed;
`sinetest`, `rtlat`, `chrec` and `chtone` say how far they've got on stderr every 10 s in a terminal; and
Ctrl-C (or SIGTERM) ends a run early, with the results so far marked "cut short" rather than nothing. A
second Ctrl-C quits at once.

| Tool | What it does | Pass |
|---|---|---|
| `bin/rtlat <device> <out-ch> <in-ch> [clicks] [buffer]` | Round-trip latency. Plays clicks, finds them in the input, and reports the latency the HAL's timestamps don't account for ("hidden") and the estimated DVS round trip | every click found; hidden latency close to the driver's reported total |
| `bin/sinetest <device> <out-ch> <in-ch> <seconds> [buffer] [samples-file]` | Glitch test. Plays a continuous 997 Hz sine and checks every captured sample against the sine recurrence: any dropout, repeat, skip or click breaks it. Analysis starts after the first second. Each glitch is given with the Mac's time, a "FOUND:" line sums them up, and `[samples-file]` gets the samples around each of the first 10 | "0 glitches, 0 level drops" |
| `bin/chancheck <device> <out-L> <out-R> <in-count>` | Which input each of two looped-back outputs comes back on: a different tone on each for 2 s, then each one's level in every input, in dB against what was played. The output volume has to be at 0 dB. hwtest judges it ("loopback channels"): a silent, swapped or misplaced channel | about 0 on its own input, -80 or lower elsewhere |
| `dptest.sh <seconds> [keep]` | `sinetest` idle, then under `memload`, plus the driver's counters from its log (debug build) and the load `memload` applied. Its last line says what each half found, and when; with `[keep]`, the samples around each glitch go to `<keep>-idle-samples.txt` and `<keep>-loaded-samples.txt` | prints PASS |
| `bin/memload [-t threads] [-m MB-per-thread] [-s seconds]` | A memory-bandwidth load: one thread per core, each copying over buffers far larger than the cache, so the memory system is loaded, not only the cores. At most a quarter of the Mac's memory, and 8 GB, so it never swaps. Runs until stopped (or for the seconds given) and prints the load it applied: "memload: N threads x M MB: X GB/s for S s" | — |
| `stopstress.sh [streams]` | Streams stopped while the early capture read runs: 50 (or the number given) 1 s capture streams, each with a 20 ms USB stall from the debug build's hook just before it ends. Every stream must record, and the driver's host process must survive them all. Debug build only; "not run" (exit 2) on a release build or with no device. hwtest runs it as "stops under stress" | prints PASS |
| `ratechange-thru.sh` | The decks' routing across a sample-rate change mid-stream: a 6 s stream, the rate changed 2 s in, the routing read back throughout must never show thru, and the stream must record to its end; then the rate put back, and thru within 5 s. The driver's log must show the stream restarted, both rate changes, and one thru restore after the stream's last stop. It reads the rate once and puts it back. hwtest runs it as "thru held across a rate change" | prints PASS | <!-- per-device: a row the SL 2 and SL 3 have -->
| `restartcheck.sh` | Three streams in a row: each must start cleanly and find all its clicks, and the driver's host process must survive them (`SL_DRIVER_BUNDLE`, default `SL3Device.driver`). What each stop left behind must pass `tools/stoplog.sh`, the rule `make validate` uses. It reads the rate once, at the start. With no device or no driver host it says "not run" (exit 2) | prints PASS | <!-- per-device: a row the SL 2 and SL 3 have -->
| `driver-host.sh <bundle>` | Prints the pid of the process CoreAudio runs a HAL driver in, "Core Audio Driver (<bundle>)", e.g. `driver-host.sh SL3Device.driver`. A crash in the driver restarts that process, not coreaudiod, so the survival checks (`hwtest.sh`, `restartcheck.sh`) watch it. On a macOS that runs no such processes at all, it prints coreaudiod's pid (the driver is hosted there) and says so on stderr. Exits 1 if the driver has no host (it isn't loaded) | a pid | <!-- per-device: a row the SL 2 and SL 3 have -->
| `bin/startcheck <device> <out-ch> <in-ch> [runs]` | Stale audio at stream start: a stream that plays a tone on output <out-ch>, then a silent one recorded on input <in-ch> through the loopback; any signal in the silent one is the earlier stream's audio sent again when capture restarted. It fails, saying why, if a channel isn't one of the device's, IO doesn't start, the silent stream records too little, or the tone doesn't reach the input (no loopback between those channels) | "0 of N" |
| `bin/sl3dbg stall <ms> \| errpkts <n> \| lose <ms> \| capdepth <n> \| caplead <n> \| playdepth <n> \| noearly 1\|0 \| reserve <n> \| oldclock 1\|0 \| cfgsafety 1\|0 \| fault \| relist` | Debug build only: test hooks that stall the driver's USB queue, error capture packets, lose input, switch the early capture read off, change the box's playback reserve, or take the USB clock from frame numbers, as on macOS 12 to 15; `cfgsafety 1` has a new input safety offset reach the HAL by a configuration change, the device staying listed (on trial); `fault` closes the box as after an exception in a USB call, and the next use opens it again; `relist` sets the device up again, as a new safety offset does. (The input safety offset is a setting in every build: `sl3panel safety <ms>`.) | — | <!-- per-device: the debug hooks -->
| `bin/chtone <device> <seconds> <ch...>` | A 440 Hz tone on chosen output channels, the way Audio MIDI Setup's test tone plays it | heard on each channel |
| `bin/chrec <device> <seconds> <out.wav \| ->` | Starts IO from cold and records every input channel, reporting when signal first appears and any dropouts (32 or more silent frames in a row); with `-` for the WAV it only holds a stream open, counting the frames and keeping none | no dropouts |
| `envelope.py <wav>` | Peak level of channel 1 of a `chrec` recording in 100 ms windows | — |
| `bin/devlist [uid-prefix]` | Every CoreAudio device, or those whose UID starts with the prefix: "<UID>, tab, <name>", one a line. `tools/lifecycle.sh` counts a driver's devices with it | — |
| `bin/listencheck <device> <status-fourcc> <queue-fourcc> [seconds]` | A client that listens to the driver's status and report queue instead of polling them, and follows the device through changes of the device list: one line per notification, timed. `tools/lifecycle.sh`'s listen step runs it | — |
| `bin/devprobe <device>` | Dumps the HAL properties that output-device pickers check: each stream's channels, the stereo pair and the channel layout | — |
| `bin/setrate <device> [rate \| try <rate>]` | Prints a device's sample rate and the rates it lists. Given a rate it lists, asks for it; one it doesn't list, it refuses, as where the box chooses its rate; `try` asks anyway, and passes if the rate stays | — |
| `bin/volctl <device> [get \| <dB> [channel] \| main <0..1> \| mute \| unmute]` | Prints or sets a device's output volume and mute through the properties Audio MIDI Setup uses: `<dB>` sets the main volume, or with a channel number that channel's; `main` sets the virtual main volume the way the volume keys do. Note that `rtlat` reads quieter clicks one to three frames later (its fixed threshold catches the converters' pre-ringing sooner on a loud click), so compare latency at the same click level | — | <!-- per-device: a row the SL drivers have -->
| `bin/meters <device> [seconds] [every]` | Reads the SL 3 driver's level meters (`sl3m`, what the control panel shows) for a while and prints each input and output channel's highest peak in dB, once at the end, or with `[every]` a line per that many seconds, with its time. They move only while an app is streaming | — | <!-- per-device: the meters property -->
| `ratetest.sh <device> <rate> <back>` | Speaks a sentence on the device and switches its rate mid-sentence | speech continues at the right pitch | <!-- per-device: the meters property -->
| `logq.sh [minutes] [lines]` | The driver's log, with coreaudiod's and Audio MIDI Setup's relevant lines | — |

Also in `tools/`: `install-sl3.sh` installs a driver build and restarts coreaudiod and the processes that <!-- per-device: the install script -->
go stale when it restarts; `restart-audio.sh` does the restart alone.

## Expected results

<!-- per-device { -->
On an SL 3 (firmware 2.31), 128-frame buffer:

- `restartcheck.sh`: three streams, each "DVS round trip est. 11.8 ms (4/4 clicks)" at 48 kHz (12.4 ms at
  44.1 kHz), then PASS.
- `rtlat "SL 3" 3 3 20 48` (Serato's 48 frames at 48 kHz): "DVS round trip est. 8.5 ms".
- `dptest.sh 30` (debug build): "0 glitches" idle and loaded, `memload`'s GB/s for the loaded run, then PASS.
- `DBG capture packet sizes`: 5 and 6 frames at 44.1 kHz; at 48 kHz 6, with about 0.5% of 5s and 7s.
- The fault hooks (debug build). The sizes of the gaps are the SL 2's [measured on an SL 2]; on an SL 3, hwtest's
  "fault hook" tests check only that the stall's gap is logged, that playback stays matched to capture after the
  errored packets, and that the stream carries on.
  - `sl3dbg stall 300` during a `sinetest`: one gap, shorter than the stall (the one-millisecond capture transfers
    already queued keep receiving audio, so only the rest is lost: 256 of them, about 50 ms lost for a 300 ms stall),
    the driver logs "Capture: N ms not captured", and the stream carries on.
  - `sl3dbg stall 150`: no gap (on USB 2, with no early read, the input reaches the HAL late, as silence).
    `sl3dbg stall 20`: no gap (the early capture read covers it).
  - `sl3dbg errpkts 20`: a gap of about 3 ms, sent − captured within ±2.

The SL 2 driver (the same engine) at 44.1 kHz, for comparison:

- `restartcheck.sh`: three streams, each "DVS round trip est. 12.2 ms (4/4 clicks)" at a 128-frame
  buffer, then PASS.
- `rtlat "SL 2" 1 1 20 64` (a 64-frame buffer): "DVS round trip est. 9.3 ms".
- `dptest.sh 60` (debug build): "0 glitches" idle and loaded, then PASS.
- The debug build's `DBG dp` counters (`logq.sh`): late 0, unscheduled flat after start-up, enqueue refused
  0, resyncs 0, sent − captured within ±2, rewritten samples 0. Its `DBG early read` lines: completion
  found 0 different, SILENCE (not captured yet) 0, least margin above 0.5 ms.
<!-- } -->
