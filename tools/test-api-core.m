// test-api-core.m — Sl3Api against the shared Api core test (tools/test-api-core.inc.m, which says what it covers), and
// Sl3Api's own cases (make apicoretest). Needs no box and no driver. The SL 3 refuses 0x45 and 0x13, and Rane's Sl3Api
// sends neither: a connect reports {1, 0}. Sl3Api has its own names for Rane's calls, mapped here.
#define API_SOURCE "Sl3Api.m"
#define STATUS_FILL(st, on) ((st) = (RaneStatusPacket){ .connected = (uint32_t)(on) })
#define TEST_REPORT SL3_REPORT_THRU, 0, 0, 0, 4, 1, 0, 1, 1   /* the decks' thru state: aux USB, left thru, right USB */
#define RH_open                         sl3_open
#define RH_close                        sl3_close
#define RH_set_usb_port_status_callback sl3_set_usb_port_status_callback
#define RH_get_firmware_version         sl3_get_firmware_version
#define RH_driver_timer                 sl3_driver_timer
#define SET_REPORT_CALLBACK             sl3_set_thrustate_callback
#define PORT_THIS(p)  ((int)(p)->status)     /* Sl3Api's port status: {status, reserved}, 1 = connected */
#define PORT_OTHER(p) ((int)(p)->reserved)
static void box_cases(void);
#include "test-api-core.inc.m"

static _Atomic int thru_left = -1;
static void thru_seen(sl3_thrustate_status_data *t) { thru_left = t->left; }

static void box_cases(void) {
    void *h = RH_open();
    RH_set_usb_port_status_callback(h, NULL);
    settle();
    // The port status, read: {1, 0}, without asking the box (it refuses 0x45).
    sl3_usb_port_status_t ps = { 9, 9 };
    int asked = atomic_load(&asked_0x45);
    check("Sl3Api: the port status read: {1, 0}, 0x45 not asked",
          sl3_get_usb_port_status(h, &ps) == SL3_OK && ps.status == 1 && ps.reserved == 0 && atomic_load(&asked_0x45) == asked);
    // A thru report, decoded: each deck as the box reports it (0 = thru). The driver tells of it (prop_notify).
    sl3_set_thrustate_callback(h, (void *)thru_seen);
    uint8_t r[64] = { TEST_REPORT };
    @synchronized (queue) { [queue appendBytes:r length:sizeof r]; }
    fire_prop(PROP_UNSOL_QUEUE);
    settle();
    check("Sl3Api: a thru report reaches the callback decoded", thru_left == 0);
    RH_close(h);
}
