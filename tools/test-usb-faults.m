// test-usb-faults.m — the SL 3's driver against the shared fault test (tools/test-faults.inc.m, which says what it
// covers), and the SL 3's own cases (make faulttest). Needs no box, and opens none.
#define DRIVER_SOURCE  "SL3Device.m"
#define DRIVER(fn)     SL3_##fn
#define PROP_APP_DECKS kSL3PropAppDecks
#define PROP_IN_SAFETY kSL3PropInSafety
static void box_cases(void);
static void finished_cases(void);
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
    finished_cases();
    start_cases(44100);
    start_cases(48000);
}

/* A packet slot as the early reader finds it: filled with its template, then the first `frames` frames written by the box,
   each sample unlike its mark. */
static void slot_with(uint8_t *slot, const uint8_t *fill, int frames) {
    memcpy(slot, fill, PKT_MAX);
    for (int i = 0; i < frames * FRAME_BYTES; i++) slot[i] = (uint8_t)(i + 1);
    for (int i = 0; i < frames * FRAME_BYTES; i += SAMPLE_BYTES) slot[i + 2] = 0x12;   // no mark's top byte
}

/* Packet k of a transfer's buffer with `frames` frames in it, or, with -1, never written but given as full (start_cases): the
   bytes the kernel says came. */
static int box_slot(uint8_t *slots, int k, int frames) {
    slot_with(slots + k * PKT_MAX, g_cap_fill + k * PKT_MAX, frames < 0 ? 0 : frames);
    return frames < 0 ? PKT_MAX : frames * FRAME_BYTES;
}

/* On a USB 2 controller the early reader reads the packets the kernel has finished, each with the frames the kernel counts,
   though the bytes past them read as another frame; and nothing of a packet it hasn't finished. */
static void finished_cases(void) {
    enum { FRAMES = 5, DONE = 6 };   // a packet's frames; packets the kernel has finished, of CAP_PKTS
    static uint8_t bytes[CAP_PKTS * PKT_MAX];
    cap_fill_init();
    uint8_t *had_bytes = g_cap_bytes[0];
    IOUSBHostIsochronousTransaction *tx = g_cap_xf[0].tx, had_tx[CAP_PKTS];
    memcpy(had_tx, tx, sizeof had_tx);
    bool had_running = atomic_load(&g_io_running), had_ehci = atomic_load(&g_late_input);
    uint64_t had_early = atomic_load(&g_cap_early_head), had_tag = atomic_load(&g_cap_tag[0]);
    const uint64_t fc = 5000, pos = 20000;
    int had_idx = atomic_load(&g_cap_idx_of[fc & (CAP_MAP_N - 1)]);
    for (int k = 0; k < CAP_PKTS; k++) {
        slot_with(bytes + k * PKT_MAX, g_cap_fill + k * PKT_MAX, FRAMES);
        memset(bytes + k * PKT_MAX + FRAMES * FRAME_BYTES, 0, FRAME_BYTES);   // past the audio: reads as a frame
        tx[k] = (IOUSBHostIsochronousTransaction){ .requestCount = PKT_MAX, .offset = (uint32_t)(k * PKT_MAX),
                                                   .completeCount = k < DONE ? FRAMES * FRAME_BYTES : 0 };
    }
    g_cap_bytes[0] = bytes;
    atomic_store(&g_cap_idx_of[fc & (CAP_MAP_N - 1)], 0);
    atomic_store(&g_cap_tag[0], fc);
    atomic_store(&g_io_running, true);
    atomic_store(&g_late_input, true);
    dp_ref_publish(8 * (fc + 10), mach_absolute_time());   // the whole frame is over on the bus
    cap_prog_publish(fc, pos);
    g_er_gen = 0;
    memset(&g_in_ring[(pos & RING_MASK) * NCH], 0, CAP_PKTS * FRAMES * NCH * sizeof(float));
    cap_read_early();
    long long read = (long long)(atomic_load(&g_cap_early_head) - pos);
    int wrong = 0;
    for (int f = 0; f < DONE * FRAMES; f++) {
        float want[NCH];
        cap_frame_to_float(bytes + f / FRAMES * PKT_MAX + f % FRAMES * FRAME_BYTES, want, NCH);
        wrong += memcmp(want, &g_in_ring[((pos + (uint64_t)f) & RING_MASK) * NCH], sizeof want) != 0;
    }
    char where[96];
    snprintf(where, sizeof where, "%lld frames read, %d not the packets'", read, wrong);
    check(read == DONE * FRAMES && !wrong, "on a USB 2 controller, the packets the kernel has finished are read before their completion, by its count", where);
    // One that failed, though it has a count: it and those after it are left to the completion, which fills and counts it.
    tx[2].status = kIOReturnUnderrun;
    g_er_gen = 0;
    cap_read_early();
    read = (long long)(atomic_load(&g_cap_early_head) - pos);
    snprintf(where, sizeof where, "%lld frames read", read);
    check(read == 2 * FRAMES, "  nothing from a packet that failed on, which is the completion's to fill and count", where);
    // One of an odd length: not whole frames, so not live audio, which the completion fills with silence. On a USB 3
    // controller too, where the marks give the length: there the bytes past a packet still have their mark.
    tx[2].status = kIOReturnSuccess; tx[2].completeCount = FRAMES * FRAME_BYTES + 5;
    for (int usb3 = 0; usb3 < 2; usb3++) {
        if (usb3) for (int k = 0; k < CAP_PKTS; k++) slot_with(bytes + k * PKT_MAX, g_cap_fill + k * PKT_MAX, FRAMES);
        atomic_store(&g_late_input, !usb3);
        g_er_gen = 0;
        cap_read_early();
        read = (long long)(atomic_load(&g_cap_early_head) - pos);
        snprintf(where, sizeof where, "%lld frames read", read);
        check(read == 2 * FRAMES, usb3 ? "  nor on a USB 3 controller" : "  nothing from a packet of an odd length on", where);
    }
    atomic_store(&g_late_input, true);
    // The early read found wrong there: nothing is read early.
    atomic_store(&g_er_off, true);
    atomic_store(&g_cap_early_head, pos);
    g_er_gen = 0;
    cap_read_early();
    check(atomic_load(&g_cap_early_head) == pos, "  nothing once it has been judged wrong on this connection", "");
    atomic_store(&g_er_off, false);
    // A Mac whose kernel fills no count in before the completion.
    for (int k = 0; k < CAP_PKTS; k++) { tx[k].status = kIOReturnSuccess; tx[k].completeCount = 0; }
    g_er_gen = 0;
    cap_read_early();
    read = (long long)(atomic_load(&g_cap_early_head) - pos);
    snprintf(where, sizeof where, "%lld frames read", read);
    check(read == 0, "  nothing where the kernel has given no count yet", where);
    // One whose audio isn't all there, whatever the kernel says: each sample counts. And a sample that shares two bytes of
    // its mark has come.
    int early = 0, kept = 0;
    for (int i = 0; i < FRAMES * FRAME_BYTES; i += SAMPLE_BYTES) {
        uint8_t was[SAMPLE_BYTES];
        memcpy(was, bytes + i, sizeof was);
        memcpy(bytes + i, g_cap_fill + i, sizeof was);
        early += cap_frames_ready(bytes, g_cap_fill, FRAMES * FRAME_BYTES) != 0;
        for (int b = 0; b < SAMPLE_BYTES; b++) {
            bytes[i + b] ^= 1;
            kept += cap_frames_ready(bytes, g_cap_fill, FRAMES * FRAME_BYTES) == FRAMES;
            bytes[i + b] ^= 1;
        }
        memcpy(bytes + i, was, sizeof was);
    }
    check(!early && cap_frames_ready(bytes, g_cap_fill, FRAMES * FRAME_BYTES) == FRAMES, "  nor one the kernel counts while any of its samples hasn't come", "");
    check(kept == FRAMES * NCH * SAMPLE_BYTES, "  but a sample with two of its mark's three bytes has come", "");
    g_cap_bytes[0] = had_bytes;
    memcpy(tx, had_tx, sizeof had_tx);
    atomic_store(&g_cap_idx_of[fc & (CAP_MAP_N - 1)], had_idx);
    atomic_store(&g_cap_tag[0], had_tag);
    atomic_store(&g_io_running, had_running);
    atomic_store(&g_late_input, had_ehci);
    atomic_store(&g_cap_early_head, had_early);
    cap_prog_publish(0, 0);
    g_er_gen = 0;
}
