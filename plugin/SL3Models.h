/*
 * SL3Models.h — the Rane SL 3: each fact that tells it from another Rane box, given once (plugin/RaneModel.h says how
 * the drivers' model tables work). The driver reads the macros; the tools and the Control Panel read the row,
 * kRaneModels[], which is built from them. Each value is [read] from the box's descriptors and firmware and Rane's
 * Sl3Api (docs/SL3-COMMANDS.md), unless marked otherwise.
 */
#ifndef SL3_MODELS_H
#define SL3_MODELS_H
#include "RaneModel.h"

/* The driver: its log subsystem and the stem of its UIDs; its custom properties. */
#define SL3_DRIVER_ID        "com.rane.sl3"
#define SL3_DEVICE_UID       SL3_DRIVER_ID ".hal.device"   /* rane_device_uid's, for the SL 3's one model (no uid) */
#define SL3_MODEL_UID        SL3_DRIVER_ID ".hal.model"
#define kSL3PropHIDCommand   'sl3h'   /* CFDataRef (64B cmd in -> 64B reply out) */
#define kSL3PropStatus       'sl3s'   /* CFDataRef (RaneStatusPacket out) */
#define kSL3PropUnsolQueue   'sl3q'   /* CFDataRef (this client's queued 64B reports, oldest first) */
#define kSL3PropMeters       'sl3m'   /* CFDataRef (12 Float32: peak level of inputs 1-6, then outputs 1-6) */
#define kSL3PropAppDecks     'sl3d'   /* CFNumberRef: set by Sl3Api inside Serato, which expects its decks back (app_decks); reads 1 from then until they go on thru */
#define kSL3PropInSafety     'sl3i'   /* CFNumberRef (int): the input safety offset setting in us; set with nothing streaming */
#define kSL3PropSettings     'sl3c'   /* CFDataRef: read, each deck's phono sensitivity step (0-15: 2.5 + 0.5 n mV), as the driver last
                                         read the box's control bytes; written, [deck, step]: that deck's set. Announced when one changes */
#define kSL3PropThru         'sl3t'   /* CFDataRef: read, each deck's thru (1 = analogue thru, 0 = USB audio), as the status has it;
                                         written, [deck, 1 or 0]: that deck set by hand. Announced when a deck changes */

/* Its USB identity: one product ID, running its firmware and with none alike; 0x0003 after HID 0x1A
   (docs/SL3-COMMANDS.md). */
#define SL3_VID              0x1cc5
#define SL3_PID              0x0001
#define SL3_ALT_PID          0x0003
#define SL3_NAME             "SL 3"        /* the audio device's name */
#define SL3_PRODUCT          "Rane SL 3"   /* the model's name, in the log (its USB product string is "SL 3") */

/* Its audio: six channels each way, packed 24-bit samples (3 bytes, no pad), 7 frames a microframe. */
#define SL3_NCH              6
#define SL3_FRAME_BYTES      18
#define SL3_PKT_MAX          126   /* wMaxPacketSize of EP 0x06 and EP 0x82 */
#define SL3_IN_NAMES(X)      X("Aux In L") X("Aux In R") X("Left Deck In L") X("Left Deck In R") \
                             X("Right Deck In L") X("Right Deck In R")
#define SL3_OUT_NAMES(X)     X("Aux Out L") X("Aux Out R") X("Left Deck Out L") X("Left Deck Out R") \
                             X("Right Deck Out L") X("Right Deck Out R")

/* Its rates: 44.1 kHz, which it powers up at, and 48 kHz, set by the computer (0x31). The driver starts at 48 kHz
   (SL3Device.m, g_sr), as Rane's did. */
#define SL3_RATE_1           44100
#define SL3_RATE_2           48000
#define SL3_RATE_OWNER       RANE_RATE_HOST

/* Its decks: three, Aux, Left and Right, each with analogue thru, set by its output-source control byte (8, 14, 20)
   through the driver's own deck code (its thru property, 'sl3t'). */
#define SL3_THRU_PAIRS       3

/* What it reports and has: a LINE/PHONO switch per deck (control bytes 0-2, report 0x38); its power supply (control
   byte 21); six overload flags (0x35, report 0x34); one USB port. */
#define SL3_PHONO_SWITCHES   3
#define SL3_REPORTS_POWER    true
#define SL3_OVERLOAD_FLAGS   6
#define SL3_USB_PORTS        1

/* Its firmware: 2.50, the image in Rane's last driver (Sl3Api 2.0.1f2), which sl3flash has written to an SL 3
   (tools/firmware/README.md); boxes in the field run older ones, e.g. 2.31. */
#define SL3_FW_LATEST_MAJ    2
#define SL3_FW_LATEST_MIN    50
#define SL3_FLASHER_PROVEN   true

static const char *const kSL3InNames[] = { SL3_IN_NAMES(RANE_STR) };
static const char *const kSL3OutNames[] = { SL3_OUT_NAMES(RANE_STR) };
static const double kSL3Rates[] = { SL3_RATE_1, SL3_RATE_2 };
_Static_assert(sizeof kSL3InNames / sizeof *kSL3InNames == SL3_NCH && sizeof kSL3OutNames / sizeof *kSL3OutNames == SL3_NCH,
               "a name for each channel");
_Static_assert(SL3_FRAME_BYTES == SL3_NCH * 3 && SL3_PKT_MAX == 7 * SL3_FRAME_BYTES, "7 frames of 6 packed samples a packet");

static const RaneModel kRaneModels[] = {
    { .pid = SL3_PID, .alt_pid = SL3_ALT_PID,
      .nch_out = SL3_NCH, .nch_in = SL3_NCH, .frame_out = SL3_FRAME_BYTES, .frame_in = SL3_FRAME_BYTES,
      .pkt_out = SL3_PKT_MAX, .pkt_in = SL3_PKT_MAX,
      .name = SL3_NAME, .product = SL3_PRODUCT, .uid = NULL, .out_names = kSL3OutNames, .in_names = kSL3InNames,
      .usb_ports = SL3_USB_PORTS, .fw_maj = SL3_FW_LATEST_MAJ, .fw_min = SL3_FW_LATEST_MIN,
      .title = SL3_NAME, .rates = kSL3Rates, .nrates = sizeof kSL3Rates / sizeof *kSL3Rates, .rate_owner = SL3_RATE_OWNER,
      .thru_pairs = SL3_THRU_PAIRS,
      .phono_switches = SL3_PHONO_SWITCHES, .reports_power = SL3_REPORTS_POWER, .overload_flags = SL3_OVERLOAD_FLAGS,
      .flasher_proven = SL3_FLASHER_PROVEN },
};
#define RANE_NMODELS (sizeof kRaneModels / sizeof *kRaneModels)

#endif
