// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * sl3panel.m — Rane SL 3 status and control from the command line
 *
 * Works while CoreAudio / Serato is streaming: everything goes through the SL3Device HAL plug-in
 * ('sl3s' status, 'sl3h' commands, 'sl3q' the box's reports, 'sl3i' input safety offset), which holds the box.
 *
 * Its commands and exit statuses are HELP, below: the same set in the SL 2's and SL 4's panels, but for what a box
 * has. What was typed is checked before anything looks for a box, so wrong usage is 2 with or without one.
 */
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOKit/usb/IOUSBHostFamilyDefinitions.h>
#import "SL3Passthrough.h"
#include <sys/time.h>
#include <math.h>
#include <signal.h>
#include <stdatomic.h>
#include <unistd.h>

#ifndef SL3_VERSION
#error "SL3_VERSION is set by the Makefile, from VERSION"
#endif

/* The control block: a block of six per deck, Aux, Left, Right (docs/SL3-COMMANDS.md). */
#define CTL_LINE_PHONO(d)   (d)                    /* 0-2 */
#define CTL_SENSITIVITY(d)  (3 + 6 * (d))          /* 3, 9, 15 */
#define CTL_SOURCE(d)       (3 + 6 * (d) + 5)      /* 8, 14, 20: 1 = USB, 0 = thru */
#define CTL_EXT_POWER       21

/* The box's own reports, and the driver's, as 'sl3q' gives them (docs/SL3-COMMANDS.md, "Unsolicited reports"). */
#define REPORT_OVERLOAD     0x34   /* [5..10] six overload flags */
#define REPORT_LINE_PHONO   0x38   /* [5..7] control bytes 0-2 (1 = PHONO) */
#define REPORT_OUTPUTS      0x39   /* [5..8] control bytes 8, 14, 20 (1 = USB audio, 0 = thru) and 21 */
#define EVT_RATE            0x4F   /* [5..7] the driver's own: the new rate, big-endian */
#define CMD_GET_OVERLOAD    0x35   /* reply [5..10] the six overload flags */
static const char *const kDeckNames[3] = { "aux", "left", "right" };
static const char *const kDeckLabels[3] = { "Aux       ", "Left Deck ", "Right Deck" };

#include "RaneStatus.h"   /* the driver's status packet ('sl3s') */
#include "SL3Models.h"    /* the box's IDs, its device's UID, the driver's properties, Rane's last firmware */

static const char HELP[] =
    "sl3panel: the Rane SL 3's status and controls. It works while Serato or any other app is using the box.\n"
    "\n"
    "Usage: sl3panel [command]\n"
    "\n"
    "  status                    Show the SL 3's and the driver's state. Also what you get with no command.\n"
    "  rate [44100|48000]        Show the sample rate, or set it. \"sr\" is the same.\n"
    "  usb [aux|left|right]      Play the computer through a deck's output (USB audio). All three decks if none is given.\n"
    "  thru [aux|left|right]     Play a deck's input straight through its output (analogue thru). All three if none is given.\n"
    "  sens [aux|left|right] [mV]\n"
    "                            Show a deck's phono sensitivity, or set it: 2.5 to 10 mV, in steps of 0.5. The SL 3\n"
    "                            remembers it. Shows all three decks if none is given.\n"
    "  watch [seconds]           Show what the SL 3 reports as it happens: thru, the LINE/PHONO switches, overload, the\n"
    "                            power supply, the sample rate. 60 seconds if none are given.\n"
    "  stream [seconds] [aux|left|right]\n"
    "                            Play silence, or a quiet tone on one deck, and show each deck's input level every\n"
    "                            second. 10 seconds if none are given.\n"
    "  safety [ms]               Show the input safety offset, or set it: 0.5 to 20 ms, while nothing is playing.\n"
    "  --version                 Show this tool's version.\n"
    "  --help                    Show this.\n"
    "\n"
    "Exit status: 0 it worked; 1 no SL 3, no driver, or the SL 3 didn't do it; 2 wrong usage; 3 the SL 3 went away,\n"
    "or its sample rate changed during \"stream\".\n";
/* What was typed wasn't a command: what is wrong with it, ending in the word at fault, in a line. */
static int wrong(const char *what, const char *arg) {
    fprintf(stderr, "sl3panel: %s \"%s\". \"sl3panel --help\" lists the commands.\n", what, arg);
    return 2;
}
/* A number, the whole argument, above 0 and at most max; 0 if it isn't one. */
static double number(const char *arg, double max) {
    char *end;
    double v = strtod(arg, &end);
    return end != arg && *end == 0 && v > 0 && v <= max ? v : 0;
}

/* An SL 3 is in the USB registry. The driver only lists its device while a box is attached, so this
   tells "no box" from "driver not loaded". */
static bool sl3_on_usb(void) {
    CFMutableDictionaryRef m = IOServiceMatching(kIOUSBHostDeviceClassName);   /* the entry the driver opens (find_box_service) */
    if (!m) return false;
    int v = SL3_VID, p = SL3_PID;
    CFNumberRef vn = CFNumberCreate(NULL, kCFNumberIntType, &v);
    CFNumberRef pn = CFNumberCreate(NULL, kCFNumberIntType, &p);
    CFDictionarySetValue(m, CFSTR(kUSBVendorID), vn);
    CFDictionarySetValue(m, CFSTR(kUSBProductID), pn);
    CFRelease(vn); CFRelease(pn);
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, m);
    if (!svc) return false;
    IOObjectRelease(svc);
    return true;
}

static int deck_index(const char *name) {
    for (int d = 0; d < 3; d++) if (strcasecmp(name, kDeckNames[d]) == 0) return d;
    return -1;
}

static UInt32 u32(AudioObjectID o, AudioObjectPropertySelector what, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress a = { what, scope, kAudioObjectPropertyElementMain };
    UInt32 v = 0, sz = sizeof v;
    return AudioObjectGetPropertyData(o, &a, 0, NULL, &sz, &v) == noErr ? v : 0;
}
/* The latency the driver reports in one direction, in frames: the device's, its safety offset and the stream's. An app
   adds its own buffer. */
static UInt32 latency(AudioObjectID dev, AudioObjectPropertyScope scope) {
    UInt32 stream = u32(dev, kAudioDevicePropertyStreams, scope);
    return u32(dev, kAudioDevicePropertyLatency, scope) + u32(dev, kAudioDevicePropertySafetyOffset, scope) +
           (stream ? u32(stream, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal) : 0);
}

/* Red on a terminal, for what needs seeing to. */
static const char *warn_on(void)  { return isatty(STDOUT_FILENO) ? "\033[31m" : ""; }
static const char *warn_off(void) { return isatty(STDOUT_FILENO) ? "\033[0m" : ""; }

/* A line of the status: how often something happened, and when it last did (seconds since 1970). */
static void print_times(const char *what, uint64_t n, uint64_t last) {
    char at[16];
    time_t t = (time_t)last;
    strftime(at, sizeof at, "%H:%M:%S", localtime(&t));
    if (n) printf("  %-14s: %llu time%s, last at %s\n", what, n, n == 1 ? "" : "s", at);
    else printf("  %-14s: none\n", what);
}

/* The status, printed; false if the driver doesn't give one. */
static bool print_status(AudioObjectID dev) {
    /* Read the driver's status ('sl3s'). */
    AudioObjectPropertyAddress a = { kSL3PropStatus, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFDataRef d = NULL;
    UInt32 sz = sizeof(d);
    if (AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &d) != noErr || !d) {
        printf("Error: Could not read SL 3 status from CoreAudio HAL.\n");
        return false;
    }
    RaneStatusPacket s;
    memset(&s, 0, sizeof s);
    CFIndex n = CFDataGetLength(d);
    memcpy(&s, CFDataGetBytePtr(d), (size_t)(n < (CFIndex)sizeof s ? n : (CFIndex)sizeof s));
    CFRelease(d);

    /* Print it; a box with no firmware running has no other status to show. */
    printf("==================================================\n");
    printf("  Rane SL 3 — Hardware & CoreAudio Status\n");
    printf("==================================================\n");
    printf("  USB Connected : %s\n", s.connected ? "YES" : "NO");
    printf("  Driver Build  : %s\n", s.debug_build ? "DEBUG" : "release");
    if (s.boot_mode) {
        printf("  Firmware      : NOT RUNNING — the box needs its firmware restored\n");
        printf("==================================================\n");
        return true;
    }
    printf("  Streaming I/O : %s\n", s.streaming ? "ACTIVE" : "IDLE");
    printf("  Sample Rate   : %u Hz\n", s.sample_rate);
    /* The box's own rate (0x30), which can differ from the driver's if the box has reset it. */
    unsigned box_hz = 0;
    if (s.connected && sl3h_get_rate(dev, &box_hz)) printf("  Box Rate      : %u Hz\n", box_hz);
    /* The firmware, flagged if it is older than 2.50, Rane's last for the SL 3: the update is where it should go. */
    bool known = s.version_maj || s.version_min;
    bool old = known && (s.version_maj < SL3_FW_LATEST_MAJ ||
                         (s.version_maj == SL3_FW_LATEST_MAJ && s.version_min < SL3_FW_LATEST_MIN));
    if (!known)   printf("  Firmware Ver  : not known\n");
    else if (old) printf("  Firmware Ver  : %s%u.%02u (older than %d.%02d, Rane's last for the SL 3: Update-Firmware.command or the SL 3 "
                         "Control Panel updates it)%s\n", warn_on(), s.version_maj, s.version_min, SL3_FW_LATEST_MAJ,
                         SL3_FW_LATEST_MIN, warn_off());
    else          printf("  Firmware Ver  : %u.%02u\n", s.version_maj, s.version_min);
    printf("  USB Link      : %s\n", s.usb_link == 2 ? "high speed" : s.usb_link == 1 ? "FULL SPEED (no audio: use a USB 2.0 port)" : "?");
    /* The USB serial string, which is the same on every SL 3 (the box has no per-unit serial). */
    printf("  Serial Number : %s\n", s.serial[0] ? (const char *)s.serial : "N/A");
    /* Whether its power supply is plugged in, as the driver keeps it; and the box's control block, for the phono
       sensitivities, which are only there. */
    printf("  Ext. Power    : %s\n", s.ext_power == 2 ? "yes" : s.ext_power == 1 ? "no" : "not known");
    uint8_t c[SL3_CONTROLS_LEN];
    bool have_c = s.connected && sl3h_get_controls(dev, c);
    for (int k = 0; k < 3; k++) {
        printf("  %s: %s  |  Mode: %-11s", kDeckLabels[k], s.phono[k] ? "PHONO" : "LINE ", s.thru[k] ? "ANALOG THRU" : "USB AUDIO");
        if (have_c) printf("  |  Phono sens: %.1f mV", 2.5 + 0.5 * c[CTL_SENSITIVITY(k)]);
        printf("\n");
    }
    printf("  Overload      : %u %u %u %u %u %u\n", s.overload[0], s.overload[1], s.overload[2], s.overload[3], s.overload[4], s.overload[5]);
    printf("  Captured Frms : %llu\n", s.cap_frames);
    printf("  Playback Frms : %llu\n", s.play_frames);
    if (s.sample_rate)
        printf("  Latency       : output %.1f ms, input %.1f ms (as the driver reports it)\n",
               latency(dev, kAudioObjectPropertyScopeOutput) * 1000.0 / s.sample_rate,
               latency(dev, kAudioObjectPropertyScopeInput) * 1000.0 / s.sample_rate);
    if (s.in_safety_us) {
        /* The offset, and whether it is the driver's own for this USB controller or a setting (one kept from an older
           version, say); where only finished packets can be read early, whether it allows for that. */
        if (s.in_safety_auto_us && s.in_safety_us != s.in_safety_auto_us)
            printf("  Input Safety  : %g ms (a setting; the driver's own here: %g ms)\n", s.in_safety_us / 1000.0, s.in_safety_auto_us / 1000.0);
        else printf("  Input Safety  : %g ms\n", s.in_safety_us / 1000.0);
        bool short_ = s.in_safety_auto_us && s.in_safety_us < s.in_safety_auto_us;
        char finished[112];
        snprintf(finished, sizeof finished, short_ ? "finished packets only, on this Mac's USB (use an input safety offset of %g ms)"
                                           : "finished packets only, on this Mac's USB (the input safety offset allows for it)", s.in_safety_auto_us / 1000.0);
        printf("  Early Read    : %s\n", s.early_read == 1 ? "working" : s.early_read == 2 ? "NOT WORKING (use an input safety offset of 8 ms)" :
               s.early_read == 3 ? finished : "not judged yet");
        printf("  Input Late    : %llu\n", s.in_late);
        print_times("Input Missed", s.in_lost, s.in_lost_at);
        print_times("Input Damaged", s.in_damaged, s.in_damaged_at);
        printf("  USB Hubs      : %u%s\n", s.hub_depth, s.hub_depth ? "" : " (connected directly)");
    }
    printf("==================================================\n");
    return true;
}

/* This process's reports queued by the driver since its last read ('sl3q'), or NULL. The first read
   registers this process and returns nothing: its queue starts then. */
static CFDataRef read_reports(AudioObjectID dev) {
    AudioObjectPropertyAddress a = { kSL3PropUnsolQueue, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFDataRef d = NULL;
    UInt32 sz = sizeof d;
    if (AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &d) != noErr) return NULL;
    return d;
}

/* What the box last said of its switches (1 = PHONO), its outputs (1 = USB audio) and its external-power input, to
   show what changed. -1: not known. */
static struct { int phono[3], usb[3], power; } g_seen;

static const char *const kPrinted[3] = { "AUX", "LEFT", "RIGHT" };   /* as on the box's switches and sockets */

/* "now", and " (was before)" if it was something else; *seen becomes v. */
static void say_change(int *seen, int v, const char *off, const char *on) {
    printf("%s", v ? on : off);
    if (*seen >= 0 && *seen != v) printf(" (was %s)", *seen ? on : off);
    *seen = v;
}
static void say_power(int v) { printf("power supply "); say_change(&g_seen.power, v, "out", "in"); printf("  "); }
static void say_switches(const uint8_t *b) {
    printf("switches: ");
    for (int k = 0; k < 3; k++) { printf("%s ", kPrinted[k]); say_change(&g_seen.phono[k], b[k] != 0, "LINE", "PHONO"); printf(k < 2 ? ", " : "  "); }
}
static void say_outputs(const uint8_t *b) {
    printf("outputs: ");
    for (int k = 0; k < 3; k++) { printf("%s ", kPrinted[k]); say_change(&g_seen.usb[k], b[k] != 0, "thru", "USB audio"); printf(k < 2 ? ", " : "  "); }
}
/* The six flags by number: they are probably the six inputs, channels 1-6, but only 3 has been seen to be one. */
static void say_overload(const uint8_t *b) {
    int on = 0;
    printf("overload: ");
    for (int i = 0; i < 6; i++) if (b[i]) printf("%sflag %d", on++ ? ", " : "", i + 1);
    printf("%s  ", on ? "" : "none");
}

static void print_time(void) {
    struct timeval tv; gettimeofday(&tv, NULL);
    char ts[16]; strftime(ts, sizeof ts, "%H:%M:%S", localtime(&tv.tv_sec));
    printf("%s.%03d  ", ts, (int)(tv.tv_usec / 1000));
}

/* One report, on one line: the time, its bytes, and what it says, with what a thing was before where it changed. */
static void print_report(const uint8_t *b) {
    int len = b[0] == REPORT_OVERLOAD ? 11 : b[0] == REPORT_LINE_PHONO || b[0] == EVT_RATE ? 8 : b[0] == REPORT_OUTPUTS ? 9 : 16;
    char hex[3 * 16 + 1] = ""; int o = 0;
    for (int i = 0; i < len; i++) o += snprintf(hex + o, sizeof hex - (size_t)o, "%02X ", b[i]);
    print_time();
    printf("%-33s ", hex);
    switch (b[0]) {
        case REPORT_OVERLOAD:   say_overload(b + 5); break;
        case REPORT_LINE_PHONO: say_switches(b + 5); break;
        case REPORT_OUTPUTS:    say_power(b[8] != 0); say_outputs(b + 5); break;
        case EVT_RATE:          printf("sample rate changed: %u Hz", (unsigned)b[5] << 16 | (unsigned)b[6] << 8 | b[7]); break;
        default:                printf("%sreport type %02X: NOT A KNOWN SL 3 REPORT%s", warn_on(), b[0], warn_off()); break;
    }
    printf("\n");
    fflush(stdout);
}

/* "watch [seconds]": the box's state, read from it (0x32, the control bytes, and 0x35, the overload flags: neither
   changes anything on it), then every report it sends, as it arrives. 3 if the box goes. The driver passes on report
   types 0x34, 0x38 and 0x39, and its own 0x4F; the box sends no others. */
static int watch(AudioObjectID dev, double secs) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    memset(&g_seen, 0xFF, sizeof g_seen);   /* nothing known: every field -1 */
    CFDataRef first = read_reports(dev);   /* registers this process: its queue starts now */
    if (first) CFRelease(first);
    printf("Watching the SL 3's reports for %.0f s (Ctrl-C to stop). First, its state now:\n", secs);
    uint8_t c[SL3_CONTROLS_LEN], req[SL3_REPORT] = { CMD_GET_OVERLOAD }, reply[SL3_REPORT];
    if (sl3h_get_controls(dev, c)) {
        const uint8_t out[3] = { c[CTL_SOURCE(0)], c[CTL_SOURCE(1)], c[CTL_SOURCE(2)] };
        print_time();
        say_power(c[CTL_EXT_POWER] != 0);
        say_switches(c + CTL_LINE_PHONO(0));
        say_outputs(out);
        if (sl3h_command(dev, req, reply)) say_overload(reply + 5);
        printf("\n");
    } else printf("(the box did not take the request for its state)\n");
    struct timeval t0, t;
    gettimeofday(&t0, NULL);
    int turn = 0;
    for (double elapsed = 0; elapsed < secs; turn++) {
        CFDataRef d = read_reports(dev);
        if (d) {
            const uint8_t *p = CFDataGetBytePtr(d);
            for (CFIndex i = 0; i + SL3_REPORT <= CFDataGetLength(d); i += SL3_REPORT) print_report(p + i);
            CFRelease(d);
        }
        usleep(10000);
        gettimeofday(&t, NULL);
        elapsed = (double)(t.tv_sec - t0.tv_sec) + (t.tv_usec - t0.tv_usec) / 1e6;
        /* The driver takes its device off the list as the box goes, so this one isn't found any more. Looked for every
           0.2 s, and at once if it gives no reports. */
        if ((!d || turn % 20 == 19) && sl3h_find_device() != dev) { printf("Stopped at %.1f s: the SL 3 went away.\n", elapsed); return 3; }
    }
    return 0;
}

/* ---- "stream": a stream through the driver, for a test (the community test kit, docs/COMMUNITY-TESTING.md).
   Plays silence, or a quiet tone (440 Hz at -30 dBFS) on one output pair, and prints each input pair's peak
   once a second, so a cut-short run still shows what it saw (docs/TEST-DESIGN.md, goal 8). It takes the
   device's rate once, at the start: if the rate changes or the box goes away, it stops and says so, exit
   status 3 (goal 11). As the SL 4's sl4panel stream, with the SL 3's three pairs. */
#define STREAM_TONE_HZ     440.0
#define STREAM_TONE_DBFS   (-30.0)
#define STREAM_MAX_CH      16
#define STREAM_PAIRS       3
static _Atomic uint32_t g_peak_bits[STREAM_MAX_CH];   /* each input channel's peak since the last print, as float bits */
static int g_tone_ch = -1;                            /* the tone's first channel (0-based), -1 for silence */
static double g_tone_phase, g_tone_step;
static float g_tone_amp;
static _Atomic int g_stream_change;                   /* 1 the rate changed, 2 the device went away */
static volatile sig_atomic_t g_stream_stop;

/* The higher of a peak and a sample's size; a NaN, once met, stays. */
static float peak_of(float pk, float v) { return isnan(pk) || v <= pk ? pk : v; }

/* A NaN's bits are above every number's, so it stays here too. */
static void stream_note_peak(int ch, float v) {
    uint32_t nb, cur;
    memcpy(&nb, &v, sizeof nb);
    cur = atomic_load_explicit(&g_peak_bits[ch], memory_order_relaxed);
    while (nb > cur && !atomic_compare_exchange_weak_explicit(&g_peak_bits[ch], &cur, nb,
                                                              memory_order_relaxed, memory_order_relaxed)) {}
}

static OSStatus stream_io(AudioObjectID d, const AudioTimeStamp *now, const AudioBufferList *in,
                          const AudioTimeStamp *in_time, AudioBufferList *out, const AudioTimeStamp *out_time,
                          void *ctx) {
    (void)d; (void)now; (void)in_time; (void)out_time; (void)ctx;
    int ch0 = 0;
    for (UInt32 i = 0; in && i < in->mNumberBuffers; i++) {
        const AudioBuffer *b = &in->mBuffers[i];
        UInt32 nc = b->mNumberChannels;
        if (nc && b->mData) {
            UInt32 frames = b->mDataByteSize / (nc * (UInt32)sizeof(float));
            const float *x = b->mData;
            for (UInt32 c = 0; c < nc && ch0 + (int)c < STREAM_MAX_CH; c++) {
                float pk = 0;
                for (UInt32 f = 0; f < frames; f++) pk = peak_of(pk, fabsf(x[f * nc + c]));
                stream_note_peak(ch0 + (int)c, pk);
            }
        }
        ch0 += (int)nc;
    }
    ch0 = 0;
    double phase = g_tone_phase;
    for (UInt32 i = 0; out && i < out->mNumberBuffers; i++) {
        AudioBuffer *b = &out->mBuffers[i];
        UInt32 nc = b->mNumberChannels;
        if (!nc || !b->mData) { ch0 += (int)nc; continue; }
        UInt32 frames = b->mDataByteSize / (nc * (UInt32)sizeof(float));
        float *y = b->mData;
        memset(y, 0, b->mDataByteSize);
        phase = g_tone_phase;
        for (UInt32 f = 0; f < frames; f++) {
            float v = g_tone_amp * (float)sin(phase);
            phase += g_tone_step;
            if (phase > 2 * M_PI) phase -= 2 * M_PI;
            for (int c = g_tone_ch; g_tone_ch >= 0 && c < g_tone_ch + 2; c++)
                if (c >= ch0 && c < ch0 + (int)nc) y[f * nc + (UInt32)(c - ch0)] = v;
        }
        ch0 += (int)nc;
    }
    g_tone_phase = phase;
    return noErr;
}

static OSStatus stream_listen(AudioObjectID d, UInt32 n, const AudioObjectPropertyAddress *a, void *ctx) {
    (void)d; (void)ctx;
    for (UInt32 i = 0; i < n; i++) {
        if (a[i].mSelector == kAudioDevicePropertyNominalSampleRate) atomic_store(&g_stream_change, 1);
        if (a[i].mSelector == kAudioDevicePropertyDeviceIsAlive) atomic_store(&g_stream_change, 2);
    }
    return noErr;
}

static void stream_on_signal(int sig) { (void)sig; g_stream_stop = 1; }

static double stream_rate(AudioObjectID dev) {
    AudioObjectPropertyAddress a = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal,
                                     kAudioObjectPropertyElementMain };
    Float64 hz = 0;
    UInt32 sz = sizeof hz;
    return AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &hz) == noErr ? hz : 0;
}

/* The pair's printed name: AUX (channels 1-2), LEFT (3-4), RIGHT (5-6), as on the box's sockets. */
static const char *pair_name(int pair) {
    return pair >= 0 && pair < STREAM_PAIRS ? kPrinted[pair] : "?";
}

static int stream(AudioObjectID dev, double secs, int pair) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    double hz = stream_rate(dev);
    if (hz <= 0) { printf("Error: could not read the device's sample rate.\n"); return 1; }
    g_tone_ch = pair >= 0 ? pair * 2 : -1;
    g_tone_amp = (float)pow(10.0, STREAM_TONE_DBFS / 20.0);
    g_tone_step = 2 * M_PI * STREAM_TONE_HZ / hz;
    AudioObjectPropertyAddress ar = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal,
                                      kAudioObjectPropertyElementMain };
    AudioObjectPropertyAddress aa = { kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal,
                                      kAudioObjectPropertyElementMain };
    AudioObjectAddPropertyListener(dev, &ar, stream_listen, NULL);
    AudioObjectAddPropertyListener(dev, &aa, stream_listen, NULL);
    AudioDeviceIOProcID proc = NULL;
    OSStatus err = AudioDeviceCreateIOProcID(dev, stream_io, NULL, &proc);
    if (!err) err = AudioDeviceStart(dev, proc);
    if (err) {
        printf("Error: could not start a stream on the SL 3 (error %d, 0x%08x).\n", (int)err, (unsigned)err);
        if (proc) AudioDeviceDestroyIOProcID(dev, proc);
        return 1;
    }
    signal(SIGINT, stream_on_signal);
    signal(SIGTERM, stream_on_signal);
    if (pair >= 0)
        printf("Streaming for %g s at %.0f Hz: a quiet tone (%.0f Hz, %.0f dBFS) on the %s output; each input's peak every second.\n",
               secs, hz, STREAM_TONE_HZ, STREAM_TONE_DBFS, pair_name(pair));
    else
        printf("Streaming silence for %g s at %.0f Hz; each input's peak every second.\n", secs, hz);
    int rc = 0;
    struct timeval t0, t;
    gettimeofday(&t0, NULL);
    for (int tick = 1; ; tick++) {
        double elapsed;
        do {
            usleep(20000);
            gettimeofday(&t, NULL);
            elapsed = (double)(t.tv_sec - t0.tv_sec) + (t.tv_usec - t0.tv_usec) / 1e6;
        } while (elapsed < tick && elapsed < secs && !g_stream_stop && !atomic_load(&g_stream_change));
        int change = atomic_load(&g_stream_change);
        if (change == 1) {
            printf("Stopped at %.1f s: the SL 3's sample rate changed (it was %.0f Hz, now %.0f Hz). Run it again.\n",
                   elapsed, hz, stream_rate(dev));
            rc = 3; break;
        }
        if (change == 2) { printf("Stopped at %.1f s: the SL 3 went away.\n", elapsed); rc = 3; break; }
        char line[256];
        int o = snprintf(line, sizeof line, "%4.0f s  inputs (dBFS):", elapsed);
        for (int p = 0; p < STREAM_PAIRS; p++) {
            float pk = 0;
            for (int c = p * 2; c < p * 2 + 2; c++) {
                uint32_t nb = atomic_exchange(&g_peak_bits[c], 0);
                float v;
                memcpy(&v, &nb, sizeof v);
                pk = peak_of(pk, v);
            }
            if (isnan(pk))      o += snprintf(line + o, sizeof line - o, "  %s NaN", pair_name(p));
            else if (pk <= 0)   o += snprintf(line + o, sizeof line - o, "  %s silent", pair_name(p));
            else                o += snprintf(line + o, sizeof line - o, "  %s %.1f", pair_name(p), 20 * log10(pk));
        }
        printf("%s\n", line);
        if (g_stream_stop) { printf("Stopped at %.1f s (interrupted).\n", elapsed); rc = 130; break; }
        if (elapsed >= secs) break;
    }
    AudioDeviceStop(dev, proc);
    AudioDeviceDestroyIOProcID(dev, proc);
    AudioObjectRemovePropertyListener(dev, &ar, stream_listen, NULL);
    AudioObjectRemovePropertyListener(dev, &aa, stream_listen, NULL);
    return rc;
}

/* A deck's number from its name, or -1 for all three where none is given; false if the name isn't a deck's. */
static bool deck_arg(int argc, const char *argv[], int *deck) {
    *deck = argc >= 3 ? deck_index(argv[2]) : -1;
    return argc < 3 || *deck >= 0;
}

static const char *const kDeckSaid[3] = { "Aux", "the Left Deck", "the Right Deck" };

/* "usb" and "thru" [aux|left|right]: each deck's output source byte, 1 = USB audio, 0 = analogue thru. */
static int set_thru(AudioObjectID dev, bool thru, int deck) {
    uint8_t v = thru ? 0 : 1;
    for (int d = 0; d < 3; d++) {
        if (deck >= 0 && d != deck) continue;
        if (!sl3h_set_controls(dev, CTL_SOURCE(d), 1, &v)) {
            printf("The SL 3 didn't answer: %s may not have changed.\n", kDeckSaid[d]);
            return 1;
        }
    }
    printf("%s on %s.\n", thru ? "Analogue thru" : "USB audio", deck < 0 ? "all three decks" : kDeckSaid[deck]);
    return 0;
}

/* "sens [aux|left|right] [mV]": the phono sensitivities, or a new one for a deck (0-15 for 2.5-10 mV, kept in the box's
   EEPROM, as Rane's control panel does), then what the box has. */
static int sens(AudioObjectID dev, int deck, double mv) {
    uint8_t c[SL3_CONTROLS_LEN], v = (uint8_t)lround((mv - 2.5) / 0.5);
    /* Whether a new one is given, tested once (the static analyzer treats each test of a double apart). It is for one
       deck: the command line gives a value only after a deck's name. */
    bool set = mv != 0;
    if (set && deck < 0) return 1;
    if (set && !sl3h_set_controls(dev, CTL_SENSITIVITY(deck), 1, &v)) {
        printf("The SL 3 didn't answer: %s may not have changed.\n", kDeckSaid[deck]);
        return 1;
    }
    if (!sl3h_get_controls(dev, c)) { printf("The SL 3 didn't answer.\n"); return 1; }
    if (set && c[CTL_SENSITIVITY(deck)] != v) {
        printf("The phono sensitivity wasn't changed: it is %.1f mV on %s.\n", 2.5 + 0.5 * c[CTL_SENSITIVITY(deck)], kDeckSaid[deck]);
        return 1;
    }
    for (int d = 0; d < 3; d++)
        if (deck < 0 || d == deck) printf("Phono sensitivity: %.1f mV on %s\n", 2.5 + 0.5 * c[CTL_SENSITIVITY(d)], kDeckSaid[d]);
    return 0;
}

/* "rate [44100|48000]": the rate, or a new one through CoreAudio, which changes the box's with it. Setting it is done
   once CoreAudio says so, within 3 s. */
static int rate(AudioObjectID dev, double want) {
    if (want) {
        AudioObjectPropertyAddress a = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
        OSStatus e = AudioObjectSetPropertyData(dev, &a, 0, NULL, sizeof want, &want);
        for (int i = 0; !e && stream_rate(dev) != want && i < 60; i++) usleep(50000);
        if (e || stream_rate(dev) != want) {
            printf("The sample rate wasn't changed: it is %.0f Hz.\n", stream_rate(dev));
            return 1;
        }
    }
    printf("Sample rate: %.0f Hz\n", stream_rate(dev));
    return 0;
}

/* "safety [ms]": the input safety offset setting. The driver takes it only with nothing streaming, and sets the
   device up again with it (about half a second). */
static int safety(AudioObjectID dev, double ms) {
    AudioObjectPropertyAddress a = { kSL3PropInSafety, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFNumberRef n = NULL;
    int us = (int)lround(ms * 1000.0);
    if (us) {
        n = CFNumberCreate(NULL, kCFNumberIntType, &us);
        OSStatus e = AudioObjectSetPropertyData(dev, &a, 0, NULL, sizeof n, &n);
        CFRelease(n);
        if (e) {
            printf("Refused (error %d): the setting must be 0.5 to 20 ms, with nothing streaming.\n", (int)e);
            return 1;
        }
    } else {
        UInt32 sz = sizeof n;
        if (AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &n) || !n) {
            printf("This driver has no input safety offset setting.\n");
            return 1;
        }
        CFNumberGetValue(n, kCFNumberIntType, &us);
        CFRelease(n);
    }
    printf("Input safety offset setting: %g ms.\n", us / 1000.0);
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        /* What was typed, checked whole before anything looks for a box. */
        const char *cmd = argc < 2 ? "status" : argv[1];
        enum { STATUS, RATE, USB, THRU, SENS, WATCH, STREAM, SAFETY } what;
        double value = 0;   /* the rate, the mV, the seconds or the ms given; 0: none */
        int deck = -1, most = 2;
        if (!strcmp(cmd, "--version") || !strcmp(cmd, "-v")) {
            if (argc > 2) return wrong("it takes no", argv[2]);
            printf("sl3panel %s\n", SL3_VERSION);
            return 0;
        }
        if (!strcmp(cmd, "--help") || !strcmp(cmd, "-h") || !strcmp(cmd, "help")) { fputs(HELP, stdout); return 0; }
        if (!strcmp(cmd, "status")) what = STATUS;
        else if (!strcmp(cmd, "rate") || !strcmp(cmd, "sr")) {
            what = RATE; most = 3;
            if (argc >= 3 && (value = number(argv[2], 48000)) != 44100 && value != 48000) return wrong("the rate is 44100 or 48000, not", argv[2]);
        } else if (!strcmp(cmd, "usb") || !strcmp(cmd, "thru")) {
            what = cmd[0] == 'u' ? USB : THRU; most = 3;
            if (!deck_arg(argc, argv, &deck)) return wrong("the deck is aux, left or right, not", argv[2]);
        } else if (!strcmp(cmd, "sens")) {
            what = SENS; most = 4;
            if (!deck_arg(argc, argv, &deck)) return wrong("the deck is aux, left or right, not", argv[2]);
            if (argc >= 4 && ((value = number(argv[3], 10)) < 2.5 || value * 2 != floor(value * 2)))
                return wrong("the sensitivity is 2.5 to 10 mV, in steps of 0.5, not", argv[3]);
        } else if (!strcmp(cmd, "watch")) {
            what = WATCH; most = 3;
            value = argc >= 3 ? number(argv[2], 86400) : 60;
            if (!value) return wrong("the seconds are a number, up to 86400, not", argv[2]);
        } else if (!strcmp(cmd, "stream")) {
            what = STREAM; most = 4;
            value = argc >= 3 ? number(argv[2], 3600) : 10;
            if (!value) return wrong("the seconds are a number, up to 3600, not", argv[2]);
            if (argc >= 4 && (deck = deck_index(argv[3])) < 0) return wrong("the deck is aux, left or right, not", argv[3]);
        } else if (!strcmp(cmd, "safety")) {
            what = SAFETY; most = 3;
            if (argc >= 3 && (value = number(argv[2], 20)) < 0.5) return wrong("the offset is 0.5 to 20 ms, not", argv[2]);
        } else return wrong("there is no command", cmd);
        if (argc > most) return wrong("it takes no", argv[most]);

        /* No box on USB: say so before any CoreAudio call, so a run with no box never waits on coreaudiod
           or adds to its load (a slow or flooded coreaudiod can hold a client's first call for minutes). */
        if (!sl3_on_usb()) {
            printf("No SL 3 connected.\n");
            return 1;
        }
        /* Find the driver's device; without it, say why. */
        AudioObjectID dev = sl3h_find_device();
        if (dev == kAudioObjectUnknown) {
            printf("Error: an SL 3 is connected, but the SL 3 CoreAudio driver is not loaded in coreaudiod.\n");
            return 1;
        }
        switch (what) {
            case STATUS: return print_status(dev) ? 0 : 1;
            case RATE:   return rate(dev, value);
            case USB:    return set_thru(dev, false, deck);
            case THRU:   return set_thru(dev, true, deck);
            case SENS:   return sens(dev, deck, value);
            case WATCH:  return watch(dev, value);
            case STREAM: return stream(dev, value, deck);
            case SAFETY: return safety(dev, value);
        }
    }
    return 0;
}
