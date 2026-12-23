// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * sl3dump — read the Rane SL 3's boot EEPROM (16 KiB) out of the RUNNING box over USB, and either
 * save it or verify it against an image. The reads go through the HAL driver's 'sl3h' passthrough
 * (tools/SL3Passthrough.h) while it holds the box.
 *
 *   sl3dump FILE.bin            dump the EEPROM to FILE.bin
 *   sl3dump --verify FILE.bin   read the EEPROM and compare it to FILE.bin (no write)
 *   sl3dump --help | --version  say what it does, or its version, and look for no box
 *
 * Mechanism: the firmware answers command 0x03 with 32 EEPROM bytes at a 16-bit address
 * (docs/SL3-COMMANDS.md). The firmware image fills 0x0000-0x38BF; the box keeps the phono
 * sensitivities at 0x3FC0-0x3FC2.
 *
 * Byte 0 is the FX2 boot byte: 0xC2 = boot the firmware, 0xC0 = come up with no firmware at the next
 * power-up. --verify compares as many bytes as FILE.bin holds (an EEPROM image from
 * extract-sl3-firmware.py, or a whole dump), except byte 0, which it reports separately, so an
 * image with either boot byte can be checked.
 *
 * This is a read-only diagnostic: a backup before any firmware operation, and an independent
 * check after one. Build: make dump
 */
#import <Foundation/Foundation.h>
#include <errno.h>
#import "SL3Passthrough.h"

/* Read the whole EEPROM into buf (SL3_EEPROM_SIZE bytes). Returns the number of blocks that
   failed after retries (0 = a clean dump). */
static int read_eeprom(AudioObjectID dev, uint8_t *buf) {
    int fails = 0;
    for (uint32_t addr = 0; addr < SL3_EEPROM_SIZE; addr += SL3_EEPROM_BLOCK) {
        if (!sl3h_eeprom_read(dev, (uint16_t)addr, buf + addr)) { fails++; if (fails <= 5) fprintf(stderr, "read failed at 0x%04x\n", addr); }
        if ((addr & 0xfff) == 0) { fprintf(stderr, "\r  reading %u/%u", addr, SL3_EEPROM_SIZE); fflush(stderr); }  /* every 4 KiB */
    }
    fprintf(stderr, "\r  read %u/%u bytes, %d failed block(s)\n", SL3_EEPROM_SIZE, SL3_EEPROM_SIZE, fails);
    return fails;
}

static void usage_to(FILE *out) {
    fprintf(out, "usage: sl3dump FILE.bin            dump the SL 3 EEPROM to FILE.bin\n"
                 "       sl3dump --verify FILE.bin   compare the EEPROM to FILE.bin\n"
                 "       sl3dump --help | --version\n");
}
/* A usage error: why, then the usage, on stderr; exit status 2. */
static int usage(const char *why) {
    fprintf(stderr, "sl3dump: %s\n\n", why);
    usage_to(stderr);
    return 2;
}
/* --help: what it does, the usage, and the exit statuses, on stdout. */
static void help(void) {
    printf("sl3dump: read the Rane SL 3's 16 KiB boot EEPROM over USB, through the driver, and save it or compare it\n"
           "with an image. It only reads: it never writes the box. The box must be running its firmware.\n"
           "\n");
    usage_to(stdout);
    printf("\n"
           "  --verify   compare instead of saving; byte 0 (the boot byte) is reported apart, so an image written\n"
           "             with either boot byte can be checked\n"
           "  --help     this\n"
           "  --version  the version of the driver sl3dump came with\n"
           "\n"
           "Exit status: 0 saved, or the EEPROM matches; 1 no box, a read failed or it differs; 2 bad arguments.\n");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        /* The arguments: nothing below runs until they are valid. */
        bool verify = false;
        const char *path = NULL;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) { help(); return 0; }
            else if (!strcmp(argv[i], "--version")) { printf("sl3dump %s\n", SL3_VERSION); return 0; }
            else if (!strcmp(argv[i], "--verify")) verify = true;
            else if (argv[i][0] == '-') return usage("unknown argument");
            else if (path) return usage("more than one file given");
            else path = argv[i];
        }
        if (!path) return usage("no file given");
#ifdef SL3DUMP_ARGS_ONLY
        /* The argument test's build (tools/test-sl3dump-args.sh): report what was parsed and stop, before any device
           is looked for. */
        printf("verify %d; file %s\n", verify, path);
        return 0;
#endif

        AudioObjectID dev = sl3h_find_device();
        if (dev == kAudioObjectUnknown) {
            fprintf(stderr, "SL 3 CoreAudio HAL driver not loaded (is the box connected and running firmware?)\n");
            return 1;
        }

        /* A partial read is not trustworthy, so bail if any block failed. */
        uint8_t *buf = malloc(SL3_EEPROM_SIZE);
        int fails = read_eeprom(dev, buf);
        if (fails) { fprintf(stderr, "dump is incomplete (%d failed block(s)); not trusting it\n", fails); free(buf); return 1; }

        const char *hdr = buf[0] == 0xC2 ? "bootable" : buf[0] == 0xC0 ? "NOT bootable: the box comes up with no firmware at the next power-up"
                                                                        : "invalid";
        printf("phono sensitivities (0x3FC0-2: Aux, Left, Right): %u %u %u\n", buf[0x3FC0], buf[0x3FC1], buf[0x3FC2]);
        if (verify) {
            NSData *img = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
            if (!img) { fprintf(stderr, "cannot read %s\n", path); free(buf); return 1; }
            if (img.length < 2 || img.length > SL3_EEPROM_SIZE) { fprintf(stderr, "%s is %lu bytes; expected up to %d\n", path, (unsigned long)img.length, SL3_EEPROM_SIZE); free(buf); return 1; }
            const uint8_t *want = img.bytes;
            int diffs = 0, first = -1;
            for (int i = 1; i < (int)img.length; i++)   /* byte 0 is reported below */
                if (buf[i] != want[i]) { if (first < 0) first = i; diffs++; }
            if (diffs == 0) printf("VERIFY OK — the EEPROM matches %s (%lu bytes)\n", path, (unsigned long)img.length);
            else printf("VERIFY FAILED — %d byte(s) differ, first at 0x%04x (EEPROM 0x%02x, image 0x%02x)\n",
                        diffs, first, buf[first], want[first]);
            printf("boot byte (byte 0): 0x%02x, %s\n", buf[0], hdr);
            free(buf);
            return diffs ? 1 : 0;
        }

        /* Write it; fwrite may leave the last of it in stdio's buffer: write that out, have the system
           put the file on the disk, and close it, each checked, before the dump counts as written. */
        int err = 0;
        FILE *f = fopen(path, "wb");
        if (!f) err = errno;
        else {
            if (fwrite(buf, 1, SL3_EEPROM_SIZE, f) != SL3_EEPROM_SIZE || fflush(f) != 0 || fsync(fileno(f)) != 0)
                err = errno ? errno : EIO;
            if (fclose(f) != 0 && !err) err = errno ? errno : EIO;
        }
        /* A failed dump is removed, so a short file is never taken for one. */
        if (err) {
            if (f) unlink(path);
            fprintf(stderr, "cannot write %s (%s)\n", path, strerror(err));
            free(buf);
            return 1;
        }
        printf("wrote %s (%d bytes); boot byte 0x%02x, %s\n", path, SL3_EEPROM_SIZE, buf[0], hdr);
        free(buf);
        return 0;
    }
}
