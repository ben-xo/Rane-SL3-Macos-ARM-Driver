# Changelog

All notable changes to the Rane SL 3 macOS driver are documented in this file.

## [Unreleased]

### Added
- The test kit ends with an optional question: where you heard about the project.
- The test kit, `make hwtest` and `make validate` say when macOS is about to ask about the microphone, which it takes the SL 3's inputs for, and wait for the answer; if it's refused, they say how to allow it, and record no silence as a result.
- The diagnostic gives the counts macOS keeps for each USB port between the Mac and the SL 3 (connections, failed enumerations, failed addresses and overcurrents), where macOS has them, and the test kit compares them at its start and end: a poor cable, plug or port shows there.
- If the SL 3 was disconnected during the test kit when no step asked for it, the kit asks once, at the end, whether you unplugged it.
- `CREDITS.md` names the project's contributors and testers. The README links to it, the installer's last page thanks them by name, and the test report form says that whoever sends one is added unless they'd rather not be.
- The SL 3 Control Panel's About box shows the app's version and links to the project's page on GitHub.
- The driver's settings property (`sl3c`): each deck's phono sensitivity, as the driver reads it from the SL 3, set through it a deck at a time, and each change announced, a client's through `sl3h` included, so a client listening to it sees a change at once.
- The driver's thru property (`sl3t`): a deck set through it as by hand, and each change of a deck's thru announced, so a client listening to it sees a change at once.
- An EEPROM recovery guide, `tools/firmware/RECOVERY.md`, and its Raspberry Pi script, `tools/firmware/pi/pi-eeprom.py`, shared with the SL 2 driver: writing the boot EEPROM directly with a SOIC-8 clip, for an SL 3 that no longer enumerates; it writes and verifies only the firmware image's bytes, so the phono sensitivities are kept. Not yet tried on an SL 3: the chip's part is inferred from the size the firmware reads.
- `sl3flash` and `sl3dump` answer `--help` (what they do, each option and the exit statuses) and `--version`, without looking for a box; `sl3dump` refuses an option it doesn't know instead of taking it for the file name.
- For developers: `make format` lays out the Swift, to the settings in `.swift-format`; the C and Objective-C are still laid out by hand.

### Changed
- `sl3panel stream` gives CoreAudio's error when a stream can't start.
- The hardware tests ask for the loopback cable, or a switch in the wrong position, before each group of loopback tests and wait until it's right, instead of failing the tests: `make hwtest ARGS="--loopback"`, and `make validate` before the round trip.
- The SL 3 Control Panel says when input from the SL 3 was damaged on the way, how often since it was connected and when last, with what to try. `sl3panel status` shows it ("Input Damaged"), and the status carries it (`in_damaged`, `in_damaged_at`).
- Input that goes wrong is counted by its cause, at most once a second each: late (it came after it was needed), missed (the Mac didn't collect it) or damaged on the way (a poor cable, plug, port or hub). The SL 3 Control Panel's "Input dropped out" is now "Input late", `sl3panel status` says "Input Late" and "Input Missed" (they were "Input Dropouts" and "Input Lost"), and missed or damaged input no longer adds to it, so no warning hides another. The driver logs any damaged packets when a stream stops.
- The SL 3 Control Panel gives each warning in one short line, with a button that opens what it means and what to do about it over the window, which no longer grows with it.
- The test tools and the download's test kit take the SL 3's facts that its model table holds (its name, USB IDs, rates, channels, decks and switches) from `tools/facts.sh`, which `make facts` writes from the table, instead of keeping copies; the kit and the diagnostic now also recognise an SL 3 at its alternate USB ID (`0x0003`).
- The SL 3 Control Panel reads and sets the phono sensitivities through the driver (`sl3c`) instead of sending the SL 3 commands of its own, says so when the box doesn't take one, and its pickers follow a change made elsewhere at once.
- The SL 3 Control Panel switches a deck's output through the driver (`sl3t`) instead of sending the SL 3 a command of its own, and its switches follow a change Serato or `sl3panel` makes at once, not up to half a second later.
- The SL 3 Control Panel shows the box's channels in its Audio section: "6 in, 6 out".
- The SL 3 Control Panel names each pair of channels as the driver names them in Audio MIDI Setup: "Aux (1/2)", "Left Deck (3/4)" and "Right Deck (5/6)", in its meters and thru switches alike.
- Sl3Api no longer polls the driver: it learns of the SL 3 arriving and going from macOS's USB notifications, as Rane's did, and of its reports and connection from the driver, which now says when they change. Serato DJ Pro 2.5.5 and other clients hear "unplugged" only when the SL 3 is, not when the driver reopens it, coreaudiod restarts or one read fails.
- The driver's status (`sl3s`) takes the layout the four Rane drivers share (`plugin/RaneStatus.h`, replacing `plugin/SL3Status.h`): the USB link and power supply move to the SL 2's places as 32-bit fields, the overload flags to byte 160, and the status adds the box's rate, the model, whether a stand-in runs and the open device; the driver, Sl3Api, sl3panel and the Control Panel read it together, as the package installs them.
- `extract-sl3-firmware.py` finds the firmware images by their contents, so it also takes Rane's Mac packages from 1.3.4f1 to 2.0.0b3, which carry the same firmware 2.50 at other offsets.
- The SL 3 Control Panel shows a box on firmware older than 2.50 the update first, in a view the size of its "No SL 3 connected" notice: the box's firmware, the one recommended, and "Update Firmware…"; "Not Now" shows the full panel. Audio keeps working meanwhile.
- `Update-Firmware.command` downloads Rane's SL 3 driver zip from inMusic's servers (Rane's owner) first and the Internet Archive after, and uses the file from either only if its SHA-256 is Rane's original's.
- A double-click install ends with the SL 3 Control Panel open (`Install.command`, or the package opened in Installer); an install from the command line, or a managed one, opens nothing.
- `sl3flash` writes firmware older than 2.50, Rane's last, only with `--force`.
- The SL 3's firmware is 2.50, Rane's last: the testing docs no longer present 2.31 as a firmware the driver is built for; the SL 3 Control Panel offers to update it.
- The settle check after a connect or a wake turns the SL 3's reports on again even while streaming, as the SL 4's does, so a lost try at connect no longer leaves the driver without the box's reports until it is replugged.
- The driver's status takes a deck's thru from the SL 3's own report only, no longer from a client's command: firmware 2.31, which doesn't report it, is shown as out of date instead.
- sl3apitest expects the box's thru report on every firmware; it no longer skips that check below 2.50.
- sl3panel's status shows the power supply as the driver keeps it, and flags firmware older than 2.50 in red, naming what updates it, as sl4panel and sl2panel do; its watch no longer prints a line for firmware 2.31.
- The download's instructions are the project's own README.md, English and then Spanish, in place of README.txt and Español/LEEME.txt: one text to read and to keep right. Its lines are wrapped and its links' addresses are at the end, so it reads well as plain text too.
- The driver reads the SL 3's replies and reports by the rules the four Rane drivers share: any refusal (0xFD to 0xFF) with the command's tag answers it at once, and a report of the box's own is told from a late reply by a zero tag or Rane's vendor ID.
- The Control Panel's power supply row is the driver's status, on every firmware, and the app no longer asks the box for it: on firmware 2.31, which doesn't report the supply, the row shows what the driver read as the box connected, and the firmware row says to update.
- The driver's status says whether the SL 3's power supply is plugged in the way the SL 2's and SL 4's do: 2 = plugged in, 1 = not, 0 = not known yet on this connection (it had been the box's own 1 or 0).
- What the driver reads from an SL 3 it has just opened (version, USB link, serial, USB ports, reports, state) is one shared code path with the SL 2, SL 4 and Sixty-series drivers; it now also asks for the USB ports, which the SL 3 refuses at once, so the status's ports stay 0.
- As it starts, the driver logs each SL 3 it can see on USB, with its product ID and whether its firmware runs, or that it sees none, as the Sixty-series driver does: a diagnostic then tells a driver that can't see the box from one that saw it and failed to open it.
- The package's build (Installer/build-pkg.sh), its install scripts, Distribution.xml and title strings are one template shared by the four Rane drivers, with the names from tools/device.sh; the package installs the same files as before.
- Install.command, Uninstall.command and Control-Panel.command are one template shared by the four Rane drivers: each reads the driver's names from tools/device.sh, beside it in the download, and keeps only what is the SL 3's own in its device block.
- The installer's texts, the test kit and the hardware tests no longer remark on what is not timed or tested yet: `docs/TO-TEST.md` is the list of what is still to test on a box.
- The SL 3 Control Panel says when the SL 3 is connected but the driver isn't loaded, and when the driver is loaded but has no device for a connected SL 3 ("The SL 3 isn't ready": unplug it and plug it in again), as the Sixty-series panel does.
- Diagnostic-Capture.command opens a Finder window with its file selected, as the test kit does with its zip, and no longer asks you to read the file first; it, Test-Kit.command and the README say to run one of the two, not both, as the kit's zip has the diagnostic in it.
- The test kit's "Connect the SL 3" prompt says that typing n skips it, and a skip is recorded as one, not as the SL 3 not being seen.
- The README advises users of older USB 2 Macs: heavy background work can cause brief input dropouts, so close other apps while playing.
- `make flashstandintest` and `make flashimagetest` keep what they print, a refusal included, in `build/flashstandintest-<date>-<time>.txt` and `build/flashimagetest-<date>-<time>.txt`, so their result can be read after the window is closed.
- The credits in the download, the installer's pages and the commands name both authors: "by pepelee and Ben XO" at INSTALLATION COMPLETE and on the Control Panel command, with Instagram @benxo under @pepeleedj, in English and Spanish.
- The SL 3 Control Panel's level meters follow the volume slider's curve, from -64 dB (the bottom of the volume's range) to 0 dB: a full-scale signal with the slider at a quarter reaches a quarter of the meter. They were linear in dB from -60 dB, so a slider near the bottom still showed the meters half full.
- `Install.command` says which version it replaces and with which, and the installed version at the end, and says the installation failed if the driver on the Mac isn't the package's; the installer's log (`/var/log/install.log`) has the versions too.
- The Control Panel is more compact, has the same layout on every version of macOS, and fits on a 13-inch MacBook Air's screen.

### Fixed
- The glitch test (`make hwtest`, `make validate`) fails when its tone doesn't come back at all; it passed on silence.
- The test kit counts a step as answered only if the driver had the SL 3 and something played through it: Serato with no stream on the SL 3 is a FAIL, and so is a status read while the driver doesn't have the SL 3.
- The test kit still writes its zip, and stops what it was playing, when its window is closed before the end; it ended with nothing.
- The test kit and the diagnostic say so when the driver is installed but macOS isn't running it (the kit's `auto.host` is a FAIL); they, and the hardware tests' check that the driver survived, could take coreaudiod for the driver's process and find nothing wrong.
- When a stream can't start because the playback or the capture interface's streaming setting is refused, the driver's log says which one and why; it said only "Failed to open Isoch pipes". Found by DJTTN (bug catalogue entry 86).
- A USB call refused while the driver opens the SL 3 now ends that try, with a line in the log, and the next try starts from scratch: the driver had carried on, and could take a box for connected that would never answer. Found by DJTTN, in a patch for the SL 4 driver (bug catalogue entry 85).
- A deck switched by hand (from Serato or `sl3panel`) is no longer switched back by the driver after a replug, a setting the SL 3 refused, or the check after it connects or wakes (bug catalogue entry 84).
- `sl3flash --backup-only` on a box with no firmware takes Rane's bootstrap when it is the only image in the folder, where it refused it as unknown.
- Sl3Api tells a client the box is connected (`{1, 0}`) when it opens with the box attached, as Rane's does, where it waited for the box to go or come.
- An SL 3 that restarts no longer drops out of the Mac's device list for a moment, unannounced, while the driver closes the old device and opens the new one (bug catalogue entry 68).
- With one SL 3 with no firmware and another running its firmware attached, the status keeps saying boot mode after the second arrives, until the first is unplugged; it had said no (bug catalogue entry 67).
- After a replug, the driver no longer compares the input safety offset the Mac read for the previous connection with its choice for the new one, which could set the device up again for nothing when the SL 3 moved between a USB 2 and a USB 3 port (bug catalogue entry 66).
- An SL 3 that restarts while streaming (a power glitch, a firmware reset) no longer leaves its apps on a silent stream: the driver sets the device up again, so they start again on it; and the old device, still open as the new one arrives, is sent nothing meant for the new one (bug catalogue entry 65).
- The SL 3's device appears in the Mac's device list once the driver has opened the box (or tried for a second and failed), not before: the Mac no longer sets it up with the last connection's input safety offset when the first open is refused, and no longer sees the device before the box answers (bug catalogue entry 64).
- A stream can no longer start on an SL 3 that is being unplugged, or when none is attached: StartIO is refused, and the unplug marks the box gone under the driver's lock (bug catalogue entry 63).
- After a quick unplug and replug, the first connection's retries and settle check no longer run against the second, and a settle check no longer opens an SL 3 that isn't open, which sent it no routing (bug catalogue entry 62).
- An open of the SL 3 that failed part way (a buffer not allocated, after the pipes were open) is finished by the next one; it had been taken for open, and the box then answered no command until it was unplugged (bug catalogue entry 61).
- Connecting the SL 3, or the driver setting its device up again, no longer leaves a "the object is not valid" line in coreaudiod's log: the driver no longer tells the HAL about a device it hasn't set up yet (as the Sixty-series driver does).
- The installer's pages and the README call each deck's switch "LINE/PHONO", as it is printed on the SL 3 and as the Control Panel says, not "Phono / Line".
- The SL 3 Control Panel on macOS 12: the input and output meters line up in one column, as on macOS 13 and later; each started where its deck's name ended.
- On a Mac with a USB 2 controller, the SL 3 Control Panel warns when the input safety offset is under the driver's own (a setting kept from 1.4.x, say), and `sl3panel status` marks an offset that is a setting and no longer says it allows for the missing early read when it doesn't (bug catalogue entry 58).
- On a Mac with a USB 2 controller, the driver keeps 256 ms of capture and playback queued, as on USB 3, so a busy moment up to about 250 ms no longer breaks the SL 3's output there either (bug catalogue entry 53).
- On a Mac with a USB 2 controller, the driver no longer logs "Capture enqueue refused" as a stream stops: it was the stop's own abort, not a limit of the controller, and hwtest's restarts failed on it (bug catalogue entry 52).
- hwtest's "fault hook: errored capture packets" accepts sent − captured within ±2 frames of the 2 the driver keeps in reserve, not of 0, so a good stream that ends at 3 no longer fails it.
- On a Mac with a USB 3 controller, a busy moment up to about 250 ms no longer breaks the SL 3's output either: the driver keeps 256 ms of playback queued, not 128. A longer one had left Serato in REL playing late for the rest of the set (bug catalogue entry 51).
- On a Mac with a USB 3 controller, a busy moment no longer loses the SL 3's input ("N ms not captured"): the driver keeps 256 ms of capture requests queued, not 64, so a stall in the Mac's USB completions up to about 250 ms loses nothing (bug catalogue entry 50).
- The SL 3 Control Panel's level meters are green up to -12 dB, yellow up to -3 dB and red above, each part in its own colour, as in 1.4.4; in 1.5.0 the whole bar took the colour of its level.
- On a Mac with a USB 2 controller, a stream's start no longer counts as late input: every start of an app's audio could add one, and the SL 3 Control Panel then advised a longer input safety offset, which doesn't help (bug catalogue entry 88).
- On a Mac with a USB 2 controller, the SL 3's input is read as soon as macOS has each packet, not when it tells the driver, so a delay in telling it no longer makes a gap: with an SL 2 on a 2010 MacBook Air there was one about every 5.5 s while the Control Panel was open (bug catalogue entry 89).
- On a Mac with USB 2, a fault that could make playback go silent for a moment, just after it starts, is fixed (bug catalogue entry 90).
- On macOS Monterey (12), Ventura (13) and Sonoma (14), the driver could crash if the SL 3 was unplugged or lost its connection while in use, and the sound stopped until macOS started the driver again. It no longer does (bug catalogue entry 91).
- On macOS 12 to 15, an app's audio could fail to start if the Mac was very busy at that moment. The driver now keeps trying for up to half a second (bug catalogue entry 92).
- On macOS 12 to 14, `sl3flash` no longer crashes if an SL 3 with no firmware is unplugged while `sl3flash` loads Rane's bootstrap into it. It ends with an error that says what failed.
- Installing an older version over a newer one installs it: the installer used to report success and leave no driver on the Mac. 1.5.0 and earlier still do that, so to go back to one, run `Uninstall.command` first.
- What the download's commands print fits a Terminal window of 80 columns, in English and Spanish: longer lines were cut in the middle of a word. `sl3flash` keeps to 80 columns too, but for its last line.

## [1.5.0] — 2026-12-18

### Added
- `make hwtest`'s audio section checks both channels of the looped deck ("loopback channels"): a different tone on L and R at the same time, each of which must come back on its own input, at the loop's gain, and on no other. It catches a silent, swapped or misplaced channel, which no other test shows. The setup check names the lead at fault, and every text asks for a stereo cable from the deck's output to its input. `tools/latency/bin/chancheck` does the measuring.
- `sl3panel watch [seconds]` shows the SL 3's state, then each report the box sends as it arrives, with its time, its bytes and what it says: the power supply going in or out, the LINE/PHONO switches, the decks' outputs and the overload flags. It only reads. A box on firmware 2.31 sends no report for its power supply or its outputs.
- The SL 3 Control Panel shows whether the SL 3 is on external power, "Yes" or "No", and follows the power supply as it is plugged in and unplugged. A box on firmware 2.31 doesn't report it, so there the app asks every 2 seconds while its window can be seen. `make controlpaneltest` tests it on a stand-in driver.
- `sl3panel status` shows the output and input latency the driver reports.
- The driver logs a report from the SL 3 of a type it doesn't know, once each time the box connects. Firmware 2.31 and 2.50 can't send one. `make hwtest` fails on one, and `make reporttest` tests the logging on a stand-in.
- The SL 3 Control Panel says when the Mac missed input from the SL 3, how often and when last, with what to try, in place of the advice to raise the input safety offset, which can't help then. `sl3panel status` shows "Input Lost".

### Changed
- `make package` (check-package, check 5) fails on a script with a single quote in the word of a `${NAME:-word}` expansion (any of `-`, `=`, `?` and `+`, with or without the colon) outside a double-quoted part of it and outside a `$(...)` in it: macOS's bash 3.2 reads it as an opening quote, and the script can still parse, as something else.
- `make package` (check-package, check 17) fails on a tracked text file that cites a source or doc file by line number (`file.m:<n>`, `#L<n>`, "line <n>" with a file name, "(:<n>)"), which goes stale; `docs/OPEN-QUESTIONS.md` cites each place by a heading, catalogue entry, function, name or quoted phrase.
- `restartcheck.sh` and `dptest.sh` take the loopback as `SL_LOOP_OUT` and `SL_LOOP_IN`, the output played into and the input it comes back on, each alone; `SL_LOOP_CH` still sets both.
- `sl3panel status` gives the box's "Serial Number" (its USB serial string, the same on every SL 3), as the SL 2's panel does.
- `make hwtest` records its results under the names the four Rane drivers share, listed in `tools/hwtest-tests.txt`; `check-package.sh` (check 11) fails if hwtest records a name the list doesn't have. Results from before this change used these names:
  - "Sl3Api, arm64" → "Api framework, arm64" (Sl3Api in the detail)
  - "Sl3Api, x86_64 (Rosetta)" → "Api framework, x86_64 (Rosetta)" (Sl3Api in the detail)
  - "sample rate 48000 -> 44100 -> 48000" (or from 44100) → "sample rate" (the rates in the detail)
  - "LINE/PHONO switches reported" → "input switches reported" (the LINE/PHONO switches in the detail)
  - "thru and rate after the Mac sleeps" → "after the Mac sleeps"
  - "volume and mute survive a replug" → "settings survive a replug"
  - "check with the box unplugged" → "check while unplugged"
  - "the other sample rate" is gone: hwtest runs the tests that depend on the rate at each rate
- `tools/hwtest.sh` has a device block, between two `# ====` rules at its top, as `tools/validate.sh` has: the SL 3's names, USB IDs, channel and deck counts, its three LINE/PHONO switches, the times its header gives, and its phono sensitivity test, with hooks for a device's own tests.
- `tools/hwtest.sh`'s progress labels take their times from the device block (`T_RESTARTS` and the rest, with where each was measured), and say "(not yet timed)" where a key is empty. The SL 3's come from its validation run of 2026-12-12.
- `make hwtest` tests every rate by itself: it sets each of the box's rates in turn and runs the tests that depend on the rate at each (restarts, stale audio at stream start, the glitch tests, IO buffer sizes, and in a debug build the capture packet sizes, the early capture read and the fault hooks), each result's detail starting with its rate, then puts back the rate it found. `make validate` no longer runs a second debug hwtest at the other rate, nor `restartcheck.sh` as an extra check.
- `make hwtest` streams the driver's log to a file for its whole run, synced to disk every second, and its checks read the driver's lines from there, so a crash can't take the last lines; under `make validate` it reads validate's stream instead of starting a second. The driver's log lines the checks look for are declared once, as `LOG_*` keys in hwtest's device block, which validate reads; one a driver doesn't log is reported "not checked".
- `make hwtest` passes its loopback to `restartcheck.sh` and `dptest.sh` as `SL_LOOP_OUT` and `SL_LOOP_IN`.
- `tools/hwtest.sh --help` prints what it tests and how, from its header.
- `make hwtest` checks the channels CoreAudio publishes for the box, 6 in and 6 out, and that a capture stream delivers 6 ("channels", with `devprobe` and `chrec`, as the SL 4's).
- `make hwtest` runs `tools/latency/stopstress.sh` itself, in a debug build, with or without the loopback cable ("stops under stress"); `make validate` no longer runs it as an extra check.
- `make hwtest`, while the box is unplugged in the idle replug, checks that `sl3flash --check` finds no SL 3 ("check while unplugged"; SKIP with no firmware images installed), only when no Rane device is on USB, by `tools/firmware/rane-attached.sh`; `make validate` no longer runs it as a hook, and `make hwtest` builds `sl3flash` for it.
- `tools/latency/bin/startcheck` takes the output and input channels apart (`startcheck <device> <out-ch> <in-ch> [runs]`, the Sixty-series' form), and `make hwtest` gives it the loop's output and input; on the SL 3 they are the same channel.
- `make hwtest`, in step 1, checks that the box runs the firmware `sl3flash` would write ("firmware is the one the flasher would write": `sl3flash --check`, which only reads the box, has nothing to do; SKIP with no firmware images installed, or where the box runs newer firmware than the image); `make validate` no longer runs it as an extra check.
- `make hwtest` runs `tools/latency/ratechange-thru.sh` itself ("thru held across a rate change"); `make validate` no longer runs it as an extra check, and runs none for the SL 3.
- `make hwtest`, on a device without analogue thru (NDECKS_THRU=0), skips "thru held across a stream restart" and leaves thru out of the sleep and replug checks, so the Sixty-series can share it.
- `make hwtest` switches the three decks to USB audio and back to analogue thru with `sl3panel usb` and `sl3panel thru`, the status following each way ("thru switching", from the SL 4).
- `make hwtest --loopback` streams with `sl3panel stream` as the test kit does, the looped-back deck's input carrying its quiet tone every second, and no input NaN ("input peaks", from the SL 4).
- `tools/hwtest.sh`'s body (all but its device block) is the same in the four Rane drivers: `tools/shared.txt` lists it, with the names its device block sets, and `tools/hwtest-tests.txt`, so `check-package.sh` (check 16) fails on a mismatch. Its header names when the steps at the box come in one line, "not yet timed on this model" where the device block has no times, and check 11 asks for that one line.
- The test kit's Serato step asks for Serato DJ Pro 2.5.5 to be opened, by the copy's name, then for a track to be played; a copy already open stays open. Finding and opening it is now the same code in the SL 2, SL 3 and SL 4 kits.
- `make hwtest`, where the box sets the rate (the SL 4's SAMPLE RATE switch; not the SL 3, whose rate the Mac sets), holds a stream open across the rate change it asks for at the box, and the decks must stay on USB audio through it ("thru held across a rate change"); on the SL 3 the test runs as before.
- `tools/latency/bin/chrec <device> <seconds> -` only holds a stream open: it counts the frames and keeps none, so its memory stays the same however long it runs.
- `make kittest` (`tools/kit/kittest.sh`, shared with the SL 2 and SL 4): the test kit's Serato step, the diagnostic's Serato list, and validate's Serato step and driver-log check, with stand-ins; it needs no box and opens no app.
- The docs record a second SL 3's hardware results, reported on #35 (firmware 2.50, macOS 26.5.2, 48 kHz), in `docs/OPEN-QUESTIONS.md`; the README, the instructions, `docs/COMMUNITY-TESTING.md` and the test results form say "tested on two SL 3s" instead of one.
- The docs record what an SL 3 user reported on #2 (firmware 2.50 on Linux: the channel order, implicit feedback, the decks' fallback to thru, the clock requests that stall), the rest of #35's results, a 30-minute soak of 2026-11-17, and the diagnostic's time with an SL 3 attached.
- `docs/MAINTAINING.md`, for the maintainers of the four Rane drivers: how a change to a shared file gets into all four, box runs, and reviewing a pull request. A pull request template asks what changed, what it was tested on, and for `make validate`'s summary, which the test report form takes too.
- `make package` (check-package, check 16) prints a NOTE, and passes, when a file the four drivers share was changed; it fails in the maintainers' strict mode (`git config rane.maintainer true`, or `make package STRICT=1`).
- `make validate`'s summary gives the home folder as `~`, so it can be pasted without the Mac's user name, and marks its lines about times as for the maintainers.
- `CONTRIBUTING.md` starts with how to test the driver, asks a contributor to change this repository only, and no longer asks for signed commits. The flasher's read-only `sl3flash --check` may run with a box attached (`AGENTS.md`, "Safety first").
- The download has `tools/device.sh`, the SL 3's details (its names, USB IDs and the driver's files), which the test kit and the diagnostic read; `make validate` and `make hwtest` read the same file.
- `make package` also checks the package's list of files (`Installer/package/payload.txt`), its receipt, its pages and the version of the kext `Info.plist` Serato DJ Pro 2.5.5 looks for; its checks are now the same script in all four drivers.
- `sl3flash` looks for the box before it reads the firmware images, so with no SL 3 attached it says "no SL 3 found" whether or not the images are installed; and the last line it prints is its whole verdict. `make flashstandintest` runs it against a stand-in box.
- The latency tools stop, saying so (exit status 3), if the device goes away or its sample rate changes while they measure; Ctrl-C ends a run early and keeps its results so far; `meters` can print a line per interval; and `chrec` is the same file in all four drivers.
- `make validate-together WITH="<checkout> <checkout>"`, for the maintainers: the validation passes of several drivers at the same time, each on its own box, in one window with one administrator approval and one set of steps at the boxes (`docs/TEST-DESIGN.md`, "Several boxes at once"). It also opens each driver's test kit and reads what each box reports for its power supply. A `make validate` by itself is unchanged.
- The debug build counts the playback packets that USB reports as failed: the result line at stream stop gives the count, and the first 8 in a stream are logged with their status and time. The release build is unchanged.
- `tools/latency/stopstress.sh` and `tools/latency/ratechange-thru.sh` are the same files in the other Rane drivers that run them: they take the device's facts from `tools/device.sh`, not from environment variables, and `tools/shared.txt` lists them, so a change to one reaches every driver. `stopstress.sh` gives its result first, then each stream that didn't record; `ratechange-thru.sh` counts the driver's log lines from its own stream's start, so an earlier stream's thru restore can't count as a second one.
- `make hwtest` keeps the whole output of a test that fails, beside its timings, and the reason it gives names the file. For a glitch it also gives the time, which half of `dptest.sh` it was in (idle or under load) and how many playback packets USB reported as failed, and keeps the samples around it. `tools/latency/bin/sinetest` gives each glitch with the Mac's time, and takes a file for those samples.
- `make hwtest` and `make validate` word the same result and the same prompt the same way on every driver: which side set a rate ("set on the Mac", "set on the box"), what the firmware check compared, the looped-back deck by its printed name, which other switch moved and to where, and each cable and switch by name in every prompt ("Plug the SL 3's USB cable back in."). The round trip is set beside the one measured before at the rate in use.
- `make validate` shows hwtest's counts as that step's result while the run goes, not the name of its timings file.
- `make validate-together` opens with when you're needed and for how long, with each box's cable in a table, and during the run says only what it is doing and when you're needed next. Where you're needed at the boxes, the Mac says so out loud, twice in a full run, through its own speakers if its sound goes to a Rane box; it no longer beeps at each prompt.
- `make validate-together`'s power supply step counts as tested only if the box's reading changes or you type y; Return leaves it out, and n at the start leaves it out on every box.
- `make validate`'s Serato step asks you only to open Serato DJ Pro 2.5.5 and quit it once its decks appear: nothing has to be played. In a joint run the test kit leaves out its quiet tone and its power supply question, and asks for a track on a deck in INT, judged on screen, as the loopback cable is in.
- `make hwtest`, `make validate` and `make validate-together` take the same options for running a part of a test: `--only-<section>` or `--no-<section>`, for debug, basics, audio, switches, sleep, replug, serato, kit, power and flash (`--help` lists them, from `tools/sections.sh`). Such a run says so in its verdict ("PASS, only serato and power (not a full validation)"), lists what wasn't asked for, asks only for the cables and the approval it needs, and doesn't install a package that is already installed. `make validate`'s Serato step is part of every run where the device has one, and `--serato` is gone.
- A plain PASS from `make hwtest`, `make validate` or `make validate-together` means everything ran. Otherwise the last line names each section that nobody did, or that somebody skipped ("PASS, but power wasn't done (not a full validation)"), still with exit status 0. Once a wait shows that nobody is at the box, the steps after it don't wait again.
- `make validate-together`'s power supply step asks for a 7.5 V power supply, as one fits all three SL boxes. It reads the box again after a stream, so a supply that the box reports late isn't taken for one being unplugged, and it says so if the reading comes and goes.
- `sl3panel` has the same commands as the other SL drivers' panels. `rate` shows or sets the sample rate (`sr` still works); `sens` alone, or with a deck, shows the phono sensitivity; `--help` lists everything; and `status` says "yes", "no" or "not known" for the SL 3's power supply ("Ext. Power"; it was 1 or 0). `rate` and `sens` check that the box did it. Wrong usage exits with 2, no box or a refusal with 1, and a box that goes away with 3.
- The installer's first page lists the macOS versions the driver is for, Monterey (12) to Golden Gate (27), and `LEEME.txt` says how to uninstall it, as `README.txt` does.
- The installer, README.txt and LEEME.txt say that an Intel Mac that had Rane's original driver loaded needs a restart.
- The diagnostic covers the last 24 hours, not 30 minutes, and adds the USB hubs between the SL 3 and the Mac, the process that runs the driver, and that process's errors. It still keeps no names.
- The SL 3 Control Panel says so when a deck doesn't switch between USB and Thru, and its messages for no SL 3 and for firmware that isn't running are shorter.
- `tools/latency/bin/devprobe` has to be given the device's name. It and seven more of the test tools are now the same files in the Rane drivers that have them (`tools/shared.txt`).
- The builds fail on a system call that isn't known to be on macOS 12 (`tools/check-macos-calls.sh`, `tools/macos12-calls.txt`; `make macos-calls` builds the program that looks them up on such a Mac).
- On older Macs with USB 2 only (EHCI), the driver chooses a longer input safety offset by itself, 6 ms, as input can't be read early there. Every other Mac keeps 1.5 ms, and a setting you chose comes first. Measured with an SL 2; not yet with an SL 3.
- The driver keeps two samples in reserve in the box's playback, so its audio can't slip by a sample when another box streams on the same USB bus (seen on an SL 2). The output latency reported is 2 samples more (bug catalogue entry 47).
- `make hwtest` on a device with no switches and no steps of its own no longer ends "but switches weren't done".
- `make validate-together` leaves the power supply step out on a device whose driver doesn't report one, instead of ending "but power wasn't done".
- `make validate-together` says "That's everything from you, thank you. The rest runs by itself." when nobody is needed any more.
- `make validate` and `make validate-together` say at the start if something, such as Internet Sharing, keeps the Mac from sleeping, and hwtest names it.
- `make hwtest`'s "IO buffer sizes" also shows how many samples the driver had too late to send at each size (debug build).
- The test kits of all three SL boxes ask the same about Serato DJ Pro 2.5.5: what the decks show when it opens, then whether any track plays cleanly for about a minute. The SL 3's also asks what Deck 3 (AUX) showed.
- `make hwtest`'s "early capture read working" passes on a USB 2 (EHCI) controller when the driver says the early read isn't possible there and no input dropped out; `tools/macos12-calls.txt` and `tools/macos-calls.m` are one list for all four Rane drivers.
- `make validate`'s Serato step and the test kit open Serato DJ Pro 2.5.5 themselves, and ask you to only if macOS doesn't. When both run together it opens once.
- The SL 3 Control Panel's note under the decks says that the first app to play switches them to USB, or Serato to how you left them, and they go back to Thru when the last one stops.
- The SL 3 Control Panel's level meters update 20 times a second, each one colour for its level, and are drawn without the rest of the window: with the panel open, it and its window took about three quarters of a core on an old Mac (measured with the SL 2's). The window is also drawn again only when something in it changes.
- `make package` first runs `make hosttests`: every test that needs no box (`mixtest`, `flashargstest`, `kittest`, `reporttest`, `faulttest`, `paneltest`, `controlpaneltest`), so no package is built from a tree that fails one. They took about a minute.

### Fixed
- The test kit's Serato step found Serato DJ Pro 2.5.5 only under the name "Serato DJ Pro.app", so it skipped a renamed copy; it now finds every copy by its bundle ID, names the 2.5.5 copy in its prompt, and says which versions it found when there is none. The diagnostic lists every copy, with its version (from the SL 2's 398e4b8).
- `make hwtest`'s "thru switching" waits for the previous test's thru restore, and for every deck on thru, before it switches them to USB audio; that restore could land inside the test, which then passed even if `sl3panel usb` did nothing, or failed though it worked (found by the SL 4 and SL 3; from the SL 2).
- `make package VERSION=x.y.z`, and `Installer/build-pkg.sh x.y.z` run by itself, give every part that version: the control panel app, and run by itself the driver, `sl3panel` and Sl3Api too, kept the `VERSION` file's. `make package` (check-package, check 2) fails on a package whose parts disagree (reported by pepeleedj on #35).
- `Uninstall.command` says it removes "the firmware image on this Mac" ("la imagen de firmware de este Mac"), not "the installed firmware", which could be read as the firmware in the SL 3. What it removes is the same.
- `make package` (check-package, check 2) names an Api framework that is missing from the package, instead of stopping there with no message.
- `sl3panel stream` shows a NaN at an input wherever it is in a buffer; an ordinary sample after it, in the buffer or on the pair's other channel, hid it, so `make hwtest`'s "input peaks" could pass with a NaN at an input. `make paneltest` checks it with no box.
- `make hwtest`'s "sample rate" fails when the driver's rate can't be read, and says so; it gave another reason.
- `make validate` reports a build or an install that fails as a FAIL with make's last line, not as a step "not run". With an older package still in `build/`, a failed package build could end in PASS, that older package tested; now nothing is installed. A failed debug install is no longer said to be the box not coming back.
- The check that the driver's transaction lists can't cross a memory page (`make check-txlists`, run by `make plugin` and `make hwtest`) fails if it can't read the driver, or if either of its two slices is missing; it passed with nothing checked. `make validate` fails if the installed driver fails it, and no longer counts that hwtest as "not run", which could end in PASS.
- `make validate` fails when a step that had to run didn't, with the reason: the box missing or in its bootloader as hwtest starts, or a pre-check that stopped the run. Each was "not run" before, and the run could end in PASS without its tests. Only Serato, the test kit and the power supply can be "not run", and only while the box is there. `make validate-together` fails if a box it was given isn't tested.
- `sl3panel status` gives "Ext. Power" as the box reports it at that moment. It gave the driver's copy, which changes only when the box sends a report of its own, and firmware 2.31 sends none for it.
- Uninstall.command also removes macOS's record that the package is installed.
- `tools/latency/bin/sinetest` stops if it can't read the device's sample rate. It assumed 44100 Hz, and would have reported glitches that weren't there.
- `make hwtest`'s "no unknown reports from the box" reads the system log: it gave `log show` arguments that it refuses, and passed without reading anything. A log that can't be read is now a FAIL there, and the test kit, the diagnostic and `restartcheck.sh` say so instead of showing nothing.
- The driver streams on macOS 12 to 15: those don't have the USB call its timing came from, so every release since 1.4.0 gave no sound there. On those it finds the start of each USB frame from the older call (bug catalogue entry 40). Nothing changes on macOS 26 and later.
- An unexpected failure in a USB call no longer leaves the driver stuck until the audio system restarts: it is logged, the box is closed, and the next use opens it again (bug catalogue entry 41). `make faulttest` tests it on a stand-in box.
- The driver, `sl3flash`, `sl3panel` and Sl3Api look for the SL 3's newer USB entry, the only one that opens on an Intel Mac (bug catalogue entry 42). Not yet tried with an SL 3 on one.
- On macOS 12, audio from the SL 3 would have been full of gaps: the driver gave the Mac's audio system a slightly different time each time it asked about the same moment (bug catalogue entry 43). Seen on an SL 2.
- After a long USB stall, soon after an app starts, playback could stay silent until the next start. Seen on an SL 2; the driver no longer counts the silence from before its own restart (bug catalogue entry 44).
- The SL 3 Control Panel's "Sound Settings" link asks macOS 12 for its own Sound pane, which has another name there.
- Serato DJ Pro 2.5.5 opens each deck as it was left, the Aux too: it opened each as the opposite. Sl3Api asks the driver for the decks Serato left before Serato reads them, and the driver holds back the box's report of a half-done change. How Serato left them is kept when the Mac restarts, too (bug catalogue entry 45).
- After a sample rate change, CoreAudio is told of the driver's new timeline once the audio has restarted on it, not just before.
- With the SL 3 plugged in while Serato DJ Pro 2.5.5 is open, Sl3Api waits for the driver to open the box before it asks for Serato's decks, as the question after it does.
- A deck put on thru while an app plays stays on thru when the app's audio stops for less than a second, when another app starts, and when the sample rate changes. The driver sets the decks only when the first app starts to play and after the last has stopped (bug catalogue entry 46).
- hwtest's tools (`tools/latency/bin` and `sl3apitest`) are built for Apple silicon and Intel from macOS 12, and checked against the macOS 12 list: they were built for the Mac they were built on only, so hwtest couldn't run on an Intel Mac or on macOS 12 to 26.
- The SL 3 Control Panel marks the input safety offset that the driver chose for this Mac as the default: 6 ms on an older Mac's USB controller, where it marked 1.5 ms.
- The SL 3 Control Panel looks as it does on later macOS on macOS 12, where its sections had no boxes, their headings crowded the rows and Mute was a checkbox.
- On a Mac with a USB 2 controller, the driver's count of input dropouts no longer grows by one with every stream's start, which isn't late input (bug catalogue entry 48).
- On a Mac with a USB 2 controller, the input safety offset the driver chooses (6 ms) is the one macOS uses, also when the audio system starts with the SL 3 already plugged in, after an install or a restart; it could keep 1.5 ms then (bug catalogue entry 49).

## [1.4.4] — 2026-12-09

### Added
- `tools/shared.txt` lists the files the four Rane drivers share (the shared texts and scripts, the Spanish wrappers, the language snippet, and validate's, the test kit's and the diagnostic's bodies outside their device blocks) with their md5s, and the names each device block must set; `make package` fails when one doesn't match (check-package's check 16).
- The community test kit, in the download: `Test-Kit.command` (in Spanish, `Español/Pruebas.command`) checks the driver on a tester's SL 3 (automatic checks, then a few short questions; how long it takes is not yet timed on this model) and writes one results zip to attach to an "SL 3 test report" issue, with the diagnostic in it; `Diagnostic-Capture.command` (English only) writes one plain-text diagnostic for a Bug report, also before installing. Neither keeps names, serial numbers or personal files, or writes to the box (`docs/COMMUNITY-TESTING.md`, `docs/OPEN-QUESTIONS.md`).
- `sl3panel stream [seconds] [aux|left|right]` plays silence or a quiet tone through the driver, showing each input's level every second.
- `CONTRIBUTING.md`: how to set up, build, install a development build, read the log, test with and without a box, and send a pull request, shared with the other Rane drivers but for its per-device lines. `AGENTS.md` keeps the rules and what's known about the box, and `docs/PHRASES.md` the wording every text shares (`check-package.sh` check 15 fails on a retired phrase). The README points to it.

### Changed
- The download is one folder, `Rane-SL3-Installer`, English first: `README.txt` and the commands `Install`, `Uninstall`, `Control-Panel`, `Update-Firmware`, `Test-Kit` and `Diagnostic-Capture.command` at the top, and in `Español/` the Spanish instructions (`LEEME.txt`) and the Spanish commands (`Instalar`, `Desinstalar`, `Panel-de-Control`, `Actualizar-Firmware`, `Pruebas`), each of which runs its English twin in Spanish. Each set of instructions opens with which one to run. The commands speak the language of their folder, not the Mac's; the installer still follows the Mac's language. `check-package.sh` checks the layout exactly (check 14).
- `README.txt` ("IF MACOS BLOCKS IT"), `LEEME.txt` ("SI MACOS LO BLOQUEA") and the release notes give macOS 15's steps for the first command macOS blocks, as the download isn't signed by Apple: "Done", then "Open Anyway" in System Settings → Privacy & Security, then "Open Anyway" again. macOS 15 dropped right-click → Open, which the instructions gave; it still works on macOS 12 to 14.
- `make validate` (`tools/validate.sh`), which asks for administrator approval once, opens with the setup (the loopback cable and the LEFT (3-4) LINE/PHONO switch) and when you're needed, from a measured run's times, and waits for ENTER; then it checks the setup, from the switch the box reports and the level of a tone through the loopback, and says what to change until it's right. Its steps are lettered phases (`--- Phase M.`), each line with the time it started, and hwtest's are numbered steps on indented dividers (`  == Step N.`), so neither is taken for the other. hwtest says at its start when its steps at the box come (from measured times), with the time on each step's divider.
- Every test run records how long it took, for the times the texts give (`docs/PHRASES.md`, section 2): `make validate` writes `timings.txt` in its run folder (each phase, the steps at the box, the Serato step, the whole run) and ends its summary with them against its device block, with the lines to paste where a time is not yet timed or off by more than a quarter (the steps at the box timed from the first change made there, not from the first prompt, and the whole run without the wait for someone to reach the box, which is shown apart); hwtest writes `hwtest-timings.txt` (each step, test and progress label, and the steps at the box), and its summary lists any test whose label says "(not yet timed)" with the seconds it took; the test kit's results hold `steps.txt` (each step's key, section, status and seconds, the Sixty-series kit's field names) and `timings.txt` (the whole run, the time at the box from the tester's first change to the last step, the first prompt's time and the wait between them, with the Sixty-series kit's names), and its summary a Time line; the diagnostic's report ends with its run time. `tools/timings.sh` reads a run folder, the Sixty-series kit's `results.json`, a tester's results or hwtest's timings and gives each time as the texts would, with its source, and what to change where a text's time is missing or off by more than a quarter.
- `make hwtest ARGS="--loopback"` checks the loopback's gain first (a tone through the cable, on the driver's meters: no cable, or the LEFT (3-4) LINE/PHONO switch on PHONO, fails it), and `tools/hwtest.sh --check-setup` checks only the setup, which `make validate` runs before it installs anything.
- hwtest checks its 1000 status reads after its two replugs, once the steps at the box are over (">>> That's all the steps at the box."), not between the replugs, where the person waited for them.

### Fixed
- `sl3panel` with no SL 3 on USB says "No SL 3 connected." without calling CoreAudio, so it never waits on a slow coreaudiod or adds to its load; the output and exit code are as before (from the SL 2's bf3e6bc).
- Playback: a channel whose data from a client isn't audio (not a number, or beyond +24 dBFS) is silenced for that IO buffer, before the volume and the meters, not clipped to a full-scale buzz; the driver logs one line at stream stop if it muted any. Serato DJ Pro 2.5.5, left running across a rate change, has sent such data (seen on the SL 4). `make mixtest` checks it on the host (from the SL 2's f46a944).
- The install, uninstall and firmware commands, `README.txt`, `LEEME.txt` and the README say to approve it when macOS asks (with your Mac's password or Touch ID), not to type a password: with Touch ID set up for `sudo`, there is no password to type.
- The instructions, the test kit and hwtest give only times measured in real runs: hwtest's progress lines take each test's time from a validation run's driver log ("IO buffer sizes" took 57 s, not "about 2 min"), and the kit, not yet timed on this model, says so instead of "about 10 minutes".
- The Spanish instructions (`Español/LEEME.txt`) and the Spanish messages of the install, uninstall, firmware and control panel commands are written with their accents and ¿.
- Installing and uninstalling restart the Mac's audio with AirPlay's helper, which can otherwise keep it busy and the Mac slow (every app that uses audio, the keyboard and mouse with them) after the audio restarts.
- `Install.command` and `Uninstall.command` no longer stop silently, having done nothing, when run with no terminal type (TERM unset or `dumb`, as under sudo from a script or over ssh): clearing the screen there failed, and the scripts stop at any failure. Every command now carries on if the screen can't be cleared.
- The download's commands and the test kit run macOS's own bash (`/bin/bash`), never the first bash on PATH (Homebrew's bash 5, on some Macs), which `check-package.sh` never parsed or ran them with; and each command's closing "Press ENTER" ends with exit status 0 when there's no input, as when run from a script. Check 13 checks both.
- The test kit's wait for the SL 3 to be connected took up to twice the time its prompt gave, because bash 3.2's `read` returns the same status when its second runs out as at the end of its input; it now counts the seconds gone.

## [1.4.3] — 2026-12-04

### Added
- `make validate` (`tools/validate.sh`): a whole validation pass in one terminal window with one sudo prompt, which asks for the loopback cable (LEFT (3-4) Out L to LEFT (3-4) In L) at the start, before its sudo prompt. It captures the driver's log itself, installs the debug build and then the release package, runs hwtest at both rates and the extra checks (`restartcheck.sh`, `stopstress.sh`, `ratechange-thru.sh`, `sl3flash --check`), checks the installed package against its payload, ends with the steps at the box, and prints one summary to paste. hwtest also checks 1000 status reads after a replug, and runs `sl3flash --check` while the box is unplugged.
- `make flashargstest` checks `sl3flash`'s argument rules on a build that reads no image and touches no device, and `make flashimagetest` checks that `sl3flash --update` refuses an image that isn't Rane's known build. A script that runs `sl3flash` or `sl3dump` for test first checks that no Rane device is attached (`tools/firmware/rane-attached.sh`), and stops if it can't tell.

### Changed
- The version is kept only in `VERSION`: `make install` stamps it into the installed driver's Info.plist, as the package and the control panel build already do, so a release changes only `VERSION` and the CHANGELOG.
- Every buffer the driver and `sl3flash` hand to USB comes from IOUSBHost's `ioDataWithCapacity:`, as Apple recommends, instead of the heap: capture's per stream, the HID interface's for the connection, and `sl3flash`'s for loading Rane's bootstrap. `make check-kernel-buffers` (run by `make plugin`) checks for heap IO buffers, as well as the transaction lists' alignment.
- The SL 3 Control Panel app runs on macOS 12, as the driver does (it needed macOS 13). On macOS 12 its rows and columns are laid out without macOS 13's form styles, and its window can be made larger than the panel.
- The installer and the scripts in the download speak English or Spanish, following the Mac's language (System Settings → General → Language & Region), and the download carries the instructions in English too (`README-INSTRUCTIONS.txt`, beside `LEEME-INSTRUCCIONES.txt`). The scripts keep their names. `make package` checks both languages (`tools/check-package.sh`; `docs/LOCALISATION.md`).
- `sl3flash` asks for a typed "yes" before changing the box (`--yes` skips it; `Firmware-SL3.command` passes it after its own question), writes only Rane's known images and bootstrap unless given `--force`, takes `--check` (`--dry-run` still works), doesn't write older firmware over a newer known build on a box on the bootstrap, and removes a backup it couldn't write, saying why (`sl3dump` too).
- `sl3flash` writes the box only when told to by name: `--update` writes the firmware, and with no action it prints its usage and does nothing. It takes exactly one action (`--update`, `--check` or `--backup-only`), and `--force` and `--yes` go only with an action that can change the box.
- `make hwtest`: the steps at the box come last with no separate gate (the first switch waits up to 15 minutes for someone to come), each prompt leads with its instruction, and a step nobody does is reported as not tested rather than failed. A new test checks that the decks stay on USB audio across a stream stopped and restarted. It stops early for a box with no firmware or running Rane's loader, watches the driver's own host process, and ends with each failure's reason, what wasn't tested and why, and the test configuration. `restartcheck.sh` says "not run" with no box.
- `meters` takes the channel count from the driver's meter data and reports data it can't read as an error instead of silence, and `chrec` keeps up to 32 channels (it kept 8).
- A debug build logs, at each stream stop, whether a transfer still queued after the first abort was queued late or completed late.
- `make package` checks that every CHANGELOG entry is one line, and that every binary in the package is built for both architectures and macOS 12.0 and signed in every slice.

### Fixed
- The Terminal tools in `/usr/local/bin` (`sl3panel`, `sl3dump`, `sl3flash`) are signed in both slices: their x86_64 slice was unsigned (the linker signs only arm64), as in 1.4.2 and earlier.
- When a stream stops, the driver aborts its USB transfers a second time once its own work has finished, so a transfer queued in the moment the stream stopped is never left behind when the audio interfaces are released.
- A second SL 3 attached with no firmware (in its bootloader) no longer stops the working one from streaming, or its thru and rate being set when it connects.
- The driver sends Rane's firmware loader nothing but the two queries that identify it, when the box is running the loader (during a firmware recovery).
- The decks no longer pass thru for a few hundred ms when a client stops and restarts its stream (Serato DJ Pro 2.5.5 does at launch and after a replug): thru at a stop waits 1 s, and a stream starting in that time cancels it. After a replug, the decks' routing goes to the box as soon as it is open and its firmware version read, before the rest of its status.
- `sl3flash` doesn't load Rane's bootstrap into a box with no firmware when the driver isn't there to talk to it (the box was left on the bootstrap until power-cycled), and says whether there is no box, no driver or no answer.
- The docs give the box's power-up routing by power source (every deck on USB audio on USB power alone; Aux on USB and the Left and Right decks on thru on external power), which the engine doc had reversed, and record the rate at power-up as an open question (the firmware sets 44.1 kHz; one user's box read 48 kHz). The driver sets both at connect either way.

## [1.4.2] — 2026-12-03

A fix release, recommended for everyone. The driver hands macOS a small list for each USB audio transfer. If one of those lists happened to straddle a boundary between two pages of memory, macOS could crash (a kernel panic) a few seconds after audio started. Which list straddles a boundary depends on how each build happened to be laid out, so whether a build was affected was down to chance. This was found with the SL 2 driver, which shares this driver's audio engine: one of its test builds crashed every time. No SL 3 release has been seen to crash, but:
- **On Intel Macs,** 1.4.0 and 1.4.1 have a list placed exactly the way that crashed. It isn't known whether macOS on Intel Macs has the same fault.
- **On Apple silicon,** their lists are placed in a way that hasn't crashed.

1.4.2 places every list so that it can't straddle a boundary, and the build checks this.

### Fixed
- No isochronous transaction list crosses a memory page: one that did could panic macOS in Apple's XHCI driver. Each list is a 256-byte block aligned to 256 bytes, which `make plugin` and `make hwtest` check (`tools/check-txlists.sh`). On Intel Macs, 1.4.0 and 1.4.1 have a list placed the way that panicked (whether Intel Macs' XHCI driver has the same fault isn't known); on Apple silicon their lists are placed the way that hasn't.

## [1.4.1] — 2026-12-02

### Changed
- `make hwtest` checks for stale audio at stream start at both rates (`startcheck`) and fails on a capture packet that isn't live audio; its load test now loads memory as well as the cores (`memload`, which reports the bandwidth it applied).

### Fixed
- The installer removes Rane's own SL 3 driver if it is installed (its kext, System Settings pane, settings daemon and preferences), which kept its daemon running against this driver's Sl3Api; and it refuses a macOS older than 12, where the driver can't load.
- `sl3flash` and `sl3dump` report a backup that didn't fully reach the disk as failed, and `sl3flash` no longer writes the box after such a backup; a box already running Rane's firmware loader gets the loader's messages from `sl3flash`.
- No stale audio at stream start: the box sends the end of the previous stream's audio again when capture restarts; the driver discards a stream's first millisecond of capture, and ignores packets that aren't whole frames of a size the box uses, as Rane's driver does.

## [1.4.0] — 2026-11-17

The SL 2 driver's work (pepeleedj/Rane-SL2-Macos-ARM-Driver v1.3.0) ported to the SL 3, and tested on an SL 3 with firmware 2.31 and 2.50 (debug build; the release build's box-only tests and a glitch test too): `make hwtest ARGS="--loopback"` 24 of 24; Serato DJ Pro 2.5.5 with turntables. An 8.5 ms DVS round trip at Serato's 1 ms (48-frame) buffer. What is still open is listed in `docs/SL3-AUDIO-ENGINE.md`.

### Added
- **The SL 2 driver's low-latency engine** in `SL3Device.driver`: deep-scheduled late-write playback, a timeline that follows the box's clock, capture placed on the timeline with gaps filled, the early capture read (adapted to the SL 3's packed 24-bit samples), input health and the input safety offset setting (`sl3panel safety`), stream teardown on the USB queue, and a debug build (`make plugin DEBUG=1`) with test hooks (`sl3dbg`).
- **Output volume and mute**, master and per channel (6), in the driver.
- **Settle check:** thru and the sample rate are set again 2 s after the box is opened and 4 s after the Mac wakes, as firmware 2.31's DSP boot (after configuration and after every USB suspend) puts the decks on USB audio and the rate at 44.1 kHz. Confirmed after a Mac sleep.
- **Routing kept across a replug mid-stream:** the decks come back as they were, so Serato keeps their modes (they came back in THRU, sending timecode to the mixer); thru if no stream restarts within 5 s.
- **SL 3 Control Panel.app** (macOS 13+): each deck's LINE/PHONO switch, thru and phono sensitivity, level meters (with a note to choose the SL 3 as input while nothing streams), overload flags, output volume, sample rate, input safety offset, and the firmware version in red when older than 2.50.
- **Firmware tools** (`tools/firmware/`): `extract-sl3-firmware.py` (from Rane's `RaneSL3_2.0.1f2.pkg`), `sl3flash` (over USB, with a backup first and verification before the EEPROM is marked bootable; used to update an SL 3 from 2.31 to 2.50; it won't write older firmware than the box runs without `--force`, and `--backup-only` saves the EEPROM without writing), and `sl3dump` (EEPROM backup and verify).
- **`Installer/Firmware-SL3.command`**: downloads Rane's own SL 3 driver (2.0.1f2) from the Internet Archive, checks it is the original, and updates the box to firmware 2.50 with `sl3flash`; the control panel's "Update Firmware…" (and "Restore Firmware…" for a box with no firmware) runs it in Terminal.
- **`docs/RELEASING.md`**: how a maintainer cuts a release; the README downloads from the latest release.
- **Tests:** `make hwtest` (the hardware tests in one run), `tools/latency/` (round-trip latency and glitch tests), `sl3apitest` (Sl3Api as Serato DJ Pro 2.5.5 calls it).
- **`make package`**: the installer package and zip built from source, with no Rane binaries.
- **Docs:** `docs/SL3-AUDIO-ENGINE.md` (design, bug catalogue), `docs/SL3-COMMANDS.md` (the box's protocol, from its firmware and Rane's driver), `AGENTS.md`.

### Changed
- `Sl3Api.framework` matches Rane's 2.0.1f2 export for export (handles, return codes, signatures, callbacks from the box's reports).
- `sl3panel` works through the driver, so it works while the driver runs.
- 48 kHz by default (Rane's default, and Serato's for the SL 3); the chosen rate is remembered.
- The reported latency measured on the SL 3 (input device latency 44 frames).
- `sl3panel status` shows the box's own sample rate beside the driver's.
- Device UID `com.rane.sl3.hal.device` (the HAL's saved settings for the old UID don't carry over).
- The early capture read finds arrived frames against a per-position fill template, which audio (even clipped) doesn't match, in place of a single repeated mark byte.
- The box's interfaces are no longer offered to other drivers, and the driver takes the HID interface back if macOS's HID driver holds it (as after a userspace reboot with the box attached).
- The installer's background is the control panel's icon, drawn at build time.

### Removed
- The 0x37 heartbeat: the SL 3's firmware doesn't check it (confirmed on 2.31 and 2.50).
- Rane's "SL 3 Audio Control Panel" System Settings pane from the installer (the app replaces it).
- The OpenSL3 bridge (`sl3bridge`) and its diagnostic tools.

### Fixed
- `docs/PROTOCOL.md`'s errors, in its replacement `docs/SL3-COMMANDS.md`: `0x17` makes the box unbootable (it was listed as a version query); the rate and control bytes reset at power-up.
- The channel order in the instructions: 1–2 Aux, 3–4 Left deck, 5–6 Right deck.
- `install-sl3.sh` installs the driver's `Info.plist` with its binary, so the bundle's version is the installed driver's.
- From a code review (none seen on the hardware): playback switched off again before its buffers are freed at a stop; a box replugged before its removal was handled is closed and reopened; HID reads retry after a refused enqueue and back off after errors; a box reply can't reach the next command after a timeout; the status packet is copied consistently; a stale StopIO from before an unplug can't stop a new stream; a rate change while streaming sends the rate once; Sl3Api doesn't wait 2 s per call with a box with no firmware; one definition of the status packet (`plugin/SL3Status.h`).
- From the SL 2's 1.4.1: a second unplug soon after a replug no longer leaves the decks on thru at the next replug; the settle check keeps a routing a client chose instead of putting every deck back on thru; the box's configuration is reset only when another driver holds its HID interface; boot mode after a removal comes from the open box; `sl3flash` refuses `--dry-run` with `--backup-only`; hwtest reads `SL_LOOP_CH`.

## [1.3.0] - 2026-11-10

- Deep-scheduled playback with late writes from WriteMix, CoreAudio volume and mute controls, hot-plug reconnect (pepelee, with Ben XO). The Stems DSP hooks were removed from the driver afterwards.

## OpenSL3 history

- `sl3rec` reports the dominant frequency of each channel (for example a 1 kHz timecode carrier), to check that input runs at the right rate.
- README: recommend 44.1 kHz in Mixxx (its vinyl control can start at 44.1 kHz while the device runs at 48 kHz); troubleshooting for a stuck AirPlay helper.
- README: install from the release download by moving the driver into place; remove the old driver first when upgrading.

## [1.0.1] - 2026-10-09

- Project renamed to OpenSL3 (previously sl3-bridge).
- Builds target macOS 12 and later. The 1.0.0 release download was built for macOS 27 only.

## [1.0.0] - 2026-10-09

The Core Audio driver (`SL3Device.driver`) is now the way to use the SL3; the bridge is kept and documented in `docs/BRIDGE.md`.

- README rewritten around the driver; bridge documentation moved to `docs/BRIDGE.md`.
- `sl3bridge` sets the box to 44.1 kHz at start, so a box left at 48 kHz (by the Core Audio driver or Rane's driver) no longer runs off speed.
- `SL3Device.driver`: 44.1 and 48 kHz, chosen in Audio MIDI Setup or the app and remembered. The driver now sets the box's rate at every start, so a box left at another rate (for example by Rane's driver) no longer runs off speed.
- `sl3ctl set-rate 44100|48000` sets the box's sample rate (vendor command `0x31`). The rate survives power cycles.
- `SL3Device.driver`: hot-plug. Apps using the SL3 keep the device through an unplug (the decks fall back to thru) and resume when it is plugged in again; when nothing uses it, an unplugged SL3 disappears from Core Audio until it is back.
- `SL3Device.driver`: fixed coreaudiod spinning at high CPU (and Core Audio apps hanging) after a few device start/stop cycles.
- New `sl3plugtest` tool (built by `make device-plugin`): loads the driver outside Core Audio, checks every property and cycles IO start/stop.
- `make device-plugin`: Core Audio driver (`SL3Device.driver`) that makes the SL3 a 6-in/6-out device running on its own clock, with no bridge, BlackHole or resampling. About 18 ms in and 22 ms out plus the app buffer; restarts the USB streams if they stop.
- New test tools: `sl3rec` (input levels, channel correlation, callback timing), `sl3tone` (sine on all outputs), `sl3loop` (round-trip latency through a loopback cable).
- `make probe-plugin`: experimental Core Audio plug-in (`SL3Probe.driver`) that only checks whether a HAL plug-in can open the SL3 through IOUSBHost. It publishes no device.
- Lower default latency: about 24 ms in and 29 ms out, down from 33 and 45.
- New options to tune the ring buffers and USB transfer sizes (`--out-target`, `--cap-pkts`, `--cap-xfers`, `--play-pkts`, `--play-xfers`).
- Status output shows the estimated latency and USB packet rates.
- New `sl3usbtiming` tool compares isochronous capture timing between IOUSBHost and libusb.
- Experimental `sl3bridge-iousbhost` build: same bridge on Apple's IOUSBHost framework instead of libusb (audio streams and control channel), with no libusb dependency. It measures the SL3 and loopback clocks from hardware timestamps and sets the resampling ratios from them, which keeps the output ratio steadier.

## [0.1.0] - 2026-10-09

First release.

- `sl3bridge`: passes all six SL3 inputs and outputs to and from BlackHole 16ch, with clock-drift correction.
- Switches the SL3's decks out of analog thru while running, and back to thru on exit.
- Reconnects automatically if the SL3 is unplugged or loses power.
- Diagnostic tools: `sl3probe`, `sl3play` and `sl3ctl`.
- Protocol notes in `docs/PROTOCOL.md`.
