/*
 * test-panel-watch.m — `sl3panel watch` prints the box's state, then each report with what it says and what changed
 * (make paneltest).
 *
 * It builds the panel's own source with the driver's queue ('sl3q') and the box's replies replaced: each read of the
 * queue gives the next batch of made-up reports, laid out as docs/SL3-COMMANDS.md has them. No box, no CoreAudio.
 */
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
static OSStatus t_get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *sz, void *d);
#define AudioObjectGetPropertyData t_get
#define sl3h_command t_command
#define sl3h_get_controls t_controls
#define sl3h_version t_version
#define sl3h_find_device t_find
#define sl3h_set_controls t_set
#define sl3h_get_rate t_rate
#define main panel_main
#include "sl3panel.m"
#undef main

/* The stand-in box: its firmware, its control bytes (NULL: it doesn't answer), and the batches of reports to come. */
static uint8_t t_minor, t_c[SL3_CONTROLS_LEN], t_over[6];
static bool t_answers;
typedef struct { int n; uint8_t r[3][11]; } Batch;   /* n reports in one read; -1: the box has left */
static const Batch *t_batches;
static int t_nbatch, t_at;
static int t_wrote;                                  /* commands that aren't a read */

static bool t_gone;
AudioObjectID t_find(void) { return t_gone ? kAudioObjectUnknown : 1; }
bool t_set(AudioObjectID d, uint8_t f, uint8_t n, const uint8_t *v) { (void)d; (void)f; (void)n; (void)v; t_wrote++; return false; }
bool t_rate(AudioObjectID d, unsigned *hz) { (void)d; *hz = 48000; return true; }
bool t_version(AudioObjectID d, uint8_t *maj, uint8_t *min) { (void)d; *maj = 2; *min = t_minor; return t_answers; }
bool t_controls(AudioObjectID d, uint8_t *c) { (void)d; memcpy(c, t_c, sizeof t_c); return t_answers; }
bool t_command(AudioObjectID d, uint8_t *req, uint8_t *reply) {
    (void)d;
    if (req[0] != 0x35) t_wrote++;
    memset(reply, 0, SL3_REPORT);
    memcpy(reply + 5, t_over, sizeof t_over);
    return t_answers;
}
static OSStatus t_get(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *sz, void *d) {
    (void)o; (void)qs; (void)q; (void)sz;
    if (a->mSelector != 'sl3q') return -1;
    /* The first read registers the process: nothing in it. */
    static const Batch none = { 0 };
    const Batch *b = t_at > 0 && t_at <= t_nbatch ? &t_batches[t_at - 1] : &none;
    t_at++;
    if (b->n < 0) { t_gone = true; return -1; }
    CFMutableDataRef m = CFDataCreateMutable(NULL, 0);
    for (int i = 0; i < b->n; i++) {
        uint8_t full[SL3_REPORT] = { 0 };
        memcpy(full, b->r[i], sizeof b->r[i]);
        CFDataAppendBytes(m, full, sizeof full);
    }
    *(CFDataRef *)d = m;
    return noErr;
}

static int t_bad;
/* watch() with these batches: its lines but for the first, the times taken off, must be `want`, and its exit status `rc`. */
static void expect(const char *what, const Batch *b, int n, int rc, const char *want) {
    t_batches = b; t_nbatch = n; t_at = 0; t_wrote = 0; t_gone = false;
    fflush(stdout);
    int out = dup(1);
    FILE *f = tmpfile();
    if (out < 0 || !f) exit(2);
    dup2(fileno(f), 1);
    int got = watch(1, 0.02 * (n + 2));
    fflush(stdout);
    dup2(out, 1); close(out);
    char all[4096] = "", line[512];
    rewind(f);
    for (int i = 0; fgets(line, sizeof line, f); i++) {
        /* "HH:MM:SS.mmm  " */
        bool timed = strlen(line) > 14 && line[2] == ':' && line[5] == ':' && line[8] == '.';
        char *s = timed ? line + 14 : line, *e = s + strlen(s);
        while (e > s && (e[-1] == '\n' || e[-1] == ' ')) *--e = 0;
        if (i > 0) { strlcat(all, s, sizeof all); strlcat(all, "\n", sizeof all); }
    }
    fclose(f);
    if (strcmp(all, want) != 0 || got != rc || t_wrote) {
        t_bad++;
        printf("FAIL  %s: exit %d (want %d), %d commands that write; it printed:\n%swanted:\n%s", what, got, rc, t_wrote, all, want);
    }
}

int main(void) {
    /* 2.50, every deck on thru, the supply out; then each kind of report, and the supply in and out. */
    t_minor = 50; t_answers = true; t_c[2] = 1;
    static const Batch all[] = {
        { 1, { { 0x39, 0, 0, 0, 3, 1, 1, 1, 0 } } },
        { 1, { { 0x39, 0, 0, 0, 3, 1, 1, 1, 1 } } },
        { 2, { { 0x38, 0, 0, 0, 2, 1, 0, 1 }, { 0x38, 0, 0, 0, 2, 0, 0, 1 } } },
        { 1, { { 0x34, 0, 0, 0, 1, 0, 0, 1, 0, 0, 1 } } },
        { 1, { { 0x34, 0, 0, 0, 1 } } },
        { 1, { { 0x39, 0, 0, 0, 3, 1, 0, 0, 0 } } },
        { 1, { { 0x4F, 0, 0, 0, 0, 0, 0xAC, 0x44 } } },
        { 1, { { 0x77, 1, 2 } } },
    };
    expect("firmware 2.50", all, 8, 0,
        "power supply out  switches: AUX LINE, LEFT LINE, RIGHT PHONO  outputs: AUX thru, LEFT thru, RIGHT thru  overload: none\n"
        "39 00 00 00 03 01 01 01 00        power supply out  outputs: AUX USB audio (was thru), LEFT USB audio (was thru), RIGHT USB audio (was thru)\n"
        "39 00 00 00 03 01 01 01 01        power supply in (was out)  outputs: AUX USB audio, LEFT USB audio, RIGHT USB audio\n"
        "38 00 00 00 02 01 00 01           switches: AUX PHONO (was LINE), LEFT LINE, RIGHT PHONO\n"
        "38 00 00 00 02 00 00 01           switches: AUX LINE (was PHONO), LEFT LINE, RIGHT PHONO\n"
        "34 00 00 00 01 00 00 01 00 00 01  overload: flag 3, flag 6\n"
        "34 00 00 00 01 00 00 00 00 00 00  overload: none\n"
        "39 00 00 00 03 01 00 00 00        power supply out (was in)  outputs: AUX USB audio, LEFT thru (was USB audio), RIGHT thru (was USB audio)\n"
        "4F 00 00 00 00 00 AC 44           sample rate changed: 44100 Hz\n"
        "77 01 02 00 00 00 00 00 00 00 00 00 00 00 00 00  report type 77: NOT A KNOWN SL 3 REPORT\n");
    /* 2.31, the supply already in: its state is read once, and a line says no report will come for the supply. */
    t_minor = 31; t_c[2] = 0; t_c[8] = t_c[14] = t_c[20] = t_c[21] = 1; t_over[2] = 1;
    expect("firmware 2.31", NULL, 0, 0,
        "power supply in  switches: AUX LINE, LEFT LINE, RIGHT LINE  outputs: AUX USB audio, LEFT USB audio, RIGHT USB audio  overload: flag 3\n"
        "This box runs firmware 2.31, which doesn't report its power supply or thru: \"sl3panel status\" shows those.\n");
    /* No answer to the first reads: nothing is made up, and the first report has no "was". */
    t_answers = false;
    expect("no answer", all + 1, 1, 0,
        "(the box did not take the request for its state)\n"
        "39 00 00 00 03 01 01 01 01        power supply in  outputs: AUX USB audio, LEFT USB audio, RIGHT USB audio\n");
    /* The box leaves USB: it says so and stops. */
    t_answers = true; t_minor = 50; t_over[2] = 0;
    static const Batch gone[] = { { -1 } };
    expect("the box leaves", gone, 1, 3,
        "power supply in  switches: AUX LINE, LEFT LINE, RIGHT LINE  outputs: AUX USB audio, LEFT USB audio, RIGHT USB audio  overload: none\n"
        "Stopped at 0.0 s: the SL 3 went away.\n");
    if (t_bad) { printf("test-panel-watch: FAIL (%d of 4 cases)\n", t_bad); return 1; }
    printf("test-panel-watch: PASS (4 cases: each kind of report, firmware 2.31, no answer, the box leaving)\n");
    return 0;
}
