#!/bin/bash
# test-sl3flash-unknown-image.sh [firmware dir] — sl3flash refuses to write a final image that isn't one of
# Rane's known builds without --force, before it looks for a box. Runs the real sl3flash, so only with no
# Rane device attached (rane-attached.sh, which also stops when the USB tree can't be read).
#
#   [firmware dir]  where Rane's SL 3 images are (default: /Library/Audio/Plug-Ins/HAL/SL3Device.firmware,
#                   where sl3-firmware-install.sh puts them)
#
# It copies Rane's final image into a temporary folder with one payload byte changed and the header's
# CRC-32 recomputed, so the copy passes every check sl3flash makes (length, CRC, IDs, EEPROM identity)
# except Rane's SHA-256. Nothing of Rane's is committed: the copy is made here, from the installed image,
# and deleted at the end. Then:
#   - The installed image must be Rane's known build: its SHA-256 is the one sl3flash.m lists. That's
#     checked by hash, not by running sl3flash on it, since a known image would get past the refusal to
#     the box lookup.
#   - `sl3flash --update --firmware <copy>` must say "NOT a known Rane build", refuse with "not writing a
#     final image that isn't one of Rane's known builds without --force", and exit 1, without looking for
#     a box. Its input is /dev/null, so even a broken refusal couldn't get past the typed "yes".
# Prints PASS or FAIL for each check, then the summary; exit status 0 = every check passed.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=${1:-/Library/Audio/Plug-Ins/HAL/SL3Device.firmware}

# Never with a Rane USB device attached (review lens 40), and not when that can't be told.
. "$ROOT/tools/firmware/rane-attached.sh"
no_rane_attached test-sl3flash-unknown-image || exit 1

[ -f "$SRC/sl3_final_firmware.bin" ] || { echo "no sl3_final_firmware.bin in $SRC: install Rane's images first (tools/firmware/sl3-firmware-install.sh)"; exit 2; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; fails=$((fails + 1)); }

# Build sl3flash from this tree.
make -C "$ROOT" -s flash > "$T/build.out" 2>&1 || { cat "$T/build.out"; echo "FAIL  make flash"; exit 1; }

# The crafted copy: one payload byte past the EEPROM identity flipped, the header's CRC-32 recomputed.
mkdir "$T/fw"
python3 -I - "$SRC/sl3_final_firmware.bin" "$T/fw/sl3_final_firmware.bin" > "$T/craft.out" 2>&1 <<'EOF'
import hashlib, struct, sys, zlib
RANE_HDR = 0x40
data = bytearray(open(sys.argv[1], "rb").read())
plen, pcrc = struct.unpack(">II", data[0x38:0x40])
assert len(data) - RANE_HDR == plen, "payload length doesn't match the header"
assert zlib.crc32(bytes(data[RANE_HDR:])) & 0xFFFFFFFF == pcrc, "the header's CRC isn't the payload's CRC-32"
print("original sha256 " + hashlib.sha256(data).hexdigest())
data[RANE_HDR + 0x200] ^= 0xFF
data[0x3C:0x40] = struct.pack(">I", zlib.crc32(bytes(data[RANE_HDR:])) & 0xFFFFFFFF)
open(sys.argv[2], "wb").write(data)
print("crafted sha256 " + hashlib.sha256(data).hexdigest())
EOF
if [ $? = 0 ]; then
    pass "a copy of Rane's image with one byte changed and its CRC recomputed ($(grep crafted "$T/craft.out" | cut -c16-31)…)"
else
    fail "couldn't make the crafted copy: $(tail -1 "$T/craft.out")"
fi

# The installed image is Rane's known build (the hash sl3flash and the extractor know), so the copy differs
# from it only by the byte changed here.
orig=$(grep original "$T/craft.out" | awk '{print $3}')
if grep -q "$orig" "$ROOT/tools/firmware/sl3flash.m"; then pass "the installed image is Rane's known build (sha256 ${orig:0:16}…)"
else fail "the installed image isn't the build sl3flash knows (sha256 ${orig:0:16}…): the test needs Rane's image"; fi

# sl3flash --update with the crafted copy: refused before any box lookup.
if [ -f "$T/fw/sl3_final_firmware.bin" ]; then
    out=$("$ROOT/sl3flash" --update --firmware "$T/fw" < /dev/null 2>&1); rc=$?
    if [ $rc = 1 ] && grep -qF "NOT a known Rane build" <<< "$out" &&
       grep -qF "not writing a final image that isn't one of Rane's known builds without --force" <<< "$out" &&
       ! grep -qE "no SL 3 found|SL 3 running|connected" <<< "$out"; then
        pass "sl3flash --update refuses the unknown image without --force, before looking for a box (exit 1)"
    else
        fail "sl3flash --update with the unknown image: exit $rc: $(tr '\n' ' ' <<< "$out")"
    fi
fi

[ $fails = 0 ] && echo "test-sl3flash-unknown-image: PASS" || { echo "test-sl3flash-unknown-image: FAIL ($fails)"; exit 1; }
