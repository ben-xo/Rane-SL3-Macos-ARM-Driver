// test-usb-faults.m — the SL 3's driver against the shared fault test (tools/test-faults.inc.m, which says what it
// covers), and the SL 3's own cases (make faulttest). Needs no box, and opens none.
#define DRIVER_SOURCE  "SL3Device.m"
#define DRIVER(fn)     SL3_##fn
#define PROP_APP_DECKS kSL3PropAppDecks
#define PROP_IN_SAFETY kSL3PropInSafety
static void box_cases(void);
#include "test-faults.inc.m"

static void box_cases(void) {
    // The box table's row (engine/models.inc.m): its name, and which versions are Rane's loader rather than firmware.
    check(!strcmp(svc_name((io_service_t)1), "Rane SL 3") && version_is_loader(2, 25, 0x4AD8F353) &&
          !version_is_loader(2, 31, 0x4D128A13) && !version_is_loader(2, 50, 0x52AFC4CB),
          "the SL 3's row: its name; 2.25 with its build stamp is Rane's loader, 2.31 and 2.50 its firmware", "");
    check(!version_is_loader(2, 25, 0x52AFC4CB) && !version_is_loader(2, 25, 0),
          "  a firmware that answers 2.25 with another build stamp, or none, isn't taken for the loader", "");

    // The box's 0x39 reports of the decks while the driver sets them (report_for_clients): a half-done one doesn't reach the
    // clients, the finished one does. The SL 3 fills the report in one deck at a time, as it takes each 0x33.
    uint8_t rep[HID_REPORT_LEN] = { SL3_REPORT_THRU, 0, 0, 0, 3 };
    atomic_store(&g_decks_target, 7);   // all three to USB audio, as at a stream's start
    rep[5] = 1;
    check(!report_for_clients(rep), "a report with only the Aux changed is held back", "");
    rep[6] = 1;
    check(!report_for_clients(rep), "  and one with the Aux and Left", "");
    rep[7] = 1;
    check(report_for_clients(rep), "  the finished one goes on", "");
    atomic_store(&g_decks_target, -1);
    rep[6] = 0;
    check(report_for_clients(rep), "any report goes on when the driver isn't setting the decks", "");
    rep[0] = SL3_REPORT_PHONO;
    atomic_store(&g_decks_target, 7);
    check(report_for_clients(rep), "  and any other kind of report always", "");
    atomic_store(&g_decks_target, -1);
}
