#!/bin/bash
# test-control-panel.sh [--picture yes|no <png>]: builds the control panel's own source with test-control-panel.swift,
# which stands in for CoreAudio, and runs it: no box, no driver (make controlpaneltest).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# The test has the program's entry point, so the app's goes; and it says whether a window can be seen, as it shows none.
sed -e 's/^@main$//' -e 's/^    NSApp\.windows\.contains { .*$/    Standin.windowSeen/' "$HERE/SL3ControlPanel.swift" > "$TMP/SL3ControlPanel.swift"
grep -q '^    Standin.windowSeen$' "$TMP/SL3ControlPanel.swift" || { echo "controlpaneltest: FAIL (windowVisible() isn't as this script expects)"; exit 1; }
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos12.0" -import-objc-header "$HERE/../../plugin/SL3Status.h" \
    "$TMP/SL3ControlPanel.swift" "$HERE/test-control-panel.swift" -o "$TMP/test"
"$TMP/test" "$@"
