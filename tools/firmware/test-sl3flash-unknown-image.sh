#!/bin/bash
# test-sl3flash-unknown-image.sh [firmware dir] — sl3flash refuses to write a final image that isn't one of
# Rane's known builds without --force. sl3flash looks for the box before it reads the images, so this runs a
# build of it whose box is a stand-in (test-sl3flash-standin.sh --build), which can't reach a device. As it runs
# --update, still only with no Rane device attached (rane-attached.sh, which also stops when the USB tree can't
# be read).
#
#   [firmware dir]  where Rane's SL 3 images are (default: /Library/Audio/Plug-Ins/HAL/SL3Device.firmware,
#                   where sl3-firmware-install.sh puts them)
#
# It copies Rane's final image into a temporary folder with one payload byte changed and the header's
# CRC-32 recomputed, so the copy passes every check sl3flash makes (length, CRC, IDs, EEPROM identity)
# except Rane's SHA-256. Nothing of Rane's is committed: the copy is made here, from the installed image,
# and deleted at the end. Then:
#   - The installed image must be Rane's known build: its SHA-256 is the one sl3flash.m lists. That's
#     checked by hash, not by running sl3flash on it, since a known image would get past the refusal.
#   - `sl3flash --update --firmware <copy>` must say "NOT a known Rane build", refuse with "not writing a
#     final image that isn't one of Rane's known builds without --force", and exit 1, with nothing sent to
#     the stand-in box. Its input is /dev/null, so even a broken refusal couldn't get past the typed "yes".
# Prints PASS or FAIL for each check, then the summary; exit status 0 = every check passed. Everything it prints, a
# refusal included, is also kept in build/flashimagetest-<date>-<time>.txt, so the result can be read after the
# window is closed.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$ROOT/build"
LOG="$ROOT/build/flashimagetest-$(date +%Y%m%d-%H%M%S).txt"
echo "test-sl3flash-unknown-image: its output is kept in ${LOG#"$ROOT"/}"
exec > >(tee "$LOG") 2>&1
SRC=${1:-/Library/Audio/Plug-Ins/HAL/SL3Device.firmware}

# Never with a Rane USB device attached (review lens 40), and not when that can't be told; nor without Rane's installed
# image. Then it doesn't run, and says so where make package's last line shows it.
. "$ROOT/tools/firmware/rane-attached.sh" || exit 1
if ! why=$(no_rane_attached "test-sl3flash-unknown-image" 2>&1); then why=${why#test-sl3flash-unknown-image: }; not_run_here flashimagetest "${why%%: not running*}"; exit 0; fi
[ -f "$SRC/sl3_final_firmware.bin" ] || { not_run_here flashimagetest "no sl3_final_firmware.bin in $SRC (tools/firmware/sl3-firmware-install.sh installs Rane's images)"; exit 0; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; fails=$((fails + 1)); }

# Build sl3flash from this tree, with the stand-in box.
"$ROOT/tools/firmware/test-sl3flash-standin.sh" --build "$T/sl3flash" || { echo "FAIL  build with stand-ins"; exit 1; }
head -c 16384 /dev/zero > "$T/eeprom"; : > "$T/wrote"

# The crafted copy: one payload byte past the EEPROM identity flipped, the header's CRC-32 recomputed.
mkdir "$T/fw"
if python3 -I - "$SRC/sl3_final_firmware.bin" "$T/fw/sl3_final_firmware.bin" > "$T/craft.out" 2>&1 <<'EOF'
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
then
    pass "a copy of Rane's image with one byte changed and its CRC recomputed ($(grep crafted "$T/craft.out" | cut -c16-31)…)"
else
    fail "couldn't make the crafted copy: $(tail -1 "$T/craft.out")"
fi

# The installed image is Rane's known build (the hash sl3flash and the extractor know), so the copy differs
# from it only by the byte changed here.
orig=$(grep original "$T/craft.out" | awk '{print $3}')
if grep -q "$orig" "$ROOT/tools/firmware/sl3flash.m"; then pass "the installed image is Rane's known build (sha256 ${orig:0:16}…)"
else fail "the installed image isn't the build sl3flash knows (sha256 ${orig:0:16}…): the test needs Rane's image"; fi

# sl3flash --update with the crafted copy, and a running box on firmware 2.50 that holds something else.
if [ -f "$T/fw/sl3_final_firmware.bin" ]; then
    out=$(cd "$T" && env BOX=running DRIVER= VERSION=2.50 AFTER=2.50 EEPROM="$T/eeprom" STREAMING= FAIL= WROTE="$T/wrote" \
        ./sl3flash --update --firmware "$T/fw" < /dev/null 2>&1); rc=$?
    if [ $rc = 1 ] && grep -qF "NOT a known Rane build" <<< "$out" &&
       [ "$(tail -n 1 <<< "$out")" = "not writing a final image that isn't one of Rane's known builds without --force" ] &&
       [ ! -s "$T/wrote" ]; then
        pass "sl3flash --update refuses the unknown image without --force, with nothing sent to the box (exit 1)"
    else
        fail "sl3flash --update with the unknown image: exit $rc, sent '$(tr '\n' ' ' < "$T/wrote")': $(tr '\n' ' ' <<< "$out")"
    fi
fi

if [ $fails = 0 ]; then echo "test-sl3flash-unknown-image: PASS"; else echo "test-sl3flash-unknown-image: FAIL ($fails)"; exit 1; fi
