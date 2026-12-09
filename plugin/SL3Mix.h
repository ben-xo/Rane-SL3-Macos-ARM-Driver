/* SL3Mix.h: what the driver does to the clients' mix before it goes to the box, kept apart from
   SL3Device.m so a host test (tools/test-mix.c, make mixtest) can check it without a box.
   - mix_mute_non_audio: a channel's samples in one IO buffer are silenced if any of them isn't audio.
   - mix_to_s24: one float sample to the box's packed 24-bit sample, clipped to full scale. */
#pragma once
#include <math.h>
#include <stddef.h>
#include <stdint.h>

/* The largest sample magnitude taken as audio: +24 dBFS. Overs up to it are a client's real audio,
   clipped to full scale by mix_to_s24 as before. Beyond it, or not a number at all, is data that isn't
   audio: Serato DJ Pro 2.5.5, left running across a sample rate change, has written values around 1e34
   (seen on the SL 4, whose SAMPLE RATE switch changes it), which clipping turns into a full-scale buzz. */
#define MIX_MAX_AUDIO 16.0f

/* Silence each channel of an interleaved buffer (frames x nch) in which any sample is not finite or
   beyond MIX_MAX_AUDIO, for this buffer. The whole channel, not just the bad samples: data that isn't
   audio has values of every size, and the ones under the limit would still crackle. Returns the number
   of samples that weren't audio (0 = the buffer is untouched). */
static inline uint32_t mix_mute_non_audio(float *buf, uint32_t frames, int nch) {
    uint32_t bad_total = 0;
    for (int c = 0; c < nch; c++) {
        uint32_t bad = 0;
        for (uint32_t f = 0; f < frames; f++)
            if (!(fabsf(buf[(size_t)f * nch + c]) <= MIX_MAX_AUDIO)) bad++;   /* NaN fails <= too */
        if (bad) {
            for (uint32_t f = 0; f < frames; f++) buf[(size_t)f * nch + c] = 0.0f;
            bad_total += bad;
        }
    }
    return bad_total;
}

/* One sample to the box's 24-bit sample (the low 24 bits of the result, sent as 3 bytes, low byte
   first): clipped to [-1, 1]. NaN becomes 0: lrintf of NaN is unspecified in C (0 on Apple Silicon,
   LONG_MIN on Intel, whose low 24 bits are 0, but nothing promises either). */
static inline int32_t mix_to_s24(float v) {
    if (v > 1.0f) v = 1.0f;
    else if (v < -1.0f) v = -1.0f;
    else if (isnan(v)) v = 0.0f;
    return (int32_t)lrintf(v * 8388607.0f);
}
