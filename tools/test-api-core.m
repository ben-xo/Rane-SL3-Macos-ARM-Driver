// test-api-core.m — Sl3Api on the shared Api core (tools/RaneApiCore.inc.m) against a stand-in driver and box (make
// apicoretest): CoreAudio's property calls are answered here, as the driver answers them ('sl3h', 'sl3s', 'sl3q'), with
// the box's replies. Needs no box and no driver. The SL 3 refuses 0x45 and 0x13, and Rane's Sl3Api sends neither: a
// connect reports {1, 0}.
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#include <stdio.h>
#include <stdatomic.h>

// ---- The stand-in driver and box ----
static _Atomic int box_attached = 1;        // the driver has the box open
static _Atomic int asked_0x13, asked_0x45;
static uint8_t req[64], reply[64];
static NSMutableData *queue;                // reports for 'sl3q'

#define DEV 77
static OSStatus stub_get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *sz, void *out);
static OSStatus stub_set(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 sz, const void *in);
static OSStatus stub_listen(AudioObjectID o, const AudioObjectPropertyAddress *a, AudioObjectPropertyListenerProc p, void *c) { return 0; }
#define AudioObjectGetPropertyData stub_get
#define AudioObjectSetPropertyData stub_set
#define AudioObjectAddPropertyListener stub_listen
// The USB registry: a box with this registry entry ID is attached (0: none).
static _Atomic uint64_t usb_entry;
#define IOServiceGetMatchingService(port, m) (CFRelease(m), (io_service_t)(atomic_load(&usb_entry) ? 1 : 0))
static kern_return_t stub_entry_id(io_registry_entry_t e, uint64_t *id) { *id = atomic_load(&usb_entry); return KERN_SUCCESS; }
#define IORegistryEntryGetRegistryEntryID stub_entry_id
#define IOObjectRelease(o) ((void)(o), KERN_SUCCESS)
#include "Sl3Api.m"
#undef AudioObjectGetPropertyData

static OSStatus stub_get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *sz, void *out) {
    switch (a->mSelector) {
    case kAudioHardwarePropertyTranslateUIDToDevice:
        *(AudioObjectID *)out = atomic_load(&box_attached) ? DEV : kAudioObjectUnknown;
        return 0;
    case kAudioHardwarePropertyTranslateBundleIDToPlugIn:
        *(AudioObjectID *)out = 5;
        return 0;
    case kSL3PropStatus: {
        SL3StatusPacket st = { .connected = (uint32_t)atomic_load(&box_attached) };
        *(CFDataRef *)out = CFDataCreate(NULL, (const UInt8 *)&st, sizeof st);
        return 0;
    }
    case kSL3PropHIDCommand:
        *(CFDataRef *)out = CFDataCreate(NULL, reply, sizeof reply);
        return 0;
    case kSL3PropUnsolQueue: {
        @synchronized (queue) {
            *(CFDataRef *)out = queue.length ? CFDataCreate(NULL, queue.bytes, (CFIndex)queue.length) : NULL;
            queue.length = 0;
        }
        return *(CFDataRef *)out ? 0 : kAudioHardwareUnspecifiedError;
    }
    }
    return kAudioHardwareUnknownPropertyError;
}
// A command written to 'sl3h': the box's reply, tagged as the request, for the next read. The SL 3 refuses 0x13 and
// 0x45 (0xFF), as its firmware does any command it doesn't have.
static OSStatus stub_set(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 sz, const void *in) {
    if (a->mSelector != kSL3PropHIDCommand) return kAudioHardwareUnknownPropertyError;
    CFDataRef d = *(CFDataRef *)in;
    memcpy(req, CFDataGetBytePtr(d), sizeof req);
    memset(reply, 0, sizeof reply);
    memcpy(reply, req, 5);
    if (req[0] == 0x13) { atomic_fetch_add(&asked_0x13, 1); reply[0] = 0xFF; }
    if (req[0] == 0x45) { atomic_fetch_add(&asked_0x45, 1); reply[0] = 0xFF; }
    return 0;
}

// ---- The clients ----
static _Atomic int port_calls[2], port_status[2], thru_calls[2], thru_left[2];
static void port_a(sl3_usb_port_status_t *p) { atomic_fetch_add(&port_calls[0], 1); port_status[0] = (int)p->status; }
static void port_b(sl3_usb_port_status_t *p) { atomic_fetch_add(&port_calls[1], 1); port_status[1] = (int)p->status; }
static _Atomic int thru_slow;   // handle a's thru callback takes 100 ms, and says when it has begun
static _Atomic int thru_a_began;
static void thru_a(sl3_thrustate_status_data *t) {
    atomic_store(&thru_a_began, 1);
    if (atomic_load(&thru_slow)) usleep(100 * 1000);
    atomic_fetch_add(&thru_calls[0], 1); thru_left[0] = t->left;
}
static void thru_b(sl3_thrustate_status_data *t) { atomic_fetch_add(&thru_calls[1], 1); thru_left[1] = t->left; }

static int failed;
static void check(const char *what, bool ok) { printf("%s: %s\n", ok ? "PASS" : "FAIL", what); failed += !ok; }
static void settle(void) { usleep(120 * 1000); }   // several polls (every 15 ms, the first 20 ms after the open)

int main(void) { @autoreleasepool {
    setvbuf(stdout, NULL, _IOLBF, 0);
    queue = [NSMutableData new];
    // Two handles, each with its own callbacks.
    void *a = sl3_open(), *b = sl3_open();
    check("two opens give two handles, 1 and 2", a == (void *)1 && b == (void *)2);
    sl3_set_usb_port_status_callback(a, (void *)port_a);
    sl3_set_usb_port_status_callback(b, (void *)port_b);
    sl3_set_thrustate_callback(a, (void *)thru_a);
    sl3_set_thrustate_callback(b, (void *)thru_b);
    settle();
    // At connect, as Rane's HandleDeviceConnected: neither 0x45 nor 0x13 asked, each port callback {1, 0}.
    check("at connect: no 0x45, no 0x13, and every handle's port callback has {1, 0}",
          asked_0x45 == 0 && asked_0x13 == 0 && port_calls[0] == 1 && port_calls[1] == 1 && port_status[0] == 1 && port_status[1] == 1);
    sl3_usb_port_status_t ps = { 9, 9 };
    check("the port status read: {1, 0}", sl3_get_usb_port_status(a, &ps) == SL3_OK && ps.status == 1 && ps.reserved == 0);
    // A 0x39 report in the driver's queue reaches every handle's thru callback, once, with its values.
    uint8_t r[64] = { 0x39, 0, 0, 0, 4, 1, 0, 1, 1 };
    @synchronized (queue) { [queue appendBytes:r length:sizeof r]; }
    settle();
    check("a report reaches each handle's callback, once, decoded",
          thru_calls[0] == 1 && thru_calls[1] == 1 && thru_left[0] == 0 && thru_left[1] == 0);
    // A command the box refuses: Rane's "another command" code.
    uint8_t st = 0;
    asked_0x45 = 0;
    check("a command answered with another (0xFF): SL3_ERR_REPLY", hid_command(0x45, NULL, 0, reply) == SL3_ERR_REPLY && asked_0x45 == 1);
    (void)st;
    // The box goes: {0, 0} to each; it comes back: {1, 0} again.
    atomic_store(&box_attached, 0);
    settle();
    bool went = port_calls[0] == 2 && port_status[0] == 0 && port_calls[1] == 2;
    check("  and with no box, a command fails: SL3_ERR_IO", sl3_get_status(a, &st) == SL3_ERR_IO);
    atomic_store(&box_attached, 1);
    settle();
    check("the box goes ({0, 0}) and comes back ({1, 0}), to each handle",
          went && port_calls[0] == 3 && port_status[0] == 1 && port_calls[1] == 3);
    // Closing: a handle closed takes its callbacks with it; one that isn't open is refused.
    sl3_close(a);
    check("one closes: its callbacks can't be set", sl3_set_thrustate_callback(a, (void *)thru_a) == SL3_ERR_BAD_ARG);
    @synchronized (queue) { [queue appendBytes:r length:sizeof r]; }
    settle();
    check("  and only the other gets the next report", thru_calls[0] == 1 && thru_calls[1] == 2);
    check("a handle that isn't open is refused (8)", sl3_set_overload_callback((void *)999, NULL) == SL3_ERR_BAD_ARG);
    sl3_close(b);
    void *c = sl3_open();
    check("a new open after the last close: handle 3, never reused", c == (void *)3);
    sl3_close(c);
    // A box in the USB registry that the driver doesn't open: the first call waits for it (READY_WAIT_MS) and gives up;
    // later calls for the same arrival don't wait again; a new arrival is waited for again.
    a = sl3_open();
    atomic_store(&box_attached, 0); atomic_store(&usb_entry, 5);
    uint8_t s3;
    NSDate *t0 = [NSDate date];
    int first = sl3_get_status(a, &s3);
    double waited_first = -[t0 timeIntervalSinceNow];
    t0 = [NSDate date];
    int again = sl3_get_status(a, &s3);
    double waited_again = -[t0 timeIntervalSinceNow];
    atomic_store(&usb_entry, 6);
    t0 = [NSDate date];
    sl3_get_status(a, &s3);
    double waited_new = -[t0 timeIntervalSinceNow];
    atomic_store(&usb_entry, 0); atomic_store(&box_attached, 1);
    check("a box the driver doesn't open: waited for once (2 s), not again for the same arrival, again for a new one",
          first == SL3_ERR_IO && again == SL3_ERR_IO && waited_first > 1.8 && waited_again < 0.2 && waited_new > 1.8);
    sl3_close(a);
    // A handle closed while another's callback is running: none of its callbacks runs once its close has returned.
    a = sl3_open(); b = sl3_open();
    sl3_set_thrustate_callback(a, (void *)thru_a);
    sl3_set_thrustate_callback(b, (void *)thru_b);
    settle();
    atomic_store(&thru_slow, 1); atomic_store(&thru_a_began, 0);
    int b_before = thru_calls[1];
    @synchronized (queue) { [queue appendBytes:r length:sizeof r]; }
    while (!atomic_load(&thru_a_began)) usleep(1000);
    sl3_close(b);
    int b_at_close = thru_calls[1];
    settle();
    atomic_store(&thru_slow, 0);
    check("a handle closed while another's callback runs: none of its callbacks after its close returns",
          b_at_close == thru_calls[1] && b_at_close >= b_before);
    sl3_close(a);
    printf("test-api-core: %s\n", failed ? "FAIL" : "PASS");
    return failed != 0;
} }
