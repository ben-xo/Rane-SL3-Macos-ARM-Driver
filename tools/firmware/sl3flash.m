#import <Foundation/Foundation.h>
#import "SL3Passthrough.h"
#include "../../plugin/SL3Models.h"   /* the box's IDs */

/* ---- the SL 3: everything particular to the box. The flow is tools/firmware/fx2flash.inc.m, the same in every
   FX2-based Rane box; it lists what this table defines. ---- */

#define BOX_NAME        "SL 3"
#define FLASHER         "sl3flash"
#define FLASHER_VERSION SL3_VERSION
#ifdef SL3FLASH_ARGS_ONLY
#define FLASHER_ARGS_ONLY
#endif
#define EXTRACTOR       "extract-sl3-firmware.py"
#define DEFAULT_DIR     "/Library/Audio/Plug-Ins/HAL/SL3Device.firmware"
#define BACKUP_PREFIX   "sl3-eeprom-backup"

#define BOX_VID          SL3_VID
#define BOX_PID          SL3_PID

/* The passthrough's calls and sizes (tools/SL3Passthrough.h). */
#define BOXH(fn)         sl3h_##fn
#define BOX_IS_BOOTSTRAP sl3_is_bootstrap
#define EEPROM_SIZE      SL3_EEPROM_SIZE
#define EEPROM_BLOCK     SL3_EEPROM_BLOCK
#define REPORT_LEN       SL3_REPORT
/* EEPROM bytes the final image holds, from address 0 (the phono sensitivities at 0x3FC0 are beyond it). */
#define IMAGE_LEN        0x38C0
#define DOT_MASK         0xFFF

/* The SL 3's IDs in a final image: the Rane header's bytes 0x20-0x25 (01, the VID and the PID, both big-endian,
   then 00), and the EEPROM's identity header after its boot byte (0xC0), which the box forces into bytes 0..4
   whenever block 0 is written. */
#define HEADER_IDS       0x01, 0x1C, 0xC5, 0x00, 0x01, 0x00
#define EEPROM_IDENT     0xC5, 0x1C, 0x01, 0x00

/* Rane's known SL 3 builds, by the SHA-256 of the image file as tools/firmware/extract-sl3-firmware.py writes it
   (the extractor checks the same hashes): the final image of firmware 2.50 (Rane's driver 2.0.1f2), and its
   bootstrap. Anything else is written (or run) only with --force. The second hash is that of the image's EEPROM
   contents (the file after its 0x40-byte header, the IMAGE_LEN bytes from EEPROM address 0, boot byte 0xC0), which
   tells the firmware a box on the bootstrap has in its EEPROM. */
#define KNOWN_FINALS \
    { "baabe452a65a4eceaff02189ea82c6d91b60bb82a626df4ebdf996b6d9f0e335", \
      "e45e8e6ca7715f3c8c6d5a20116a871e8c1b1cd816199902139769e1ec746446", 2, 50 },
#define KNOWN_BOOTSTRAP_SHA256 "b2bb84e4c5bb0da2726221a7bceb28e84a9806835f799369c71b562eb40b3c31"

/* The wording. The SL 3 with no firmware running is the EZ-USB's own device under the SL 3's IDs, with no strings. */
#define TXT_NO_FW            "with no firmware"
#define TXT_COMES_UP_NO_FW   "comes up with no firmware"
#define TXT_STARTS_NO_FW     "starts with no firmware"
#define TXT_RESTARTED_NO_FW  "the box restarted with no firmware running"
#define TXT_NO_FW_STATE      "state"
#define TXT_OPEN_NO_FW       "the box"
#define TXT_IMAGE_SIZE       "the SL 3's 0x38c0"
#define TXT_WRITING          "EEPROM marked not bootable (0x17); writing 0x38c0 bytes"
#define TXT_REREAD           "re-reading the image range"
#define TXT_BOOT_BYTE        "boot byte"
#define HELP_SAFETY \
    "It saves the EEPROM before writing, checks every image before it is sent, and verifies the whole EEPROM\n" \
    "before it marks the firmware bootable. A box left with no firmware can be written again; a box that no\n" \
    "longer enumerates needs the EEPROM written directly, with a SOIC-8 clip and a programmer.\n"
#define HAS_UNKNOWN_STATE    0

#include "fx2flash.inc.m"

/* ---- the SL 3's device hooks ---- */

/* By its strings: a device with the SL 3's IDs and a USB Product Name runs firmware (its own or the bootstrap); the
   EZ-USB's own device has none, and a blank FX2 is one by its VID. */
static fw_state box_state(io_service_t s, int vid, int *bcd) {
    *bcd = -1;
    if (vid != BOX_VID) return FW_LOADER;
    CFTypeRef name = IORegistryEntryCreateCFProperty(s, CFSTR("USB Product Name"), kCFAllocatorDefault, 0);
    if (!name) return FW_LOADER;
    CFRelease(name);
    return FW_RUNNING;
}

static void say_no_fw_box(const box_t *b) {
    printf("SL 3 with no firmware running (%04x:%04x, no strings)\n", b->vid, b->vid == BOX_VID ? BOX_PID : FX2_DEFAULT_PID);
}
