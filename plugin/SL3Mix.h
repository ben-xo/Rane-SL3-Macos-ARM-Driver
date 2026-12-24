/* SL3Mix.h: the SL 3's sample format, for the shared plugin/engine/samples.h (its samples both ways, and what the
   driver does to the clients' mix). SL3Device.m and the mix test (tools/test-mix.c, make mixtest) include this, so
   the format is set here only. The SL 3's samples are packed 24-bit integers, 3 bytes, low byte first, with no pad
   byte (docs/SL3-AUDIO-ENGINE.md). */
#pragma once
#define SAMPLE_FORMAT SAMPLE_S24
#include "engine/samples.h"
