CC = clang
# CC_BOTH: clang for both architectures in one command. Apple's clang leaves four empty folders in TMPDIR each time it
# does that (none for one architecture), so here TMPDIR is build/tmp, which make clean removes with build/.
CC_BOTH = mkdir -p build/tmp && TMPDIR=build/tmp $(CC) -arch arm64 -arch x86_64
VERSION ?= $(shell tr -d '[:space:]' < VERSION)
ifeq ($(VERSION),)
$(error no version: VERSION is missing or empty)
endif
# -Werror=unguarded-availability: a call that Apple's headers mark as newer than macOS 12 stops the build. What they
# don't mark, check-macos-calls looks for in the built binaries. OLDEST: for everything built to run on a Mac
OLDEST = -mmacosx-version-min=12.0 -Werror=unguarded-availability
# -Wall -Wextra -Werror: every warning stops the build, so one can't pass unread behind a PASS line (and the build is the
# same everywhere it is made). WARN is for what is built without CFLAGS; the test scripts that compile give the same.
# -Wno-unused-parameter: every parameter -Wextra finds unused is one a fixed signature gives: the HAL's plug-in
# interface, CoreAudio's listeners and IO procs, IOKit's notifications, Rane's Api functions, the engine's hooks, and the
# tests' stand-ins for system calls.
WARN = -Wall -Wextra -Wno-unused-parameter -Werror
CFLAGS = -fobjc-arc -O2 $(WARN) $(OLDEST) -DSL3_VERSION=\"$(VERSION)\"
# make plugin DEBUG=1 builds the driver with its streaming diagnostics and its debug commands
# (tools/latency/bin/sl3dbg: test hooks); make install DEBUG=1 also installs it
PLUGIN_DEFS = $(if $(DEBUG),-DSL3_DEBUG=1)
# the device's slug (its file names, as tools/kit/<SLUG>kit.sh: make kittest) and its package's file, from
# tools/device.sh
SLUG := $(shell . tools/device.sh && echo "$$SLUG")
PKG_FILE := $(shell . tools/device.sh && echo "$$PKG_FILE")
ifeq ($(SLUG),)
$(error no slug: tools/device.sh is missing or sets no SLUG)
endif

all: plugin api panel dump flash controlpanel

# -fobjc-arc-exceptions: the driver catches exceptions from USB calls and carries on (usb_guard), so what the
# interrupted function held has to be released too, or a leaked interface would keep the box busy
plugin:
	$(CC_BOTH) -bundle $(CFLAGS) -fobjc-arc-exceptions $(PLUGIN_DEFS) -framework Foundation -framework CoreAudio -framework IOKit -framework IOUSBHost plugin/SL3Device.m -o SL3Device
	tools/check-kernel-buffers.sh SL3Device
	tools/check-macos-calls.sh SL3Device

# every buffer the driver and sl3flash hand to the kernel is page-safe: the transaction lists aligned in
# the built driver (check-txlists, docs/SL3-AUDIO-ENGINE.md bug catalogue entry 31), and no IO buffer
# made on the heap (AGENTS.md, "Platform lessons"); make plugin runs it too
check-kernel-buffers:
	tools/check-kernel-buffers.sh SL3Device

# analyze: the Clang static analyzer over everything built from C and Objective-C, each with its own build's flags, in
# each slice: the driver (release and debug), Sl3Api, the tools, sl3apitest, the latency tools, and the host tests that
# build the driver's or Sl3Api's own source with stand-ins. A finding stops it (-analyzer-werror); a proven false alarm is told so
# in the code, with its reason. A stand-in's leak must be found first, so a run that checks nothing can't pass.
# check-package runs it (check 21).
ANALYZE = $(CC) --analyze --analyzer-output text -Xanalyzer -analyzer-werror
analyze1 = for a in arm64 x86_64; do $(ANALYZE) -arch $$a $(1) -o /dev/null || exit 1; done
analyze:
	@mkdir -p build && printf '#include <stdlib.h>\nint main(void) { char *p = malloc(8); return p != 0; }\n' > build/analyze-standin.c
	@if $(ANALYZE) build/analyze-standin.c -o /dev/null 2>/dev/null; then echo "analyze: FAIL: a stand-in's leak isn't found"; exit 1; fi
	@$(call analyze1,$(CFLAGS) -fobjc-arc-exceptions plugin/SL3Device.m)
	@$(call analyze1,$(CFLAGS) -fobjc-arc-exceptions -DSL3_DEBUG=1 plugin/SL3Device.m)
	@$(call analyze1,$(CFLAGS) -Iplugin tools/Sl3Api.m)
	@$(call analyze1,$(CFLAGS) -Itools -Iplugin tools/sl3panel.m)
	@$(call analyze1,$(CFLAGS) tools/SL3Passthrough.m)
	@$(call analyze1,$(CFLAGS) -Itools tools/sl3dump.m)
	@$(call analyze1,$(CFLAGS) -Itools tools/firmware/sl3flash.m)
	@$(call analyze1,-fobjc-arc -O2 $(WARN) -mmacosx-version-min=12.0 tools/macos-calls.m)
	@$(call analyze1,-O2 $(WARN) $(OLDEST) tools/sl3apitest.c)
	@for t in $(LATENCY_TOOLS); do $(call analyze1,-O2 $(WARN) $(OLDEST) tools/latency/$$t.c); done
	@$(call analyze1,-O2 $(WARN) -Iplugin tools/test-mix.c)
	@$(call analyze1,$(CFLAGS) -fobjc-arc-exceptions -Iplugin tools/test-usb-faults.m)
	@$(call analyze1,$(CFLAGS) -DSL3_DEBUG=1 -fobjc-arc-exceptions -Iplugin tools/test-usb-faults.m)
	@$(call analyze1,$(CFLAGS) -Iplugin tools/test-reports.m)
	@$(call analyze1,$(CFLAGS) -Iplugin -Itools tools/test-api-core.m)
	@$(call analyze1,$(CFLAGS) -Iplugin -Itools tools/test-panel-peaks.m)
	@$(call analyze1,$(CFLAGS) -Iplugin -Itools tools/test-panel-commands.m)
	@$(call analyze1,$(CFLAGS) -Iplugin -Itools tools/test-panel-watch.m)
	@echo "analyze: PASS"

# the transaction lists' alignment alone (part of check-kernel-buffers)
check-txlists:
	tools/check-txlists.sh SL3Device

# macos-calls: the program that looks the calls up on a Mac with macOS 12, for tools/macos12-calls.txt; it builds for
# that Mac, and runs there (tools/macos-calls.m)
macos-calls:
	@mkdir -p build
	$(CC_BOTH) -fobjc-arc -O2 $(WARN) -mmacosx-version-min=12.0 -framework Foundation tools/macos-calls.m -o build/macos-calls

# build the driver and install it into the installed driver bundle, then restart coreaudiod
# (tools/install-sl3.sh; asks for administrator approval). The release package must be installed first.
# make install DEBUG=1 installs a debug build; make install puts a release build back.
install: plugin
	sudo tools/install-sl3.sh

api:
	$(CC_BOTH) -dynamiclib $(CFLAGS) -install_name /Library/Frameworks/Sl3Api.framework/Versions/A/Sl3Api -current_version $(VERSION) -compatibility_version 1.0.0 -framework Foundation -framework CoreAudio -framework IOKit -Iplugin tools/Sl3Api.m -o Sl3Api
	tools/check-api-exports.sh Sl3Api tools/api-exports/Sl3Api.txt
	tools/check-macos-calls.sh Sl3Api

panel:
	$(CC_BOTH) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -Itools -Iplugin tools/sl3panel.m tools/SL3Passthrough.m -o sl3panel
	tools/check-macos-calls.sh sl3panel

dump:
	$(CC_BOTH) $(CFLAGS) -Itools -framework Foundation -framework CoreAudio tools/sl3dump.m tools/SL3Passthrough.m -o sl3dump
	tools/check-macos-calls.sh sl3dump

flash:
	$(CC_BOTH) $(CFLAGS) -Itools -framework Foundation -framework CoreAudio -framework IOKit -framework IOUSBHost tools/firmware/sl3flash.m tools/SL3Passthrough.m -o sl3flash
	tools/check-macos-calls.sh sl3flash

# flashargstest: sl3flash's argument rules (exactly one action, and the options that go with it), on a
# build that stops after parsing them: reads no image and touches no device (tools/firmware/test-sl3flash-args.sh);
# and the guard against an attached Rane device, against a stand-in ioreg (tools/firmware/test-rane-attached.sh)
flashargstest:
	tools/firmware/test-sl3flash-args.sh
	tools/firmware/test-rane-attached.sh

# hwtesttest: tools/hwtest.sh's runs on stand-ins for the box, its driver, the latency tools and the person at it, case
# by case (a whole run, a release build's, nobody at the box, faults each test must catch), about 2 minutes, the cases
# side by side (tools/test-hwtest.sh); CASES="<case>..." for only those.
hwtesttest:
	tools/test-hwtest.sh $(CASES)

# togethertest: tools/validate-together.sh's whole run, for this checkout's box and each of WITH's, on stand-ins for the
# boxes, their drivers, the Mac and the person at them, case by case (a whole run, nobody there, a failing box, a stuck
# install, ^C...), about 20 minutes, up to five cases side by side (tools/test-together.sh); not in hosttests:
#   make togethertest WITH="<SL 2 checkout> <SL 4 checkout>"   CASES="<case>..." for only those
togethertest:
	tools/test-together.sh $(WITH) -- $(CASES)

# lifecycletest: tools/lifecycle.sh's whole run, every step, on stand-ins for the boxes, their drivers and the person at
# them, about 2 minutes (tools/test-lifecycle.sh); with WITH, for this checkout's box and each of WITH's at once:
#   make lifecycletest WITH="<SL 3 checkout> <SL 4 checkout>"
lifecycletest:
	tools/test-lifecycle.sh $(WITH)

# uidtest: each model's device and model UIDs, built by the shared rule from plugin/SL3Models.h, against the last
# release's: users' settings are kept under them (tools/test-model-uids.c)
uidtest:
	@mkdir -p build
	$(CC) $(CFLAGS) -Iplugin -Itools tools/test-model-uids.c -o build/test-model-uids
	build/test-model-uids

# facts: tools/facts.sh, the box's facts for the shell tools, written from the model table (plugin/SL3Models.h, through
# tools/facts.c). Run it after changing the table, and commit the file with it: factstest fails until then.
facts:
	@mkdir -p build
	$(CC) $(CFLAGS) -Iplugin -Itools tools/facts.c -o build/facts
	build/facts > tools/facts.sh

# factstest: tools/facts.inc.c on stand-in tables (tools/test-facts.c), and the committed tools/facts.sh what make facts
# writes from the table now
factstest:
	@mkdir -p build
	$(CC) $(CFLAGS) -Iplugin -Itools tools/test-facts.c -o build/test-facts
	build/test-facts 2> /dev/null
	$(CC) $(CFLAGS) -Iplugin -Itools tools/facts.c -o build/facts
	@build/facts > build/facts.sh && cmp -s build/facts.sh tools/facts.sh && echo "PASS  tools/facts.sh is what make facts writes from the table" || \
	  { echo "FAIL  tools/facts.sh isn't what make facts writes from plugin/SL3Models.h: run make facts, and commit tools/facts.sh"; exit 1; }

# pitest: the EEPROM recovery's Pi script (tools/firmware/pi/pi-eeprom.py): read, verify, write and its refusals, against
# a simulated 24-series chip: no Pi, no box (tools/firmware/pi/test-pi-eeprom.py)
pitest:
	python3 tools/firmware/pi/test-pi-eeprom.py

# dumpargstest: sl3dump's argument rules, --help and --version, on a build that stops after parsing them: looks for no
# device (tools/test-sl3dump-args.sh)
dumpargstest:
	tools/test-sl3dump-args.sh

# flashimagetest: sl3flash refuses an image that isn't Rane's known build, with a copy of the installed image
# changed here (tools/firmware/test-sl3flash-unknown-image.sh), on a build whose box is a stand-in. It runs
# --update, so it isn't run while a Rane device is attached, nor without Rane's installed image, and says so. In
# hosttests.
flashimagetest:
	tools/firmware/test-sl3flash-unknown-image.sh

# flashstandintest: every way out of sl3flash, its last line and what it would send, on a build whose box is a
# stand-in. It runs the writing paths, so it isn't run while a Rane device is attached, and says so
# (tools/firmware/test-sl3flash-standin.sh). In hosttests.
flashstandintest:
	tools/firmware/test-sl3flash-standin.sh

# kittest: the shared test-kit code (the Serato step, the diagnostic's Serato list) and validate's Serato step and
# driver-log check, with stand-ins: no box, no app opened, nothing installed (tools/kit/kittest.sh)
kittest:
	tools/kit/kittest.sh

# mixtest: plugin/engine/samples.h in the SL 3's format (plugin/SL3Mix.h): data that isn't audio silenced, the
# samples both ways, on the host: no box needed (tools/test-mix.c)
mixtest:
	@T=$$(mktemp -d) && $(CC) -O2 $(WARN) -Iplugin tools/test-mix.c -o $$T/test-mix && $$T/test-mix; rc=$$?; rm -rf $$T; exit $$rc

# reporttest: what the driver does with the reports the box sends, on a stand-in for its HID interface: one it doesn't know
# is logged once a connection, and a late reply isn't taken for one (tools/test-reports.m)
reporttest:
	@mkdir -p build
	$(CC) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -framework IOUSBHost -Iplugin tools/test-reports.m -o build/test-reports
	build/test-reports

# faulttest: the driver against a stand-in box whose USB calls throw or are refused: no lock stays held, and the next stream starts; and its
# USB clock on macOS 12 to 15, from frame numbers (tools/test-usb-faults.m). Built twice, release and debug: the debug build also
# runs the cases for its test hooks.
faulttest:
	@mkdir -p build
	$(CC) $(CFLAGS) -fobjc-arc-exceptions -framework Foundation -framework CoreAudio -framework IOKit -framework IOUSBHost -Iplugin tools/test-usb-faults.m -o build/test-usb-faults
	build/test-usb-faults
	$(CC) $(CFLAGS) -DSL3_DEBUG=1 -fobjc-arc-exceptions -framework Foundation -framework CoreAudio -framework IOKit -framework IOUSBHost -Iplugin tools/test-usb-faults.m -o build/test-usb-faults-debug
	build/test-usb-faults-debug

# paneltest: on the panel's own code with CoreAudio's calls replaced, so no box is needed: `sl3panel stream` shows a
# NaN at an input wherever it is in a buffer, which hwtest's "input peaks" relies on (tools/test-panel-peaks.m); each
# command's output and exit status (tools/test-panel-commands.m); and `sl3panel watch` names what each of the box's
# reports says (tools/test-panel-watch.m)
paneltest:
	@mkdir -p build
	$(CC) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -Iplugin -Itools tools/test-panel-peaks.m tools/SL3Passthrough.m -o build/test-panel-peaks
	build/test-panel-peaks
	$(CC) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -Iplugin -Itools tools/test-panel-commands.m -o build/test-panel-commands
	build/test-panel-commands
	$(CC) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -Iplugin -Itools tools/test-panel-watch.m -o build/test-panel-watch
	build/test-panel-watch

# controlpaneltest: the control panel on a stand-in driver (its rows and notices, the warnings, the meters, the menu), and its BoxModel against the driver, device.sh and the plug-in (tools/controlpanel/test-control-panel.sh)
controlpaneltest:
	tools/controlpanel/test-control-panel.sh

# SL 3 Control Panel.app (SwiftUI, universal, macOS 12+), in the repository root
controlpanel:
	tools/controlpanel/build-app.sh

# the installer package and download zip, built into build/ (VERSION=x.y.z, default from VERSION); then
# their language checks (tools/check-package.sh: the installer's English and Spanish pages and title, the
# end-user scripts' messages, the instructions in both languages). Installs nothing.
# hosttests: every test that needs no box and is safe with one attached (the driver's code on stand-ins, the panels, the kit, the
# flasher's arguments), each ending PASS or FAIL; factstest first, as the scripts the others test read tools/facts.sh. make
# package runs them first, so no package is built from a tree that fails one.
# flashstandintest and flashimagetest refuse while a Rane device is attached (flashimagetest, too, without Rane's installed
# image): then each says so, and check-package's last line names it ("PASS (not run: ...)"), from
# build/hosttests-not-run.txt, which hosttests empties first.
hosttests: hosttests-begin factstest flashstandintest flashimagetest mixtest flashargstest dumpargstest kittest reporttest faulttest apicoretest paneltest controlpaneltest pitest uidtest lifecycletest hwtesttest

hosttests-begin:
	@rm -f build/hosttests-not-run.txt

# apicoretest: Sl3Api on the shared Api core (tools/RaneApiCore.inc.m), against a stand-in driver and box: handles, the
# port status at connect with neither 0x45 nor 0x13, reports to each handle, the box going and coming back
# (tools/test-api-core.m, Sl3Api's wrapper around the shared tools/test-api-core.inc.m).
apicoretest:
	@mkdir -p build
	$(CC) $(CFLAGS) -framework Foundation -framework CoreAudio -framework IOKit -Iplugin -Itools tools/test-api-core.m -o build/test-api-core
	build/test-api-core

package: hosttests
	Installer/build-pkg.sh $(VERSION)
	tools/check-package.sh build/$(PKG_FILE) $(VERSION)

# format: lays out the Swift as .swift-format says, layout only (tools/format.sh); check-package's check 23 checks it.
format:
	tools/format.sh

# sl3apitest: checks Sl3Api as Serato DJ Pro 2.5.5 uses it (run the x86_64 slice with arch -x86_64)
apitest:
	$(CC_BOTH) -O2 $(WARN) $(OLDEST) tools/sl3apitest.c -o sl3apitest
	tools/check-macos-calls.sh sl3apitest

# latency and glitch test tools (tools/latency/README.md), built into tools/latency/bin
LATENCY_TOOLS = rtlat sinetest chancheck chtone chrec devprobe setrate sl3dbg volctl meters startcheck memload listencheck devlist
latency: $(addprefix tools/latency/bin/,$(LATENCY_TOOLS))
	tools/check-macos-calls.sh $^

tools/latency/bin/%: tools/latency/%.c tools/latency/common.h tools/latency/run.h
	@mkdir -p tools/latency/bin
	$(CC_BOTH) -O2 $(WARN) $(OLDEST) -framework CoreAudio -framework CoreFoundation -framework AudioToolbox $< -o $@

# a whole validation pass in one window (tools/validate.sh, docs/TEST-DESIGN.md goal 1a): it installs the
# debug build and then the release package itself (it asks for administrator approval once), captures the
# driver's log, runs every automatic check, the steps at the box last, and prints one summary. It opens with
# the setup and when you're needed (measured times), and checks the setup before the long automatic part; the
# package installed once before. ARGS="--package <pkg>" tests a given package. "--only-<section>" or
# "--no-<section>" runs a part of it, which then isn't a full validation; "--help" lists the sections.
# SL3_EEPROM_IMAGE=<image> adds the EEPROM check first.
validate: panel apitest latency dump flash
	tools/validate.sh $(ARGS)

# several boxes' validation passes at the same time, for the maintainers (docs/MAINTAINING.md, "Box runs"): this
# checkout's box, then each of WITH's, all attached to this Mac:
#   make validate-together WITH="<SL 2 checkout> <SL 4 checkout>"
validate-together:
	tools/validate-together.sh "$(CURDIR)" $(WITH) $(ARGS)

# the box's life on USB that needs someone at the box (tools/lifecycle.sh): a cold plug with Audio MIDI Setup open, a
# restart idle and while streaming, a replug within 2 s, StartIO during an unplug; this checkout's box and each of
# WITH's, all attached to this Mac at once, on their installed drivers (the debug builds, for every check):
#   make lifecycle WITH="<SL 2 checkout> <SL 4 checkout>"   ARGS="--only <step>..." for some steps
lifecycle: latency
	tools/lifecycle.sh $(WITH) $(ARGS)

# the hardware tests in one run (tools/hwtest.sh), on the installed driver with a box attached
# (install a debug build first, make install DEBUG=1, to also run the debug-only tests):
#   make hwtest ARGS="--loopback"   with the stereo loopback cable in (LEFT (3-4) Out to In); add
#                                   --no-physical to leave out the steps that need someone at the box
#                                   (each deck's LINE/PHONO switch, unplug and replug)
hwtest: panel apitest latency flash
	tools/hwtest.sh $(ARGS)

clean:
	rm -f SL3Device Sl3Api sl3panel sl3apitest sl3dump sl3flash
	rm -rf tools/latency/bin "SL 3 Control Panel.app" build

.PHONY: format facts factstest hosttests-begin analyze hwtesttest togethertest lifecycletest uidtest pitest apicoretest dumpargstest hosttests all plugin check-kernel-buffers check-txlists macos-calls install api panel dump flash flashargstest flashimagetest flashstandintest controlpanel package apitest latency hwtest validate validate-together lifecycle clean mixtest reporttest faulttest paneltest controlpaneltest kittest
