// test-reports.m — the SL 3's driver against the shared report test (tools/test-reports.inc.m, which says what it covers),
// and the SL 3's own cases: its three reports and the power supply, its refusal of the port status (0x45), a client's
// output source caught through the passthrough, and its deck commands' bytes (make reporttest). Needs no box, and opens
// none.
#define DRIVER_SOURCE "SL3Device.m"
#define DRIVER(fn)    SL3_##fn
#define OWN_PROPS     kSL3PropHIDCommand, kSL3PropStatus, kSL3PropUnsolQueue, kSL3PropMeters, kSL3PropAppDecks, kSL3PropInSafety, kSL3PropThru
#define KEEP_ALSO     ""
static void box_cases(void);
#include "test-reports.inc.m"

// A report as the SL 3 sends it: zeros where a reply has its tag, [4] its length, its values from [5].
static void sl3_sends(uint8_t type, uint8_t n, uint8_t first) {
    uint8_t b[HID_REPORT_LEN] = {type, 0, 0, 0, n, first};
    const uint8_t *r = b;
    dispatch_sync(g_q, ^{ from_box(r); });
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
}
