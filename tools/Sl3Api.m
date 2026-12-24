// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Sl3Api.m — Universal (arm64 + x86_64) replacement for /Library/Frameworks/Sl3Api.framework
 *
 * Rane's Sl3Api is the library Serato DJ Pro 2.5.5, Rane's "SL 3 Audio Control Panel" and its
 * Sl3SettingsService load to talk to an SL 3. This one implements the same exported functions, with
 * the same arguments, results and return codes as Rane's 2.0.1f2 (compared with its disassembly;
 * docs/SL3-AUDIO-ENGINE.md, "Sl3Api"), on top of the SL3Device CoreAudio HAL plug-in's custom
 * properties:
 *   'sl3h'  write a 64-byte HID command; the next read returns the box's reply
 *   'sl3s'  read the driver's status (RaneStatusPacket)
 *   'sl3q'  read this process's queued reports (the box's 0x34 / 0x38 / 0x39 and the driver's events)
 * Without the plug-in there is no path to the box: commands fail.
 *
 * Return codes, as Rane's: 0 = done, SL3_ERR_REPLY = the reply was for another command,
 * SL3_ERR_PARAM = unknown parameter id, SL3_ERR_IO = no box, no driver or no reply, SL3_ERR_BAD_ARG =
 * a handle that isn't open, or a bad argument. (Rane's SL2Api has a separate "not connected" code;
 * Rane's Sl3Api reports that as SL3_ERR_IO.) Callbacks are called on this library's own serial queue,
 * as Rane's are on its own monitor thread.
 *
 * Beneath the exports, the handles, the driver's device and status, one HID command at a time and its events are
 * tools/RaneApiCore.inc.m, shared with the other Rane drivers' Apis; the box's reports are decoded here
 * (dispatch_report).
 */

#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOKit/usb/IOUSBHostFamilyDefinitions.h>
#include <pthread.h>
#include <stdatomic.h>
#include <os/log.h>

#define VID 0x1cc5
#define PID 0x0001

#define kSL3PropHIDCommand  'sl3h'
#define kSL3PropStatus      'sl3s'
#define kSL3PropUnsolQueue  'sl3q'
#define kSL3PropAppDecks    'sl3d'

enum {
    SL3_OK          = 0,
    SL3_ERR_REPLY   = 1,
    SL3_ERR_PARAM   = 2,
    SL3_ERR_IO      = 4,
    SL3_ERR_BAD_ARG = 8,
};

/* The box's HID protocol (docs/SL3-COMMANDS.md): one 64-byte report per command and reply,
   [0] = command, [1..4] = tag, [5..] = arguments / results. */
enum {
    HID_REPORT_LEN          = 64,
    HID_MAX_ARGS            = HID_REPORT_LEN - 5,
    SL3_CONTROLS_LEN        = 22,     /* the audio control block (0x32 / 0x33): */
    SL3_CTL_BLOCK           = 3,      /*   3-8 Aux, 9-14 Left, 15-20 Right, */
    SL3_CTL_BLOCK_LEN       = 6,
    SL3_CTL_SOURCE          = 5,      /*   +5 each deck's output source: 1 = USB audio, 0 = analogue thru */
    SL3_CMD_VERSION         = 0x01,   /* reply [5] major, [6] minor */
    SL3_CMD_STATUS          = 0x0a,   /* reply [5] */
    SL3_CMD_GET_RATE        = 0x30,   /* reply [5..6] rate, big-endian */
    SL3_CMD_GET_CONTROLS    = 0x32,   /* reply [5..26] the control block */
    SL3_CMD_SET_CONTROLS    = 0x33,   /* [5] offset, [6] count, [7..] values */
    SL3_CMD_GET_OVERLOAD    = 0x35,   /* reply [5..10] */
    SL3_CMD_CHALLENGE       = 0x37,   /* [5..12] challenge -> reply [5..12] answer */
    SL3_REPORT_OVERLOAD     = 0x34,   /* the box's unsolicited reports: [5..10] */
    SL3_REPORT_PHONO        = 0x38,   /*   [5..7] LINE/PHONO switches: aux, left, right */
    SL3_REPORT_THRU         = 0x39,   /*   [5..8] output source: aux, left, right, ? (0 = thru) */
};

#define SL3_NDECKS           3
#define SL3_CTL_SOURCE_AT(d) (SL3_CTL_BLOCK + (d) * SL3_CTL_BLOCK_LEN + SL3_CTL_SOURCE)   /* 8, 14, 20 */

#include "RaneStatus.h"   /* the driver's status packet ('sl3s') */

/* Rane's API types */
typedef struct { uint32_t w[4]; } sl3_version;
typedef struct { uint8_t b[6]; } sl3_overload_status_data;
typedef struct { uint8_t aux, left, right; } sl3_phonoswitch_status_data;     /* != 0: phono */
typedef struct { uint8_t aux, left, right, unknown; } sl3_thrustate_status_data;   /* 0: analogue thru */
typedef struct { uint32_t status; uint32_t reserved; } sl3_usb_port_status_t; /* status 1: connected */
typedef struct { uint8_t percent; } sl3_firmware_status_data;

typedef void (*overload_cb_t)(sl3_overload_status_data *);
typedef void (*phono_cb_t)(sl3_phonoswitch_status_data *);
typedef void (*thru_cb_t)(sl3_thrustate_status_data *);
typedef void (*port_cb_t)(sl3_usb_port_status_t *);

/* The shared Api core (tools/RaneApiCore.inc.m), under the SL 3's names. Rane's Sl3Api has no port-status command (the
   SL 3 refuses 0x45) and no 0x13: no CMD_PORT_STATUS or CMD_BOOT_DEVICE, so a connect reports {1, 0}, as its
   HandleDeviceConnected does. Its error codes: no box and no reply are both SL3_ERR_IO. */
#define API_SUBSYSTEM        "com.rane.sl3api"
#define API_EVENT_QUEUE      "com.rane.sl3api.events"
#define DEVICE_UID           "com.rane.sl3.hal.device"
#define PLUGIN_BUNDLE        "io.github.pepeleedj.sl3device"
#define PROP_HID_COMMAND     kSL3PropHIDCommand
#define PROP_STATUS          kSL3PropStatus
#define PROP_UNSOL_QUEUE     kSL3PropUnsolQueue
#define STATUS_T             RaneStatusPacket
#define RH_OK                SL3_OK
#define RH_ERR_NO_REPLY      SL3_ERR_IO
#define RH_ERR_NOT_CONNECTED SL3_ERR_IO
#define RH_ERR_BAD_ARG       SL3_ERR_BAD_ARG
#define RH_ERR_WRONG_REPLY   SL3_ERR_REPLY
typedef sl3_usb_port_status_t RH_usb_port_status_t;
#define CLIENT_CALLBACKS     overload_cb_t overload; phono_cb_t phono; thru_cb_t thru; port_cb_t port;
static void dispatch_report(const uint8_t pkt[HID_REPORT_LEN]);
#include "RaneApiCore.inc.m"

/* sl3_open_private's buffer size, from the first open in the process (-1 if it was sl3_open), as Rane's keeps it. */
static int  g_initial_buffer_ms = -1;
static bool g_instance_made;

/* The driver has the box open. */
static bool box_connected(void) {
    RaneStatusPacket st;
    return hal_get_status(&st) && st.connected;
}

/* As Rane's HandleUnsolicitedData: the report's payload goes to the matching callback of every open handle. */
static void dispatch_report(const uint8_t pkt[HID_REPORT_LEN]) {
    int n;
    Client *cs = clients_snapshot(&n);
    for (int i = 0; i < n; i++) {
        if (pkt[0] == SL3_REPORT_OVERLOAD && cs[i].overload) {
            sl3_overload_status_data o;
            memcpy(o.b, pkt + 5, sizeof o.b);
            cs[i].overload(&o);
        } else if (pkt[0] == SL3_REPORT_PHONO && cs[i].phono) {
            sl3_phonoswitch_status_data p = { pkt[5], pkt[6], pkt[7] };
            cs[i].phono(&p);
        } else if (pkt[0] == SL3_REPORT_THRU && cs[i].thru) {
            sl3_thrustate_status_data t = { pkt[5], pkt[6], pkt[7], pkt[8] };
            cs[i].thru(&t);
        }
    }
    free(cs);
    TRACE(": report %{public}.12P", pkt);
}

/* ============================================================================
 * Exported functions, as Rane's
 * ============================================================================ */

#define EXPORT __attribute__((visibility("default")))

/* A new handle (open_handle). Only the first open in the process sets the initial buffer size, as Rane's; the latency
   setting starts at 4 ms, where Rane's Sl3SettingsService keeps it. */
static void *sl3_open_handle(int initial_buffer_ms) {
    pthread_mutex_lock(&g_state_lock);
    if (!g_instance_made) { g_instance_made = true; g_initial_buffer_ms = initial_buffer_ms; g_buffer_ms = 4; }
    pthread_mutex_unlock(&g_state_lock);
    return open_handle(0);
}

EXPORT void *sl3_open(void) { return sl3_open_handle(-1); }

EXPORT void sl3_close(void *h) { close_handle(h); }

EXPORT int sl3_get_api_version(sl3_version *v) {
    if (!v) return RET(SL3_ERR_BAD_ARG);
    *v = (sl3_version){ { 2, 0, 1, 2 } };
    return RET(SL3_OK);
}

/* Rane's reports its kernel extension's version, {2, 0, 1, 2}: the same here, with the box
   attached (Rane's kernel extension answered only then). */
EXPORT int sl3_get_driver_version(void *h, sl3_version *v) {
    if (!handle_ok(h) || !v) return RET(SL3_ERR_BAD_ARG);
    if (!box_connected()) return RET(SL3_ERR_IO);
    *v = (sl3_version){ { 2, 0, 1, 2 } };
    return RET(SL3_OK);
}

EXPORT int sl3_get_vendor_id(void *h, int *vid) {
    if (!handle_ok(h) || !vid) return RET(SL3_ERR_BAD_ARG);
    if (!box_connected()) return RET(SL3_ERR_IO);
    *vid = VID;
    return RET(SL3_OK);
}
EXPORT int sl3_get_product_id(void *h, int *pid) {
    if (!handle_ok(h) || !pid) return RET(SL3_ERR_BAD_ARG);
    if (!box_connected()) return RET(SL3_ERR_IO);
    *pid = PID;
    return RET(SL3_OK);
}

/* Ask the box (0x01): words 0 and 1 are the major and minor version; words 2 and 3 are left as
   they were, as Rane's leaves them. */
EXPORT int sl3_get_firmware_version(void *h, sl3_version *v) {
    if (!handle_ok(h) || !v) return RET(SL3_ERR_BAD_ARG);
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_VERSION, NULL, 0, r);
    if (e) return RET(e);
    v->w[0] = r[5];
    v->w[1] = r[6];
    return RET(SL3_OK);
}

/* The firmware Rane's framework embeds is v2.50. */
EXPORT int sl3_get_firmware_embedded_version(void *h, sl3_version *v) {
    if (!handle_ok(h) || !v) return RET(SL3_ERR_BAD_ARG);
    *v = (sl3_version){ { 2, 50, 0, 0 } };
    return RET(SL3_OK);
}

/* Whether the box is in its EZ-USB bootloader (Rane's asked its kernel extension). Always 0:
   reporting 1 would start the control panel's automatic firmware update, which is deliberately not
   implemented here. The return code is what Rane's control panel uses to tell whether the box is
   connected: SL3_ERR_IO without one. */
EXPORT int sl3_is_C0_device(void *h, int *c0) {
    if (!handle_ok(h) || !c0) return RET(SL3_ERR_BAD_ARG);
    if (!box_connected()) return RET(SL3_ERR_IO);
    *c0 = 0;
    return RET(SL3_OK);
}

/* The box's status byte (0x0a, reply [5]). */
EXPORT int sl3_get_status(void *h, uint8_t *status) {
    if (!handle_ok(h) || !status) return RET(SL3_ERR_BAD_ARG);
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_STATUS, NULL, 0, r);
    if (e) return RET(e);
    *status = r[5];
    return RET(SL3_OK);
}

/* Inside Serato DJ Pro, ask the driver for the decks as Serato left them, before Serato reads them from the box: Serato
   counts on the box having kept them, and this driver puts them on thru in between (g_decks_set in plugin/SL3Device.m).
   By the app's identifier, as Rane's control panel reads the same bytes, and opening a control panel must not take the
   turntables off thru. With a driver that doesn't know the property, nothing happens. */
static void ask_for_decks(void) {
    CFStringRef app = CFBundleGetIdentifier(CFBundleGetMainBundle());
    if (!app || !CFEqual(app, CFSTR("com.serato.seratodj"))) return;
    AudioObjectID dev = ready_hal_device();   /* as the question that follows does: the box may just have been plugged in */
    if (dev == kAudioObjectUnknown) return;
    int one = 1;
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &one);
    if (!n) return;   /* this runs inside Serato: nothing to hand on, and nothing to release */
    AudioObjectPropertyAddress a = { kSL3PropAppDecks, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    OSStatus st = AudioObjectSetPropertyData(dev, &a, 0, NULL, sizeof n, &n);
    TRACE(" -> %d", (int)st);
    CFRelease(n);
}

/* The 22-byte audio control block (0x32): bytes offset..offset+len-1 of it. See docs/SL3-COMMANDS.md
   for what the bytes are; Serato reads a deck's output source (8 aux, 14 left, 20 right). */
EXPORT int sl3_get_audio_controls(void *h, int offset, uint8_t *buf, int len) {
    if (!handle_ok(h) || !buf || len <= 0 || offset < 0 || offset > SL3_CONTROLS_LEN - 1 || offset + len > SL3_CONTROLS_LEN)
        return RET(SL3_ERR_BAD_ARG);
    /* Serato reads each deck's output source, one byte at 8, 14 or 20: its decks come back first. */
    for (int d = 0; d < SL3_NDECKS; d++) {
        int at = SL3_CTL_SOURCE_AT(d);
        if (offset <= at && at < offset + len) { ask_for_decks(); break; }
    }
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_GET_CONTROLS, NULL, 0, r);
    if (e) return RET(e);
    memcpy(buf, r + 5 + offset, (size_t)len);
    TRACE(": [%d..%d] %{public}.*P", offset, offset + len - 1, len, buf);
    return RET(SL3_OK);
}

/* Write bytes offset..offset+len-1 of the control block (0x33: offset, count, values, zero-padded to
   a full report, as Rane's). Serato sets a deck's output source this way: 1 = USB audio, 0 = thru. */
EXPORT int sl3_set_audio_controls(void *h, int offset, const uint8_t *buf, int len) {
    if (!handle_ok(h) || !buf || len <= 0 || offset < 0 || offset > SL3_CONTROLS_LEN - 1 || offset + len > SL3_CONTROLS_LEN)
        return RET(SL3_ERR_BAD_ARG);
    TRACE(": [%d..%d] %{public}.*P", offset, offset + len - 1, len, buf);
    uint8_t args[HID_MAX_ARGS] = {0};
    args[0] = (uint8_t)offset;
    args[1] = (uint8_t)len;
    memcpy(args + 2, buf, (size_t)len);
    uint8_t r[HID_REPORT_LEN];
    return RET(hid_command(SL3_CMD_SET_CONTROLS, args, sizeof args, r));
}

/* Parameter 0 is the sample rate: read from the box (0x30, [5..6] big-endian). */
EXPORT int sl3_get_parameter(void *h, int id, int *value) {
    if (!handle_ok(h) || !value) return RET(SL3_ERR_BAD_ARG);
    if (id != 0) return RET(SL3_ERR_PARAM);
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_GET_RATE, NULL, 0, r);
    if (e) return RET(e);
    *value = (r[5] << 8) | r[6];
    return RET(SL3_OK);
}

/* Set parameter 0, the sample rate, through CoreAudio: the HAL plug-in then changes the HAL's rate
   and the box's together (a rate set only on the box would leave the HAL rendering at the old
   one). Rane's asked its kernel extension, which did the same. */
EXPORT int sl3_set_parameter(void *h, int id, int value) {
    if (!handle_ok(h)) return RET(SL3_ERR_BAD_ARG);
    if (id != 0) return RET(SL3_ERR_PARAM);
    if (value != 44100 && value != 48000) return RET(SL3_ERR_BAD_ARG);
    AudioObjectID dev = find_hal_device();
    if (dev == kAudioObjectUnknown) return RET(SL3_ERR_IO);
    AudioObjectPropertyAddress a = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    Float64 fsr = (Float64)value;
    return RET(AudioObjectSetPropertyData(dev, &a, 0, NULL, sizeof(Float64), &fsr) == noErr ? SL3_OK : SL3_ERR_IO);
}

/* The latency slider in Rane's "SL 3 Audio Control Panel" (kept at 4 ms by Rane's Sl3SettingsService).
   Rane's kernel extension used it as the USB buffer size; the HAL plug-in's playback latency is fixed
   (it does not depend on a buffer size), so a value is validated (1-50 ms) and kept, and reading it
   back gives the plug-in's real output latency plus safety offset, rounded up.
   Serato DJ Pro 2.5.5 doesn't call these: its own "USB buffer size" sets the CoreAudio IO buffer size
   (kAudioDevicePropertyBufferFrameSize), which the HAL owns, and tells neither Sl3Api nor the box. */
EXPORT int sl3_set_buffer_millisecs(void *h, int ms) {
    if (!h || ms < 1 || ms > 50 || !handle_ok(h)) return RET(SL3_ERR_BAD_ARG);
    if (!box_connected()) return RET(SL3_ERR_IO);
    g_buffer_ms = ms;
    return RET(SL3_OK);
}
EXPORT int sl3_get_buffer_millisecs(void *h, int *ms) {
    if (!h || !ms || !handle_ok(h)) return RET(SL3_ERR_BAD_ARG);
    /* Needs the driver's device. */
    AudioObjectID dev = find_hal_device();
    if (dev == kAudioObjectUnknown || !box_connected()) return RET(SL3_ERR_IO);
    /* Read the output latency and safety offset (in frames). */
    UInt32 lat = 0, safety = 0, sz = sizeof(UInt32);
    Float64 sr = 0;
    AudioObjectPropertyAddress la = { kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain };
    AudioObjectPropertyAddress sa = { kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain };
    AudioObjectPropertyAddress ra = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    AudioObjectGetPropertyData(dev, &la, 0, NULL, &sz, &lat);
    sz = sizeof(UInt32);
    AudioObjectGetPropertyData(dev, &sa, 0, NULL, &sz, &safety);
    /* Convert the frames to ms, rounded up; without a usable rate, give back the stored value. */
    sz = sizeof(Float64);
    if (AudioObjectGetPropertyData(dev, &ra, 0, NULL, &sz, &sr) != noErr || sr <= 0) { *ms = g_buffer_ms; return RET(SL3_OK); }
    *ms = (int)ceil((double)(lat + safety) * 1000.0 / sr);
    return RET(SL3_OK);
}

/* {status, 0}: 1 while the box is connected, as Rane's (which reads its own connection flag; the
   return is 0 either way). Serato DJ Pro 2.5.5 takes status as its "connected?". */
EXPORT int sl3_get_usb_port_status(void *h, sl3_usb_port_status_t *s) {
    if (!handle_ok(h) || !s) return RET(SL3_ERR_BAD_ARG);
    s->status = box_connected() ? 1 : 0;
    s->reserved = 0;
    return RET(SL3_OK);
}

/* The challenge Serato uses to check it is talking to genuine Rane hardware: send the 8-byte
   challenge with 0x37 and return the box's 8-byte answer. */
EXPORT int sl3_driver_timer(void *h, const uint8_t *in, int inlen, uint8_t *out, int outlen) {
    TRACE(": challenge %{public}.*P (%d bytes, answer buffer %d)", in && inlen > 0 && inlen <= HID_MAX_ARGS ? inlen : 0, in, inlen, outlen);
    if (!handle_ok(h) || !in || !out || inlen != 8 || outlen != 8) return RET(SL3_ERR_BAD_ARG);
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_CHALLENGE, in, 8, r);
    if (e) return RET(e);
    memcpy(out, r + 5, 8);
    TRACE(": answer %{public}.*P", 8, out);
    return RET(SL3_OK);
}

/* The box's overload state (0x35, reply [5..10]). */
EXPORT int sl3_get_overload_status(void *h, sl3_overload_status_data *o) {
    if (!handle_ok(h) || !o) return RET(SL3_ERR_BAD_ARG);
    uint8_t r[HID_REPORT_LEN];
    int e = hid_command(SL3_CMD_GET_OVERLOAD, NULL, 0, r);
    if (e) return RET(e);
    memcpy(o->b, r + 5, sizeof o->b);
    return RET(SL3_OK);
}

/* Callbacks, per handle (SET_CALLBACK): setting one replaces the handle's previous one; NULL clears it. */
EXPORT int sl3_set_overload_callback(void *h, void *cb)        { return RET(SET_CALLBACK(h, overload, (overload_cb_t)cb)); }
EXPORT int sl3_set_phonoswitch_callback(void *h, void *cb)     { return RET(SET_CALLBACK(h, phono, (phono_cb_t)cb)); }
EXPORT int sl3_set_thrustate_callback(void *h, void *cb)       { return RET(SET_CALLBACK(h, thru, (thru_cb_t)cb)); }
EXPORT int sl3_set_usb_port_status_callback(void *h, void *cb) { return RET(SET_CALLBACK(h, port, (port_cb_t)cb)); }

/* Firmware update and re-enumeration (Rane's sends 0x1a, which re-enumerates the box under another
   product ID) are deliberately not implemented: a client must never trigger them by accident. The
   update reports failure, so a caller doesn't take its firmware as updated. */
EXPORT int sl3_set_update_firmware(void *h, const uint8_t *image, uint32_t len, void *cb) {
    return RET(handle_ok(h) ? SL3_ERR_IO : SL3_ERR_BAD_ARG);
}
EXPORT int sl3_set_update_firmware_from_embedded(void *h, void *cb) {
    return RET(handle_ok(h) ? SL3_ERR_IO : SL3_ERR_BAD_ARG);
}
EXPORT int sl3_set_alt_product_id(void *h) {
    return RET(handle_ok(h) ? SL3_OK : SL3_ERR_BAD_ARG);
}

/* C++ entry points Rane's framework also exports */
EXPORT void *_Z8RaneOpenv(void)                 { return sl3_open_handle(-1); }
EXPORT void *_Z15RaneOpenPrivatei(int ms)       { return sl3_open_handle(ms); }
EXPORT void *_Z16sl3_open_privatei(int ms)      { return sl3_open_handle(ms); }
/* sl3_open_private's buffer size from the first open (-1 if it was sl3_open). */
EXPORT int _Z32sl3_get_last_buffer_millisecondsv(void) {
    pthread_mutex_lock(&g_state_lock);
    int ms = g_initial_buffer_ms;
    pthread_mutex_unlock(&g_state_lock);
    return ms;
}
EXPORT int _Z33sl3_private_last_connection_errorv(void) { return 0; }
