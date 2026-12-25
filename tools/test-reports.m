// test-reports.m — the SL 3's driver against the shared report test (tools/test-reports.inc.m, which says what it covers),
// and the SL 3's own cases: its three reports and the power supply, its refusal of the port status (0x45), a client's
// output source caught through the passthrough, its deck commands' bytes, and its settings property ('sl3c', the phono
// sensitivities) (make reporttest). Needs no box, and opens none.
#define DRIVER_SOURCE "SL3Device.m"
#define DRIVER(fn)    SL3_##fn
#define OWN_PROPS     kSL3PropHIDCommand, kSL3PropStatus, kSL3PropUnsolQueue, kSL3PropMeters, kSL3PropAppDecks, kSL3PropInSafety, kSL3PropThru, kSL3PropSettings
#define KEEP_ALSO     ""
static void box_cases(void);
#include "test-reports.inc.m"

// A report as the SL 3 sends it: zeros where a reply has its tag, [4] its length, its values from [5].
static void sl3_sends(uint8_t type, uint8_t n, uint8_t first) {
    uint8_t b[HID_REPORT_LEN] = {type, 0, 0, 0, n, first};
    const uint8_t *r = b;
    dispatch_sync(g_q, ^{ from_box(r); });
}

// The HAL, as far as the settings property's cases need it: it counts the changes of the settings property it is told of.
static _Atomic int settings_told;
static OSStatus sl3_host_changed(AudioServerPlugInHostRef h, AudioObjectID o, UInt32 n, const AudioObjectPropertyAddress *a) {
    for (UInt32 i = 0; i < n; i++) if (o == kObjDevice && a[i].mSelector == PROP_SETTINGS) atomic_fetch_add(&settings_told, 1);
    return 0;
}
static AudioServerPlugInHostInterface sl3_host = { .PropertiesChanged = sl3_host_changed };
// The settings property's changes the HAL was told of: waits 100 ms (prop_notify tells it from a queue of its own).
static int settings_told_since(int before) {
    usleep(100 * 1000);
    return atomic_load(&settings_told) - before;
}
// The control bytes as a 0x32 reply holds them, with these sensitivities (bytes 3, 9, 15) and every deck on thru.
static void controls_with(uint8_t c[SL3_CONTROLS_LEN], uint8_t aux, uint8_t left, uint8_t right) {
    memset(c, 0, SL3_CONTROLS_LEN);
    c[3] = aux; c[9] = left; c[15] = right;
}
// The settings property read: its bytes as "a b c", or how it was refused.
static const char *settings_read(char *buf, size_t size) {
    AudioObjectPropertyAddress a = { kSL3PropSettings, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFDataRef cd = NULL;
    UInt32 got = sizeof cd;
    OSStatus st = SL3_GetPropertyData(NULL, kObjDevice, 0, &a, 0, NULL, sizeof cd, &got, &cd);
    if (st == kAudioHardwareNotRunningError) return "not running";
    if (st || !cd) { snprintf(buf, size, "error %d", (int)st); return buf; }
    const UInt8 *b = CFDataGetBytePtr(cd);
    if (CFDataGetLength(cd) == 3) snprintf(buf, size, "%u %u %u", b[0], b[1], b[2]);
    else snprintf(buf, size, "%ld bytes", (long)CFDataGetLength(cd));
    CFRelease(cd);
    return buf;
}
// The settings property written: n bytes.
static OSStatus settings_set(const uint8_t *v, CFIndex n) {
    AudioObjectPropertyAddress a = { kSL3PropSettings, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFDataRef cd = CFDataCreate(kCFAllocatorDefault, v, n);
    OSStatus st = SL3_SetPropertyData(NULL, kObjDevice, 0, &a, 0, NULL, sizeof cd, &cd);
    CFRelease(cd);
    return st;
}
// A client's 0x33 through the passthrough ('sl3h'): [first, count, values].
static OSStatus client_sets(uint8_t first, uint8_t count) {
    uint8_t req[HID_REPORT_LEN] = { SL3_CMD_SET_CONTROLS, 0, 0, 0, 0, first, count };
    CFDataRef cd = CFDataCreate(NULL, req, sizeof req);
    AudioObjectPropertyAddress ha = { kSL3PropHIDCommand, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    OSStatus st = SL3_SetPropertyData(NULL, kObjDevice, 0, &ha, 0, NULL, sizeof cd, &cd);
    CFRelease(cd);
    return st;
}

// The settings property ('sl3c'): the sensitivities as the driver's own 0x32 reads them, announced when they change; read
// again after any 0x33 that covers them; refused where they can't be known or set. The stand-in's replies are zeros, so
// note_controls is given real values directly, and a read again shows as values gone back to 0.
static void settings_cases(void) {
    char buf[32];
    bool present = atomic_load(&g_box_present);
    atomic_store(&g_box_present, true);   /* the box on USB, as a set needs */
    g_host = &sl3_host; atomic_store(&g_hal_listed, true);
    uint8_t c[SL3_CONTROLS_LEN];
    AudioObjectPropertyAddress sa = { kSL3PropSettings, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    Boolean settable = false;
    SL3_IsPropertySettable(NULL, kObjDevice, 0, &sa, &settable);
    check("the settings property can be set", settable);

    // Noted from a 0x32 and announced once; the same again isn't; one changed is.
    int before = atomic_load(&settings_told);
    controls_with(c, 7, 12, 15); note_controls(c);
    int first = settings_told_since(before);
    check("the 0x32's sensitivities noted (7 12 15) and announced", !strcmp(settings_read(buf, sizeof buf), "7 12 15") && first == 1);
    before = atomic_load(&settings_told);
    note_controls(c);
    check("  the same again: nothing announced", settings_told_since(before) == 0);
    before = atomic_load(&settings_told);
    controls_with(c, 7, 13, 15); note_controls(c);
    check("  one changed: announced", settings_told_since(before) == 1 && !strcmp(settings_read(buf, sizeof buf), "7 13 15"));

    // A client's 0x33 over byte 9 (the Left deck's sensitivity) is followed by a read of the control bytes; one over the
    // decks' bytes only isn't.
    before = atomic_load(&settings_told);
    OSStatus st = client_sets(9, 1);
    check("a client's 0x33 over byte 9: the control bytes read again, the change announced",
          st == 0 && !strcmp(settings_read(buf, sizeof buf), "0 0 0") && settings_told_since(before) == 1);
    controls_with(c, 7, 12, 15); note_controls(c);
    st = client_sets(14, 1);
    check("  one over the Left deck's output source only: not read again", st == 0 && !strcmp(settings_read(buf, sizeof buf), "7 12 15"));
    // A range of 0 to 20, as a control panel sending every control writes.
    st = client_sets(0, 21);
    check("  one over 0 to 20: read again", st == 0 && !strcmp(settings_read(buf, sizeof buf), "0 0 0"));
    // Refused (the 0x33 only: the box would answer a 0x32 after it), or unanswered: not followed.
    controls_with(c, 7, 12, 15); note_controls(c);
    box_lacks = SL3_CMD_SET_CONTROLS;
    client_sets(9, 1);
    box_lacks = 0;
    check("  one the box refuses: not read again", !strcmp(settings_read(buf, sizeof buf), "7 12 15"));
    box_answers = false;
    client_sets(9, 1);
    box_answers = true;
    check("  one the box doesn't answer: not read again", !strcmp(settings_read(buf, sizeof buf), "7 12 15"));

    // Set [deck, step]: its 0x33 to the deck's byte (seen where the box refuses it, as a read again would follow it),
    // refused; then taken, and the control bytes read again.
    box_refuses = 0xFF;
    st = settings_set((const uint8_t[]){ 1, 7 }, 2);
    box_refuses = 0;
    check("set [1, 7]: one 0x33 [9, 1, 7]; not taken: unspecified",
          last_cmd[0] == SL3_CMD_SET_CONTROLS && last_cmd[5] == 9 && last_cmd[6] == 1 && last_cmd[7] == 7 &&
          st == kAudioHardwareUnspecifiedError && !strcmp(settings_read(buf, sizeof buf), "7 12 15"));
    before = atomic_load(&settings_told);
    st = settings_set((const uint8_t[]){ 2, 3 }, 2);
    check("  taken: the control bytes read again, the change announced",
          st == 0 && !strcmp(settings_read(buf, sizeof buf), "0 0 0") && settings_told_since(before) == 1);

    // Refusals, with nothing sent.
    memset(last_cmd, 0, sizeof last_cmd);
    OSStatus small = settings_set((const uint8_t[]){ 1 }, 1), big = settings_set((const uint8_t[]){ 1, 2, 3 }, 3);
    OSStatus deck = settings_set((const uint8_t[]){ 3, 0 }, 2), step = settings_set((const uint8_t[]){ 0, 16 }, 2);
    atomic_store(&g_loader_open, true);
    OSStatus loader = settings_set((const uint8_t[]){ 0, 5 }, 2);
    const char *loader_read = settings_read(buf, sizeof buf);
    bool loader_refused = !strcmp(loader_read, "not running");
    atomic_store(&g_loader_open, false);
    atomic_store(&g_box_present, false);
    OSStatus nobox = settings_set((const uint8_t[]){ 0, 5 }, 2);
    atomic_store(&g_box_present, true);
    check("set: 1 or 3 bytes bad size; deck 3 or step 16 illegal; Rane's loader open or no box, not running (and read refused "
          "with the loader open); nothing sent",
          small == kAudioHardwareBadPropertySizeError && big == kAudioHardwareBadPropertySizeError &&
          deck == kAudioHardwareIllegalOperationError && step == kAudioHardwareIllegalOperationError &&
          loader == kAudioHardwareNotRunningError && nobox == kAudioHardwareNotRunningError && loader_refused && last_cmd[0] == 0);

    // Forgotten at the open: before the open's 0x32 they aren't known, and a read is refused (a box that refuses the 0x32
    // leaves them so); nothing announced.
    before = atomic_load(&settings_told);
    box_lacks = SL3_CMD_GET_CONTROLS;
    bool again = connect_standin();
    box_lacks = 0;
    check("forgotten at the open: read refused until the 0x32, nothing announced",
          again && !strcmp(settings_read(buf, sizeof buf), "not running") && settings_told_since(before) == 0);
    connect_standin();
    check("  the open's 0x32: known again", !strcmp(settings_read(buf, sizeof buf), "0 0 0"));
    g_host = NULL; atomic_store(&g_hal_listed, false);
    atomic_store(&g_box_present, present);
}

static void box_cases(void) {
    // The power supply (control byte 21): the open's 0x32 read it as out (the stand-in's bytes are 0).
    bool out_at_open = g_st.ext_power == 1;

    // The shared status read asks for the USB ports (0x45), which the SL 3 refuses at once: no wait for a reply, nothing
    // logged, the ports left unread (0).
    box_lacks = CMD_PORT_STATUS;
    int logged0 = logged;
    uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    bool again = connect_standin();
    double connect_ms = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6;
    check("its refusal of 0x45 costs no wait, logs nothing and leaves the ports 0",
          again && connect_ms < 100 && logged == logged0 && g_st.port_a == 0 && g_st.port_b == 0);
    printf("      connect %.1f ms, %d line(s) logged\n", connect_ms, logged - logged0);

    // The three reports it knows reach the clients and log nothing.
    int lines0 = lines;
    uint64_t queued = g_unsol_w;
    sl3_sends(SL3_REPORT_OVERLOAD, 1, 0); sl3_sends(SL3_REPORT_PHONO, 2, 0); sl3_sends(SL3_REPORT_THRU, 3, 1);
    check("the three known reports: passed to clients, none logged", g_unsol_w - queued == 3 && lines == lines0);

    // The power supply in, from a 0x39 ([8]).
    uint8_t power_in[HID_REPORT_LEN] = {SL3_REPORT_THRU, 0, 0, 0, 5, 1, 1, 1, 1};
    const uint8_t *pi = power_in;
    dispatch_sync(g_q, ^{ from_box(pi); });
    check("the power supply: out at the open, in from a 0x39, nothing logged", out_at_open && g_st.ext_power == 2 && lines == lines0);

    // A client's 0x33 that puts the Left deck on thru, through the passthrough: the settle check keeps that choice; the
    // status waits for the box's 0x39 report of it.
    uint8_t req[HID_REPORT_LEN] = { SL3_CMD_SET_CONTROLS, 0, 0, 0, 0, (uint8_t)SL3_CTL_SOURCE_AT(1), 1, 0 };
    CFDataRef cd = CFDataCreate(NULL, req, sizeof req);
    AudioObjectPropertyAddress ha = { kSL3PropHIDCommand, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    g_routing_known[1] = 0; g_st.thru[1] = 0;
    OSStatus st = SL3_SetPropertyData(NULL, kObjDevice, 0, &ha, 0, NULL, sizeof cd, &cd);
    CFRelease(cd);
    check("a client's 0x33 to a deck's source: kept for the settle check, the status left to the box's report",
          st == 0 && g_routing_known[1] == 1 && g_st.thru[1] == 0);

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

    settings_cases();
}
