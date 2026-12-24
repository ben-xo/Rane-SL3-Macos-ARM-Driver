/*
 * test-panel-peaks.m — the SL 3's sl3panel against the shared stream test (tools/test-panel-peaks.inc.m, which says what
 * it covers; make paneltest).
 */
#define PANEL_SOURCE "sl3panel.m"
/* The input pairs, as sl3panel's stream prints them. */
static const char *const pair_names[] = { "AUX", "LEFT", "RIGHT" };
#include "test-panel-peaks.inc.m"
