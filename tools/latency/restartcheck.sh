#!/bin/bash
# restartcheck.sh — three streams in a row. Each must start the deep schedule cleanly (no "Failed to
# claim", no refused enqueues) and find all its loopback clicks; with a debug build, each stop must also
# leave no transfer queued after its second abort; and the driver's host process must survive them all.
# Works with release and debug builds. It measures at the device's rate as it finds it, read once at the
# start: a rate change during the run isn't followed. Exit status 0 = pass, 1 = fail, 2 = not run (no
# device, or no driver host): no result either way.
S=$(dirname "$0")
B="$S/bin"                                   # built by: make latency
DEV=${SL_DEVICE:-SL 3}                       # CoreAudio device name (substring)
SUBSYS=${SL_LOG_SUBSYSTEM:-com.rane.sl3}     # the driver's os_log subsystem
LOOP=${SL_LOOP_CH:-3}                        # the looped-back channel: 3 = Left Deck L (Out to In)
BUNDLE=${SL_DRIVER_BUNDLE:-SL3Device.driver} # the driver's bundle: its host is "Core Audio Driver (<bundle>)"
start=$(date '+%Y-%m-%d %H:%M:%S')
fail=0
# The device, and its rate, read once. No device is "not run", not a failure.
rate=$("$B/setrate" "$DEV" 2>/dev/null | grep -oE '[0-9]{5,6}' | head -1)
[ -n "$rate" ] || { echo "not run: no \"$DEV\" device (is the box connected, and the driver loaded?)"; exit 2; }
echo "$DEV at $rate Hz (read once: a rate change during the run isn't followed)"
# The driver's host process before the streams (a crash in the driver restarts it: driver-host.sh). None
# means the driver isn't loaded: "not run" too.
host=$("$S/driver-host.sh" "$BUNDLE") || { echo "not run: the driver's host process wasn't found (is the driver loaded?)"; exit 2; }

# Three streams, each measuring round-trip latency with 4 clicks.
for i in 1 2 3; do
    echo -n "stream $i: "
    line=$("$B/rtlat" "$DEV" "$LOOP" "$LOOP" 4 128 | grep -E 'mean|not found' | head -1)
    echo "$line"
    echo "$line" | grep -q '(4/4 clicks)' || fail=1
done

# What the driver logged for them.
sleep 1
log=$(/usr/bin/log show --start "$start" --style compact --predicate "subsystem == \"$SUBSYS\"" 2>/dev/null \
    | grep -E 'Deep-schedule playback started|Failed to claim|enqueue refused|dp result' | sed -E 's/.*\] \[SL[0-9]\] //')
echo "$log"
# Pass only if all three streams started, none failed to claim, and no enqueue was refused.
[ "$(echo "$log" | grep -c 'Deep-schedule playback started')" -ge 3 ] || { echo "FAIL: fewer than 3 streams started"; fail=1; }
echo "$log" | grep -qE 'Failed to claim|enqueue refused for frame' && { echo "FAIL: a stream did not start cleanly"; fail=1; }
# A debug build logs, at each stop, the transfers still queued after the second abort: there must be none
# (the bug catalogue's entry on a transfer queued after the abort). A release build logs nothing here.
# A stop whose box is gone ("Streaming stopped (box disconnected)") is the exception: its aborted
# transfers' completions reach the driver late, after the stop, so it can count them here without any
# being left behind [measured: an SL 3 unplugged mid-stream counted 114, and its next stream started
# with the count back to 0].
counts=$(/usr/bin/log show --start "$start" --style compact --predicate "subsystem == \"$SUBSYS\"" 2>/dev/null \
    | awk '/DBG stop: [1-9][0-9]* transfer\(s\) queued and not completed after the second abort/ { pending = 1; next }
           /Streaming stopped/ { if (pending) { if (/\(box disconnected\)/) gone++; else left++ } pending = 0 }
           END { print left + 0, gone + 0 }')
left=${counts% *}; gone=${counts#* }
[ "$gone" = 0 ] || echo "($gone stop(s) with the box gone counted late completions after the second abort: expected)"
[ "$left" = 0 ] || { echo "FAIL: $left stop(s) left a transfer queued after the second abort"; fail=1; }
# The driver's host survived the three streams.
if [ -n "$host" ]; then
    host2=$("$S/driver-host.sh" "$BUNDLE" 2>/dev/null)
    [ "$host2" = "$host" ] && echo "driver host pid $host kept" \
        || { echo "FAIL: the driver's host process restarted (pid $host -> ${host2:-gone})"; fail=1; }
fi
[ $fail = 0 ] && echo "PASS" || echo "FAIL"
exit $fail
