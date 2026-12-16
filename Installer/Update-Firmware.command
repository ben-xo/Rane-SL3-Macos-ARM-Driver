#!/bin/bash
# Update-Firmware.command — update (or restore) the firmware of a Rane SL 3 over USB. Its Spanish twin,
# Español/Actualizar-Firmware.command, runs it in Spanish.
#
# The SL 3 keeps its firmware in an EEPROM on the box. Boxes in the field run different versions
# (2.31 on some); the newest, 2.50, is in Rane's last SL 3 driver for Mac, Sl3-2.0.1f2.zip. If the
# firmware is lost (an interrupted update), the box comes up with no strings and no audio, and the
# driver reports it as needing its firmware. (A box that does not enumerate at all can only be
# recovered by writing the EEPROM chip directly: see tools/firmware/README.md.)
# The firmware is Rane's and is not part of this driver. Rane no longer hosts the zip, but the
# Internet Archive keeps a copy. This script:
#   1. finds Sl3-2.0.1f2.zip in ~/Downloads, or downloads it from the Internet Archive; the zip is
#      checked against its SHA-256, so only Rane's original file is used; failing that, it says
#      where to download it and opens the link;
#   2. extracts the firmware from Rane's package (tools/firmware/extract-sl3-firmware.py),
#   3. installs it where sl3flash looks for it (/Library/Audio/Plug-Ins/HAL/SL3Device.firmware),
#   4. checks the attached box with sl3flash and, if its EEPROM does not already hold this
#      firmware, asks before writing it. sl3flash saves the EEPROM first, and never writes older
#      firmware than the box runs.
# Nothing else from the download is installed or kept, and a zip found in ~/Downloads is left
# untouched. Uninstall.command removes the firmware image on this Mac with the driver.
#
# It needs the SL 3 audio driver installed (Install.command). It runs from the download (tools from
# its tools/firmware), from the control panel app, which carries it with those tools ("Update
# Firmware…"), or from Installer/ in a checkout of this repository (tools from tools/firmware). It
# uses the checkout's own sl3flash (`make flash`) when run from a checkout, else the one the driver
# package installs.
set -e
# Rane's zip as the Internet Archive captured it in 2017 ("id_": the file exactly as served).
RANE_URL="https://web.archive.org/web/20170721213635id_/http://dj.rane.com/files/product-downloads/Sl3-2.0.1f2.zip"
RANE_SHA="e6558b7d8c95148a9629a0c2a70dfb8e4dd0351fb03c43b158304a08f1617264"
DL="$HOME/Downloads"
HERE="$(cd "$(dirname "$0")" && pwd)"
# The tools: beside this script in the control panel app, in tools/firmware beside it in the download, else in
# the checkout whose Installer/ holds it.
CHECKOUT=""
if [ -f "$HERE/extract-sl3-firmware.py" ]; then
    FW="$HERE"
elif [ -f "$HERE/tools/firmware/extract-sl3-firmware.py" ]; then
    FW="$HERE/tools/firmware"
else
    CHECKOUT="$(cd "$HERE/.." && pwd)"
    FW="$CHECKOUT/tools/firmware"
fi
EXTRACT="$FW/extract-sl3-firmware.py"
INSTALL="$FW/sl3-firmware-install.sh"
# sl3flash: the checkout's own build (`make flash`) when run from a checkout, else the installed one; never one
# beside the download, whose parent folder is the user's (Downloads, say).
FLASH=/usr/local/bin/sl3flash
if [ -n "$CHECKOUT" ] && [ -x "$CHECKOUT/sl3flash" ]; then FLASH="$CHECKOUT/sl3flash"; fi
DRIVER="/Library/Audio/Plug-Ins/HAL/SL3Device.driver"

# >>> ui-lang: the same in every end-user script that speaks Spanish; tools/check-package.sh (check 8) checks the
# copies are identical. UI_LANG comes from the environment: es when one of the download's Español/ commands runs
# this one, en otherwise, whatever the Mac's language (docs/LOCALISATION.md). msg EN ES prints the message in
# that language, with a newline.
[ "${UI_LANG:-}" = es ] || UI_LANG=en
export UI_LANG
msg() {
    if [ "$UI_LANG" = es ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi
}
# <<< ui-lang

command -v python3 >/dev/null || { msg "python3 is required (install the Xcode Command Line Tools)." \
    "Hace falta python3 (instala las Xcode Command Line Tools)."; exit 1; }
[ -d "$DRIVER" ] || { msg "The SL 3 audio driver is not installed; run Install.command first." \
    "El driver de audio de la SL 3 no está instalado; ejecuta primero Instalar.command."; exit 1; }

# Everything unpacked or extracted goes in WORK, which is deleted on exit; only the download
# itself is left in ~/Downloads.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/sl3fw.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

# Rane's 2.0.1f2 zip (firmware 2.50): a copy in ~/Downloads (a browser may have added "(1)" to its
# name), else a fresh download. Only a zip with the original's SHA-256 is used.
rane_ok() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$RANE_SHA" ]; }
ZIP=""
while IFS= read -r z; do
    if rane_ok "$z"; then ZIP="$z"; break; fi
    name=$(basename "$z")
    msg "Ignoring $name: it is not Rane's original file." \
        "Se ignora $name: no es el archivo original de Rane."
done < <(find "$DL" -maxdepth 1 -iname "Sl3-2.0.1f2*.zip" 2>/dev/null)
if [ -z "$ZIP" ]; then
    msg "Downloading Rane's SL 3 driver 2.0.1f2 (firmware 2.50) from the Internet Archive ..." \
        "Descargando el driver SL 3 2.0.1f2 de Rane (firmware 2.50) del Internet Archive ..."
    if curl -fsSL --max-time 120 -o "$WORK/Sl3-2.0.1f2.zip" "$RANE_URL" && rane_ok "$WORK/Sl3-2.0.1f2.zip"; then
        ZIP="$WORK/Sl3-2.0.1f2.zip"
    else
        # The Internet Archive refuses some addresses (VPNs, rate limits): a browser usually gets it.
        msg "The download failed or was not Rane's original file." \
            "La descarga ha fallado o no era el archivo original de Rane."
        echo
        msg "Download Rane's Sl3-2.0.1f2.zip into your Downloads folder, then run this again:" \
            "Descarga Sl3-2.0.1f2.zip de Rane en tu carpeta Descargas y vuelve a ejecutar esto:"
        msg "    $RANE_URL" \
            "    $RANE_URL"
        open "$RANE_URL" 2>/dev/null || true
        exit 1
    fi
fi
name=$(basename "$ZIP")
msg "Using $name" \
    "Usando $name"
unzip -q -o "$ZIP" -d "$WORK/rane"
PKG="$WORK/rane/Sl3.pkg"
[ -f "$PKG" ] || { msg "The zip has no Sl3.pkg." "El zip no contiene Sl3.pkg."; exit 1; }

msg "Extracting firmware from Sl3.pkg ..." \
    "Extrayendo el firmware de Sl3.pkg ..."
python3 "$EXTRACT" "$PKG" "$WORK/out"
BOOT="$WORK/out/sl3_bootstrap_firmware.bin"
FINAL="$WORK/out/sl3_final_firmware.bin"
[ -f "$BOOT" ] && [ -f "$FINAL" ] || { msg "extraction did not produce the expected firmware images." \
    "la extracción no ha producido las imágenes de firmware esperadas."; exit 1; }

echo
msg "Installing the firmware next to the driver..." \
    "Instalando el firmware junto al driver..."
msg "(Approve it when macOS asks: with your Mac's password or Touch ID.)" \
    "(Apruébalo cuando macOS lo pida: con la contraseña de tu Mac o con Touch ID.)"
sudo "$INSTALL" "$BOOT" "$FINAL"

echo
if [ ! -x "$FLASH" ]; then
    msg "sl3flash, which writes the firmware over USB, is missing: install the driver package, or" \
        "Falta sl3flash, que escribe el firmware por USB: instala el paquete del driver, o"
    msg "build it with 'make flash', and run this again." \
        "compílalo con 'make flash', y vuelve a ejecutar esto."
    exit 0
fi
msg "Checking the SL 3 ..." \
    "Comprobando la SL 3 ..."
rc=0; "$FLASH" --check || rc=$?
case $rc in
    0)  ;;   # already holds this firmware, or runs newer
    3)  echo
        msg "Stop any audio on the SL 3 and quit Serato and sl3panel before continuing. The SL 3" \
            "Para el audio de la SL 3 y cierra Serato y sl3panel antes de seguir. El SL 3"
        msg "Control Panel can stay open; change nothing in it until this has finished." \
            "Control Panel puede quedar abierto; no cambies nada en él hasta que esto termine."
        # Yes is y in English and s (si) in Spanish: either is accepted in both.
        read -r -p "$(msg "Write the firmware to the SL 3 now? [y/N] " "¿Escribir el firmware en la SL 3 ahora? [s/N] ")" answer
        if [[ "$answer" =~ ^[YySs] ]]; then "$FLASH" --update --yes; else msg "Nothing written." "No se ha escrito nada."; fi ;;
    *)  msg "sl3flash could not check the box (see above); connect it and run this again." \
            "sl3flash no ha podido comprobar la SL 3 (ver arriba); conéctala y vuelve a ejecutar esto."; exit 1 ;;
esac
msg "Done." \
    "Hecho."
