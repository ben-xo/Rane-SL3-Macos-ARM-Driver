/*
 * test-panel-commands.m — each of sl3panel's commands: what it prints, its exit status and what it sends the box
 * (make paneltest). It builds the panel's own source with CoreAudio's calls and the box replaced: no box, no CoreAudio.
 */
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/IOKitLib.h>
#include <math.h>
#include "SL3Passthrough.h"
#include "SL3Status.h"

/* The stand-in driver and its box. */
static bool b_usb, b_driver, b_answers, b_takes_rate, b_takes_sens, b_streaming, b_leaves;
static double b_rate;
static uint8_t b_c[SL3_CONTROLS_LEN];       /* its control bytes */
static uint8_t b_sent[16][2];               /* each control byte written: which, and the value */
static int b_nsent, b_safety, b_reads;
static uint8_t b_ext_power, b_fw_min;       /* the driver's status: its power supply (2 in, 1 out, 0 not known), firmware 2.<n> */
static OSStatus t_get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *sz, void *d) {
    (void)o; (void)qs; (void)q; (void)sz;
    switch (a->mSelector) {
        case kAudioHardwarePropertyTranslateUIDToDevice: *(AudioObjectID *)d = b_driver ? 7 : 0; return 0;
        case kAudioDevicePropertyNominalSampleRate: *(Float64 *)d = b_rate; return 0;
        case kAudioDevicePropertyStreams: *(AudioObjectID *)d = 8; return 0;
        case kAudioDevicePropertyLatency:   /* the stream's (8) has the same code */
            *(UInt32 *)d = o == 8 ? 24 : a->mScope == kAudioObjectPropertyScopeOutput ? 48 : 24; return 0;
        case kAudioDevicePropertySafetyOffset: *(UInt32 *)d = 72; return 0;
        case 'sl3i': *(CFNumberRef *)d = CFNumberCreate(NULL, kCFNumberIntType, &b_safety); return 0;
        case 'sl3q':
            if (b_leaves && ++b_reads > 5) b_driver = false;      /* the box goes while it is watched */
            *(CFDataRef *)d = CFDataCreate(NULL, NULL, 0); return 0;
        case 'sl3s': {
            SL3StatusPacket s = { .connected = 1, .streaming = b_streaming, .sample_rate = (uint32_t)b_rate, .version_maj = 2, .version_min = b_fw_min,
                                  .usb_link = 2, .in_safety_us = (uint32_t)b_safety, .early_read = 1, .hub_depth = 1,
                                  .ext_power = b_ext_power };
            *(CFDataRef *)d = CFDataCreate(NULL, (const UInt8 *)&s, sizeof s); return 0;
        }
    }
    return -1;
}
static OSStatus t_set(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 sz, const void *d) {
    (void)o; (void)qs; (void)q; (void)sz;
    if (a->mSelector == kAudioDevicePropertyNominalSampleRate) { if (b_takes_rate) b_rate = *(const Float64 *)d; return 0; }
    if (a->mSelector == 'sl3i') {
        if (b_streaming) return -2;
        CFNumberGetValue(*(const CFNumberRef *)d, kCFNumberIntType, &b_safety); return 0;
    }
    return -1;
}
/* The box, as SL3Passthrough's calls give it: only reads, and the bytes a command may write. */
static bool t_command(AudioObjectID dev, uint8_t req[SL3_REPORT], uint8_t reply[SL3_REPORT]) {
    (void)dev;
    if (req[0] != 0x35) { printf("FAIL  sent the box command 0x%02x\n", req[0]); exit(1); }
    memset(reply, 0, SL3_REPORT);
    return b_answers;
}
static bool t_controls(AudioObjectID dev, uint8_t out[SL3_CONTROLS_LEN]) { (void)dev; memcpy(out, b_c, sizeof b_c); return b_answers; }
static bool t_write(AudioObjectID dev, uint8_t first, uint8_t count, const uint8_t *v) {
    (void)dev;
    bool source = first == 8 || first == 14 || first == 20, sens = first == 3 || first == 9 || first == 15;
    if (count != 1 || !((source && v[0] <= 1) || (sens && v[0] <= 15))) { printf("FAIL  wrote %d control bytes from %d\n", count, first); exit(1); }
    if (!b_answers) return false;
    b_sent[b_nsent & 15][0] = first; b_sent[b_nsent++ & 15][1] = v[0];
    if (source || b_takes_sens) b_c[first] = v[0];
    return true;
}
static bool t_rate(AudioObjectID dev, unsigned *hz) { (void)dev; *hz = (unsigned)b_rate; return b_answers; }
static bool t_version(AudioObjectID dev, uint8_t *maj, uint8_t *min) { (void)dev; *maj = 2; *min = 50; return b_answers; }
static AudioObjectID t_find(void) { return b_driver ? 7 : kAudioObjectUnknown; }
static io_service_t t_match(mach_port_t p, CFDictionaryRef m) { (void)p; CFRelease(m); return b_usb ? 1 : 0; }
static kern_return_t t_release(io_object_t o) { (void)o; return 0; }
#define AudioObjectGetPropertyData t_get
#define AudioObjectSetPropertyData t_set
#define IOServiceGetMatchingService t_match
#define IOObjectRelease t_release
#define sl3h_command t_command
#define sl3h_get_controls t_controls
#define sl3h_set_controls t_write
#define sl3h_get_rate t_rate
#define sl3h_version t_version
#define sl3h_find_device t_find
#define main panel_main
#include "sl3panel.m"
#undef main

static int bad, cases;
/* Run a command line; its exit status, and everything it printed to either output holding `want`. */
static void check(const char *line, int rc, const char *want) {
    char words[128]; const char *argv[8] = { "sl3panel" }; int argc = 1;
    snprintf(words, sizeof words, "%s", line);
    for (char *w = strtok(words, " "); w && argc < 8; w = strtok(NULL, " ")) argv[argc++] = w;
    fflush(stdout); fflush(stderr);
    char path[] = "/tmp/test-panel-commands.XXXXXX"; int f = mkstemp(path), out = dup(1), err = dup(2);
    unlink(path); dup2(f, 1); dup2(f, 2);
    int got = panel_main(argc, argv);
    fflush(stdout); fflush(stderr); dup2(out, 1); dup2(err, 2); close(out); close(err);
    static char all[8192]; ssize_t n = pread(f, all, sizeof all - 1, 0); close(f); all[n > 0 ? n : 0] = 0;
    cases++;
    if (got != rc || !strstr(all, want)) { bad++; printf("FAIL  sl3panel %s: exit %d, wanted %d and \"%s\" in:\n%s", line, got, rc, want, all); }
}
static void sent(const char *what, int n, uint8_t byte, uint8_t value) {
    cases++;
    if (b_nsent != n || (n && (b_sent[n - 1][0] != byte || b_sent[n - 1][1] != value))) { bad++; printf("FAIL  %s: %d written, the last %d = %d\n", what, b_nsent, n ? b_sent[n - 1][0] : 0, n ? b_sent[n - 1][1] : 0); }
    b_nsent = 0;
}
static void box(void) {
    b_usb = b_driver = b_answers = b_takes_rate = b_takes_sens = true; b_streaming = b_leaves = false;
    b_rate = 48000; b_safety = 1500; b_nsent = b_reads = 0; b_ext_power = 1; b_fw_min = 50;
    memset(b_c, 0, sizeof b_c); b_c[3] = b_c[9] = b_c[15] = 5;   /* 5 mV, every deck on thru, no power supply */
}

int main(void) {
    /* Wrong usage, with no box: 2, and no box is looked for. */
    b_usb = false;
    const char *wrongs[] = { "bogus", "rate 96000", "rate 48000x", "sr up", "usb middle", "thru 1", "watch x", "watch 0", "stream -1", "stream 5 up",
                             "safety 0.2", "safety 21", "status now", "usb left right", "rate 48000 44100", "stream 5 left right", "--version x",
                             "sens middle", "sens left 2", "sens left 10.5", "sens left 5.2", "sens left 5 5", "sens 5" };
    for (size_t i = 0; i < sizeof wrongs / sizeof *wrongs; i++) check(wrongs[i], 2, "lists the commands");
    check("--help", 0, "Usage: sl3panel [command]"); check("--version", 0, "sl3panel "); check("-v", 0, "sl3panel ");
    /* No box, then no driver. */
    const char *all[] = { "", "status", "rate", "sr 48000", "usb", "thru left", "watch 1", "stream 1", "safety", "sens", "sens left 5" };
    for (size_t i = 0; i < sizeof all / sizeof *all; i++) check(all[i], 1, "No SL 3 connected");
    box(); b_driver = false; check("status", 1, "driver is not loaded");
    /* The status: the supply as the driver keeps it, whatever the box's own byte says; the firmware flagged if older than
       2.50. */
    box(); check("", 0, "  Ext. Power    : no\n"); check("status", 0, "  Box Rate      : 48000 Hz");
    check("status", 0, "  Latency       : output 3.0 ms, input 2.5 ms");
    b_c[21] = 1; check("status", 0, "  Ext. Power    : no\n");
    b_ext_power = 2; check("status", 0, "  Ext. Power    : yes\n");
    b_ext_power = 0; check("status", 0, "  Ext. Power    : not known\n");
    check("status", 0, "  Firmware Ver  : 2.50\n");
    b_fw_min = 31; check("status", 0, "  Firmware Ver  : 2.31 (older than 2.50, Rane's last for the SL 3: Update-Firmware.command or the SL 3 Control Panel updates it)\n");
    /* The rate. */
    box(); check("rate", 0, "Sample rate: 48000 Hz"); check("rate 44100", 0, "Sample rate: 44100 Hz"); check("sr 48000", 0, "Sample rate: 48000 Hz");
    b_takes_rate = false; check("rate 44100", 1, "wasn't changed: it is 48000 Hz");
    /* Thru, one deck or all three. */
    box(); check("usb", 0, "USB audio on all three decks"); sent("usb", 3, 20, 1);
    check("thru", 0, "Analogue thru on all three decks"); sent("thru", 3, 20, 0);
    check("usb aux", 0, "USB audio on Aux"); sent("usb aux", 1, 8, 1);
    check("usb RIGHT", 0, "USB audio on the Right Deck"); sent("usb right", 1, 20, 1);
    check("thru left", 0, "Analogue thru on the Left Deck"); sent("thru left", 1, 14, 0);
    b_answers = false; check("usb left", 1, "didn't answer: the Left Deck may not have changed");
    /* The phono sensitivity: shown, set, and a box that doesn't take it or doesn't answer. */
    box(); b_c[9] = 7; check("sens left", 0, "Phono sensitivity: 6.0 mV on the Left Deck\n"); sent("sens left, shown", 0, 0, 0);
    check("sens", 0, "Phono sensitivity: 5.0 mV on Aux\nPhono sensitivity: 6.0 mV on the Left Deck\nPhono sensitivity: 5.0 mV on the Right Deck\n");
    check("sens aux 2.5", 0, "Phono sensitivity: 2.5 mV on Aux\n"); sent("sens aux 2.5", 1, 3, 0);
    check("sens right 10", 0, "Phono sensitivity: 10.0 mV on the Right Deck\n"); sent("sens right 10", 1, 15, 15);
    b_takes_sens = false; check("sens left 4.5", 1, "wasn't changed: it is 6.0 mV on the Left Deck");
    b_answers = false; check("sens left 4.5", 1, "didn't answer"); check("sens", 1, "didn't answer");
    /* Watch: the state, and a box that goes. Its reports are in test-panel-watch.m. */
    box(); b_c[21] = 1; check("watch 0.1", 0, "power supply in  switches: AUX LINE");
    box(); b_leaves = true; check("watch 5", 3, "the SL 3 went away");
    /* The input safety offset. */
    box(); check("safety", 0, "1.5 ms"); check("safety 2", 0, "setting: 2 ms"); b_streaming = true; check("safety 3", 1, "Refused");
    if (bad) { printf("test-panel-commands: FAIL (%d of %d)\n", bad, cases); return 1; }
    printf("test-panel-commands: PASS (%d checks)\n", cases);
    return 0;
}
