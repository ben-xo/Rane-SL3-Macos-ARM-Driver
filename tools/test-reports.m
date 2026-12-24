// test-reports.m — what the driver does with the reports the box sends (make reporttest): one of a type it doesn't know
// is logged once a connection and goes to no client, and a reply that comes too late isn't taken for one. The driver's
// own source, with a stand-in for the box's HID interface and the log's lines kept here. Needs no box, and opens none:
// usb_open_hid looks for one only when it has no device, and the stand-in is there first.
#import <Foundation/Foundation.h>
#import <IOUSBHost/IOUSBHost.h>
#include <os/log.h>
#include <stdarg.h>

static int lines;          // "doesn't know" lines logged
static char line[256];     // the last of them
static int logged;         // every line logged
static void keep(const char *fmt, ...) {
    logged++;
    if (!strstr(fmt, "the driver doesn't know")) return;
    va_list a;
    va_start(a, fmt); vsnprintf(line, sizeof line, fmt, a); va_end(a);
    lines++;
}
#undef os_log
#define os_log(log, fmt, ...) keep(fmt, ##__VA_ARGS__)
#include "SL3Device.m"

typedef void (^Done)(IOReturn, NSUInteger);
static bool box_answers;
static uint8_t box_refuses;   // the box answers with this refusal (0: with the command)
static int ports_asked;    // 0x45s sent, each refused as the SL 3's firmware refuses a command it doesn't have
static uint8_t last_cmd[HID_REPORT_LEN];
static Done pending;       // the read the driver keeps queued
static NSMutableData *pending_buf;

// Deliver 64 bytes from the box on the driver's USB queue, as a completion is.
static void from_box(const uint8_t *report) {
    Done d = pending;
    pending = nil;
    if (!d) { printf("FAIL: the driver has no read queued\n"); exit(1); }
    memcpy(pending_buf.mutableBytes, report, HID_REPORT_LEN);
    d(kIOReturnSuccess, HID_REPORT_LEN);
}
static void box_sends(uint8_t type, uint8_t number, uint8_t first) {
    uint8_t bytes[HID_REPORT_LEN] = {type, 0, 0, 0, number, first};
    const uint8_t *r = bytes;
    dispatch_sync(g_q, ^{ from_box(r); });
}

@interface Standin : NSObject
@end
@implementation Standin
- (BOOL)enqueueIORequestWithData:(NSMutableData *)b completionTimeout:(NSTimeInterval)t error:(NSError **)e completionHandler:(Done)h {
    pending_buf = b; pending = h;
    return YES;
}
- (BOOL)sendIORequestWithData:(NSMutableData *)b bytesTransferred:(NSUInteger *)n completionTimeout:(NSTimeInterval)t error:(NSError **)e {
    memcpy(last_cmd, b.bytes, HID_REPORT_LEN);
    if (box_answers) {
        uint8_t r[HID_REPORT_LEN] = {0};
        memcpy(r, last_cmd, 5);
        if (box_refuses) r[0] = box_refuses;
        if (last_cmd[0] == SL3_CMD_PORT_STATUS) { r[0] = SL3_REJECTED; ports_asked++; }
        NSData *d = [NSData dataWithBytes:r length:sizeof r];
        dispatch_async(g_q, ^{ from_box(d.bytes); });
    }
    return YES;
}
- (BOOL)clearStallWithError:(NSError **)e { return YES; }
- (id)copyPipeWithAddress:(NSUInteger)a error:(NSError **)e { return [Standin new]; }
- (NSMutableData *)ioDataWithCapacity:(NSUInteger)n error:(NSError **)e { return [NSMutableData dataWithLength:n]; }
- (io_service_t)ioService { return IO_OBJECT_NULL; }
- (const void *)configurationDescriptor { static int configured; return &configured; }
- (id)forwardingTargetForSelector:(SEL)s { printf("FAIL: the stand-in has no %s\n", sel_getName(s)); exit(1); }
@end

static int failed;
static void check(const char *what, bool ok) { printf("%s: %s\n", ok ? "PASS" : "FAIL", what); failed += !ok; }
static bool connect_standin(void) {
    g_hpipe_in = g_hpipe_out = nil;
    atomic_store(&g_hw_connected, false);   /* as a close leaves it */
    return usb_open_hid(false, NULL);
}

int main(void) { @autoreleasepool {
    g_dev = (id)[Standin new]; g_hid = (id)[Standin new];
    box_answers = true;
    uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    check("the driver connects to the stand-in", connect_standin());
    double connect_ms = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6;
    // The shared status read asks for the USB ports (0x45), which the SL 3 refuses at once: no wait for a reply, nothing
    // logged, the ports left unread (0).
    check("its refusal of 0x45 costs no wait, logs nothing and leaves the ports 0",
          ports_asked == 1 && connect_ms < 100 && logged == 0 && g_st.port_a == 0 && g_st.port_b == 0);
    printf("      connect %.1f ms, %d line(s) logged\n", connect_ms, logged);

    // The three reports it knows reach the clients and log nothing.
    uint64_t queued = g_unsol_w;
    box_sends(SL3_REPORT_OVERLOAD, 1, 0); box_sends(SL3_REPORT_PHONO, 2, 0); box_sends(SL3_REPORT_THRU, 3, 1);
    check("the three known reports: passed to clients, none logged", g_unsol_w - queued == 3 && lines == 0);

    // The power supply (control byte 21): the open's 0x32 read it as out (the stand-in's bytes are 0); a 0x39 with it in.
    bool out_at_open = g_st.ext_power == 1;
    uint8_t power_in[HID_REPORT_LEN] = {SL3_REPORT_THRU, 0, 0, 0, 5, 1, 1, 1, 1};
    const uint8_t *pi = power_in;
    dispatch_sync(g_q, ^{ from_box(pi); });
    check("the power supply: out at the open, in from a 0x39, nothing logged", out_at_open && g_st.ext_power == 2 && lines == 0);

    // A type it doesn't know.
    queued = g_unsol_w;
    box_sends(0x3A, 4, 0x55);
    check("an unknown type is logged", lines == 1 && strstr(line, "0x3a (55 00 00 00 00 00 00 00, not passed on"));
    printf("      %s\n", line);
    box_sends(0x3A, 4, 0x66);
    check("a second of the same type isn't", lines == 1);
    box_sends(0x1A, 4, 0);
    check("another unknown type is", lines == 2 && strstr(line, "0x1a ("));
    check("none of them goes to a client", g_unsol_w == queued);

    // A reply after hid_cmd gave up (150 ms), and a refusal: each has the command's tag.
    box_answers = false;
    uint8_t reply[HID_REPORT_LEN];
    __block struct { uint8_t b[HID_REPORT_LEN]; } late = {{0}};
    check("a command with no answer fails", !hid_cmd(SL3_CMD_VERSION, NULL, 0, reply, NULL));
    memcpy(late.b, last_cmd, 5);
    dispatch_sync(g_q, ^{ from_box(late.b); });
    late.b[0] = SL3_REJECTED;
    dispatch_sync(g_q, ^{ from_box(late.b); });
    check("its late reply isn't logged, nor a late refusal", lines == 2);

    // The same type after a reconnect.
    box_answers = true;
    check("the driver connects again", connect_standin() && lines == 2);
    box_sends(0x3A, 4, 0x55); box_sends(0x3A, 4, 0x55);
    check("the same type is logged again, once", lines == 3 && strstr(line, "0x3a ("));
    check("and a command is still answered", hid_cmd(SL3_CMD_VERSION, NULL, 0, reply, NULL));
    box_refuses = 0xFE;
    check("a refusal of 0xFD to 0xFF, with the command's tag, refuses it", !hid_cmd(SL3_CMD_VERSION, NULL, 0, reply, NULL) && reply[0] == 0xFE);
    box_refuses = 0;
    static uint8_t vid_tag[HID_REPORT_LEN] = { 0x47, 0x1C, 0xC5, 0x00 };   // a type no box sends, tagged as the other boxes' reports
    dispatch_sync(g_q, ^{ from_box(vid_tag); });
    check("a report tagged with Rane's vendor ID is the box's own: logged once as one", lines == 4 && strstr(line, "0x47 ("));

    // Each of the driver's own properties is in the list the HAL reads: one left out can't be read or set by any client.
    AudioObjectPropertyAddress pa = { kAudioObjectPropertyCustomPropertyInfoList, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    AudioServerPlugInCustomPropertyInfo listed[16];
    UInt32 size = 0, got = 0;
    SL3_GetPropertyDataSize(NULL, kObjDevice, 0, &pa, 0, NULL, &size);
    check("the list fits the test's room for it", size <= sizeof listed);   /* else make `listed` bigger */
    SL3_GetPropertyData(NULL, kObjDevice, 0, &pa, 0, NULL, sizeof listed, &got, listed);
    const UInt32 own[] = { kSL3PropHIDCommand, kSL3PropStatus, kSL3PropUnsolQueue, kSL3PropMeters, kSL3PropAppDecks, kSL3PropInSafety };
    int there = 0;
    for (size_t i = 0; i < sizeof own / sizeof *own; i++) {
        AudioObjectPropertyAddress oa = { own[i], kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
        for (UInt32 k = 0; k < got / sizeof *listed; k++) there += listed[k].mSelector == own[i] && SL3_HasProperty(NULL, kObjDevice, 0, &oa);
    }
    check("each of the driver's own properties is declared, once", size == got && there == sizeof own / sizeof *own && got == sizeof own / sizeof *own * sizeof *listed);

    // A client's 0x33 that puts the Left deck on thru: the settle check keeps that choice; the status waits for the box's
    // 0x39 report of it.
    {
        uint8_t req[HID_REPORT_LEN] = { SL3_CMD_SET_CONTROLS, 0, 0, 0, 0, (uint8_t)SL3_CTL_SOURCE_AT(1), 1, 0 };
        CFDataRef cd = CFDataCreate(NULL, req, sizeof req);
        AudioObjectPropertyAddress ha = { kSL3PropHIDCommand, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
        g_routing_known[1] = 0; g_st.thru[1] = 0;
        OSStatus st = SL3_SetPropertyData(NULL, kObjDevice, 0, &ha, 0, NULL, sizeof cd, &cd);
        CFRelease(cd);
        check("a client's 0x33 to a deck's source: kept for the settle check, the status left to the box's report",
              st == 0 && g_routing_known[1] == 1 && g_st.thru[1] == 0);
    }

    // The rate (engine/rate.inc.m), owned by the host on the SL 3: the box's rate corrected in the settle check, by a reply of
    // any other rate (the stand-in's is 0 Hz); left alone when the box doesn't answer; a rate it hasn't refused by format.
    box_answers = true; g_sr = 48000.0; memset(last_cmd, 0, sizeof last_cmd);
    pthread_mutex_lock(&g_mutex); rate_reconcile("Test"); pthread_mutex_unlock(&g_mutex);
    check("the box at another rate: set back to the device's", last_cmd[0] == SL3_CMD_SET_RATE && last_cmd[5] == 0xBB && last_cmd[6] == 0x80);
    box_answers = false; memset(last_cmd, 0, sizeof last_cmd);
    pthread_mutex_lock(&g_mutex); rate_reconcile("Test"); pthread_mutex_unlock(&g_mutex);
    check("the box not saying: nothing set", last_cmd[0] == SL3_CMD_GET_RATE);
    box_answers = true;
    check("a rate the box hasn't: refused", request_sample_rate(96000.0) == kAudioDeviceUnsupportedFormatError &&
                                            config_change(kObjDevice, 96000) == kAudioHardwareBadObjectError && g_sr == 48000.0);

    // The other USB port's reports (port_report), as a two-port box sends them ([5]: the other port's index): the status
    // follows, clients get each, none is logged as unknown. The SL 3 has one port, so this is the shared code alone.
    uint64_t q0 = g_unsol_w; int lines0 = lines;
    box_sends(0x49, 1, 1);   // a computer came on port B
    bool came = g_st.port_b == 2 && other_computer_here();
    box_sends(0x43, 0, 0);   // a packet from it
    box_sends(0x46, 1, 1);   // it went
    check("the other port: a computer coming and going, and its packet, reach the status and the clients",
          came && g_st.port_b == 0 && !other_computer_here() && g_unsol_w - q0 == 3 && lines == lines0);

    // The decks (engine/deck.inc.m), from the SL 3's facts: a deck's command, the log's list of them, and a client's command
    // of several controls, which sets the decks among them and nothing else.
    box_answers = true;
    deck_write(1, true);
    bool thru_cmd = last_cmd[0] == SL3_CMD_SET_CONTROLS && last_cmd[5] == 14 && last_cmd[6] == 1 && last_cmd[7] == 0;
    deck_write(2, false);
    bool usb_cmd = last_cmd[0] == SL3_CMD_SET_CONTROLS && last_cmd[5] == 20 && last_cmd[6] == 1 && last_cmd[7] == 1;
    check("a deck's command: 0x33 to its output source, 8 + 6 per deck, 0 thru or 1 USB", thru_cmd && usb_cmd);
    char list[64]; const uint8_t decks[3] = { 1, 0, 1 };
    check("the decks in the log: \"Aux thru, Left USB, Right thru\"", !strcmp(deck_list(decks, list, sizeof list), "Aux thru, Left USB, Right thru"));
    uint8_t range[HID_REPORT_LEN] = { SL3_CMD_SET_CONTROLS, 1, 0, 0, 0, 9, 6, 5, 5, 0x60, 0x60, 0, 0 };   // controls 9 to 14:
    // the Left deck's block from its sensitivity, and its output source (14) on thru
    g_routing_known[0] = g_routing_known[1] = g_routing_known[2] = 0;
    deck_catch(range);
    check("a client's range of controls: the deck among them caught, the others not",
          !g_routing_known[0] && g_routing_known[1] && !g_routing_known[2]);

    printf("test-reports: %s\n", failed ? "FAIL" : "PASS");
    return failed != 0;
} }
