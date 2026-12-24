/*
 * test-model-uids.c — the SL 3's UIDs against its last release's (tools/test-model-uids.inc.c says what it checks).
 */
#include "SL3Models.h"
#define DRIVER_ID SL3_DRIVER_ID
/* As the SL 3's driver 1.5.0 gives them (plugin/SL3Device.m, kAudioDevicePropertyDeviceUID and ModelUID). */
static const char *const kReleased[][2] = {
    { "com.rane.sl3.hal.device", "com.rane.sl3.hal.model" },
};
#include "test-model-uids.inc.c"
