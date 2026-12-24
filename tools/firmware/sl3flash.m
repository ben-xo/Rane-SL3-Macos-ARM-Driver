// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * sl3flash — write the Rane SL 3's firmware into its boot EEPROM over USB.
 *
 *   sl3flash --update | --check | --backup-only [--firmware DIR] [--force] [--yes] [--wait SECONDS] [--blank-fx2]
 *
 *   Exactly one action. With none, sl3flash prints its usage and does nothing: it never writes the box
 *   unless asked to by name. --help (or -h) and --version print and exit at once, whatever else is given.
 *     --update        write the firmware into the box's EEPROM if it doesn't already hold it
 *     --check         check the images and the box (and compare its EEPROM with the image) and
 *                     say what --update would do, without changing anything; --dry-run is the same
 *     --backup-only   save the EEPROM to sl3-eeprom-backup-<date>.bin. It never writes the EEPROM. A
 *                     running box is only read; a box with no firmware first has Rane's bootstrap loaded
 *                     into its RAM, after a typed "yes", to read the EEPROM, and runs it until it is
 *                     power-cycled. Needs no final image
 *   Options, with any action:
 *     --firmware DIR  directory holding the firmware images (*.bin, recognised by content);
 *                     default: /Library/Audio/Plug-Ins/HAL/SL3Device.firmware
 *     --wait SECONDS  wait up to this long for a box to be connected
 *     --blank-fx2     also take a Cypress FX2 with a blank EEPROM (04b4:8613) as the SL 3: any
 *                     other device built on a blank FX2 (a logic analyser, say) shows up the same
 *   Options for the actions that can change the box's state: --update, and --backup-only, which loads
 *   the bootstrap into the RAM of a box with no firmware (and writes nothing to its EEPROM):
 *     --force         rewrite the EEPROM even if it already holds the image, or holds newer
 *                     firmware than the image; write a final image older than Rane's last (2.50); and
 *                     write a final image, or load a bootstrap, that is not one of Rane's known builds
 *                     (it must still pass every other check)
 *     --yes           don't ask before changing the box (without it, sl3flash asks for a typed "yes",
 *                     and changes nothing when there is no terminal to ask on)
 *
 *   The last line printed is the verdict, whole: what was done, what --update would do, or why it stopped.
 *   Exit status: 0 done, or nothing to do; 1 failed; 2 bad arguments (no action included); 3
 *   (--check only) the box needs writing.
 *
 * The SL 3 is a Cypress EZ-USB FX2 (8051) whose firmware — the 8051's code and the program for the
 * box's DSP — lives in an I2C EEPROM (docs/SL3-COMMANDS.md, "Firmware storage and update"). Byte 0 of
 * the EEPROM is the FX2 boot byte: 0xC2 boots the firmware; 0xC0 gives the FX2 only the USB
 * identity, so the box comes up as the EZ-USB's default device under the SL 3's IDs, with no
 * strings and no audio. An FX2 with a blank EEPROM enumerates as Cypress's 04b4:8613.
 *
 * Programming takes four commands on the box's EP1 command interface: 0x17 marks the EEPROM not
 * bootable, 0x02 writes 32-byte blocks (each reply carries the block read back), 0x03 reads blocks,
 * 0x16 marks the EEPROM bootable and restarts the box. The running firmware implements them, and so
 * does Rane's bootstrap, a small EEPROM writer:
 *
 *   - a running box is programmed directly;
 *   - a box with no firmware first has the bootstrap loaded into its RAM over EP0 with the EZ-USB
 *     0xA0 vendor request ("stage 1"). The bootstrap then enumerates exactly like a running box
 *     (it answers 0x01 with 2.25, where the firmware answers 2.50) and is programmed the same way.
 *
 * The commands go through the HAL driver's 'sl3h' passthrough (tools/SL3Passthrough.h): the driver
 * holds the EP1 interface of a running box, and of the bootstrap, which looks the same to it. So the
 * driver must be installed, and no other 'sl3h' client (sl3panel, the control panel, Serato) may run
 * during a flash. Stage 1 opens the box directly (no root needed); the driver never opens a box with
 * no firmware.
 *
 * Only the image's 0x38C0 bytes are written, from address 0. The box keeps the phono sensitivities
 * at 0x3FC0-0x3FC2, beyond the image, and they are left as they are. Before anything is written, the
 * whole EEPROM (16 KiB) is saved to sl3-eeprom-backup-<date>.bin in the current directory.
 *
 * The box is looked for first, then the images are checked, before anything that can change the box.
 * The EEPROM is read before anything is written to it. If it already holds the image, a running box
 * is left alone and a box running the bootstrap is only marked bootable again (0x16), unless --force
 * is given. A box running newer firmware than the image, or running the bootstrap with a newer one of
 * Rane's builds in its EEPROM, is left alone too, unless --force is given. Before it
 * loads the bootstrap or changes the EEPROM, sl3flash says what it will do and asks for a typed
 * "yes" (--yes skips the question; --backup-only on a running box doesn't ask). Otherwise
 * every block is written and checked against its read-back, and then the whole image range is read
 * again and compared with the image before 0x16 makes it bootable. If anything fails before 0x16,
 * byte 0 stays 0xC0: a running box keeps working until it is power-cycled, then comes up with no
 * firmware, and running sl3flash --update again finishes the job.
 *
 * The images come from the user's own copy of Rane's driver (tools/firmware/extract-sl3-firmware.py);
 * they are not distributed with this project. Build: make flash
 */
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOUSBHost/IOUSBHost.h>
#import <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#import "SL3Passthrough.h"

/* ---- the FX2 and Rane's EEPROM protocol, the same in every FX2-based Rane box ---- */

#define FX2_DEFAULT_VID  0x04b4
#define FX2_DEFAULT_PID  0x8613

#define FX2_CPUCS    0xE600   /* CPU control/status: bit 0 = 8051 in reset */
#define FX2_REQ_RAM  0xA0     /* EZ-USB vendor request: RAM read/write */
#define RAM_CHUNK    32

#define OP_FINALIZE  0x16
#define OP_BEGIN     0x17
#define HDR_BOOT     0xC2     /* EEPROM byte 0: boot the firmware */
#define HDR_NOBOOT   0xC0     /* EEPROM byte 0: USB identity only (no firmware runs) */

#define RANE_HDR     0x40     /* header in front of the EEPROM contents in the final image */

#define EXIT_WOULD_WRITE 3

/* ---- the SL 3: everything in this file that is particular to the box ----
   The EEPROM size and the passthrough's calls come from tools/SL3Passthrough.h; the IDs a final image
   must carry are checked in load_images. */

#define SL3_VID          0x1cc5
#define SL3_PID          0x0001
#define IMAGE_LEN        0x38C0   /* EEPROM bytes the final image holds (the phono sensitivities at 0x3FC0 are beyond it) */

static const char *kDefaultDir = "/Library/Audio/Plug-Ins/HAL/SL3Device.firmware";
#define BACKUP_NAME      "sl3-eeprom-backup-%Y%m%d-%H%M%S.bin"   /* strftime format */

/* Rane's known SL 3 builds, by the SHA-256 of the image file as tools/firmware/extract-sl3-firmware.py
   writes it (the extractor checks the same hashes): the final image of firmware 2.50 (Rane's driver
   2.0.1f2), and its bootstrap. Anything else is written (or run) only with --force.
   eeprom_sha256 is that of the image's EEPROM contents (the file after its 0x40-byte header, the
   IMAGE_LEN bytes from EEPROM address 0, boot byte 0xC0), which tells the firmware a box on the bootstrap
   has in its EEPROM. */
static const struct { const char *image_sha256, *eeprom_sha256; uint8_t maj, min; } kKnownFinals[] = {
    { "baabe452a65a4eceaff02189ea82c6d91b60bb82a626df4ebdf996b6d9f0e335",
      "e45e8e6ca7715f3c8c6d5a20116a871e8c1b1cd816199902139769e1ec746446", 2, 50 },
};
static const char *kKnownBootstrapSHA256 = "b2bb84e4c5bb0da2726221a7bceb28e84a9806835f799369c71b562eb40b3c31";
/* The newest of them (major << 8 | minor): the firmware an SL 3 should run. */
static uint16_t best_final(void) {
    uint16_t v = 0;
    for (size_t i = 0; i < sizeof kKnownFinals / sizeof kKnownFinals[0]; i++)
        if ((kKnownFinals[i].maj << 8 | kKnownFinals[i].min) > v) v = (uint16_t)(kKnownFinals[i].maj << 8 | kKnownFinals[i].min);
    return v;
}

/* ---- end of the SL 3's values ---- */

/* ---- firmware images ---- */

/* The final image is a 0x40-byte Rane header — "Copyright 20?? Rane Corporation", the firmware
   version at 0x27/0x28, the payload length at 0x38 and its CRC-32 at 0x3C (both big-endian) —
   followed by the EEPROM contents. */
static bool is_final_image(NSData *d) { return d.length > RANE_HDR && memcmp(d.bytes, "Copyright 20", 12) == 0; }

/* The bootstrap is raw 8051 code loaded at address 0; it starts with an LJMP (0x02). */
static bool is_bootstrap_image(NSData *d) { return d.length > 3 && d.length <= 0x4000 && ((const uint8_t *)d.bytes)[0] == 0x02; }

static uint32_t be32(const uint8_t *p) { return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3]; }

/* The SHA-256 of n bytes, as lower-case hex. */
static void sha256_hex(const void *p, size_t n, char out[2 * CC_SHA256_DIGEST_LENGTH + 1]) {
    uint8_t d[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(p, (CC_LONG)n, d);
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) snprintf(out + 2 * i, 3, "%02x", d[i]);
}

static uint32_t crc32_std(const uint8_t *p, size_t n) {
    uint32_t c = 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) { c ^= p[i]; for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u))); }
    return c ^ 0xFFFFFFFFu;
}

typedef struct { NSData *data; NSString *name; bool known; } image_t;   /* known: one of Rane's builds */

/* Keep the first candidate for a slot; a second one with different contents is ambiguous. */
static bool take(image_t *slot, NSData *x, NSString *f, const char *kind) {
    if (slot->data && ![slot->data isEqualToData:x]) {
        printf("both %s and %s look like the %s image; leave only one\n", slot->name.UTF8String, f.UTF8String, kind);
        return false;
    }
    if (!slot->data) { slot->data = x; slot->name = f; }
    return true;
}

/* Whether the bootstrap, if there is one, is Rane's known build (kKnownBootstrapSHA256), and say so. */
static void check_bootstrap(image_t *boot) {
    if (!boot->data) return;
    char hex[2 * CC_SHA256_DIGEST_LENGTH + 1];
    sha256_hex(boot->data.bytes, boot->data.length, hex);
    boot->known = !strcmp(hex, kKnownBootstrapSHA256);
    printf("bootstrap   %s: %lu bytes, %s\n", boot->name.UTF8String, (unsigned long)boot->data.length,
           boot->known ? "Rane's known build" : "NOT Rane's known build");
}

/* Pick the final image and the bootstrap out of DIR. Other .bin files (EEPROM dumps and backups,
   the EEPROM image) are ignored. The bootstrap is checked whether or not there is a final image:
   --backup-only needs only the bootstrap. */
static bool load_images(const char *dir, image_t *final, image_t *boot) {
    NSString *d = [NSString stringWithUTF8String:dir];
    NSArray *files = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:d error:nil] sortedArrayUsingSelector:@selector(compare:)];
    if (!files) { printf("cannot read the firmware directory %s\n", dir); return false; }
    for (NSString *f in files) {
        if (![f.pathExtension isEqualToString:@"bin"]) continue;
        NSData *x = [NSData dataWithContentsOfFile:[d stringByAppendingPathComponent:f]];
        if (is_final_image(x)     && !take(final, x, f, "final"))     return false;
        if (is_bootstrap_image(x) && !take(boot,  x, f, "bootstrap")) return false;
    }
    if (!final->data) {
        printf("no final firmware image (\"Copyright 20.. Rane Corporation\" header) in %s\n", dir);
        check_bootstrap(boot);
        return false;
    }

    /* The header's length and CRC, the SL 3's IDs, and the identity the box forces into EEPROM
       bytes 0-4 whenever block 0 is written (the image must hold the same, or the read-back would
       never match). */
    const char *name = final->name.UTF8String;
    const uint8_t *img = final->data.bytes;
    uint32_t plen = be32(img + 0x38), pcrc = be32(img + 0x3C);
    if (plen != IMAGE_LEN || final->data.length != RANE_HDR + plen) {
        printf("%s: payload is %u bytes (file %lu bytes); expected the SL 3's 0x%x\n",
               name, plen, (unsigned long)final->data.length, IMAGE_LEN);
        return false;
    }
    uint32_t crc = crc32_std(img + RANE_HDR, plen);
    if (crc != pcrc) { printf("%s: CRC %08x does not match its header (%08x)\n", name, crc, pcrc); return false; }
    static const uint8_t ids[6] = { 0x01, 0x1C, 0xC5, 0x00, 0x01, 0x00 };   /* header 0x20: VID, PID */
    static const uint8_t ident[5] = { HDR_NOBOOT, 0xC5, 0x1C, 0x01, 0x00 };
    if (memcmp(img + 0x20, ids, sizeof ids) != 0 || memcmp(img + RANE_HDR, ident, sizeof ident) != 0) {
        printf("%s: not an SL 3 image (VID/PID 1CC5/0001 in its header and its EEPROM identity)\n", name);
        return false;
    }
    /* Rane's known builds, by SHA-256 (kKnownFinals, kKnownBootstrapSHA256). */
    char hex[2 * CC_SHA256_DIGEST_LENGTH + 1];
    sha256_hex(img, final->data.length, hex);
    for (size_t i = 0; i < sizeof kKnownFinals / sizeof kKnownFinals[0]; i++)
        if (!strcmp(hex, kKnownFinals[i].image_sha256)) final->known = true;
    printf("final image %s: firmware %u.%02u, CRC %08x, %s\n", name, img[0x27], img[0x28], pcrc,
           final->known ? "a known Rane build" : "NOT a known Rane build (it passes the checks above)");
    check_bootstrap(boot);
    return true;
}

/* The firmware version in an EEPROM whose image range holds one of Rane's known builds, with either
   boot byte (0xC2 or 0xC0, the only byte that differs between a bootable box and one with no firmware
   running); false for anything else, a part-written EEPROM included. */
static bool eeprom_version(const uint8_t *eeprom, uint8_t *maj, uint8_t *min) {
    uint8_t *copy = malloc(IMAGE_LEN);
    memcpy(copy, eeprom, IMAGE_LEN);
    copy[0] = HDR_NOBOOT;
    char hex[2 * CC_SHA256_DIGEST_LENGTH + 1];
    sha256_hex(copy, IMAGE_LEN, hex);
    free(copy);
    for (size_t i = 0; i < sizeof kKnownFinals / sizeof kKnownFinals[0]; i++)
        if (!strcmp(hex, kKnownFinals[i].eeprom_sha256)) { *maj = kKnownFinals[i].maj; *min = kKnownFinals[i].min; return true; }
    return false;
}

/* ---- the box on USB ---- */

typedef struct { io_service_t svc; int vid; bool firmware; uint64_t id; } box_t;

/* A device with the SL 3's IDs is running firmware (its own, or the bootstrap) if its descriptors
   carry strings: the EZ-USB's default device has none. */
static bool svc_has_strings(io_service_t s) {
    CFTypeRef name = IORegistryEntryCreateCFProperty(s, CFSTR("USB Product Name"), kCFAllocatorDefault, 0);
    if (!name) return false;
    CFRelease(name);
    return true;
}

static int find_vid_pid(int vid, int pid, box_t *out, int n, int max) {
    CFMutableDictionaryRef m = IOServiceMatching(kIOUSBHostDeviceClassName);   /* the entry the driver opens (find_box_service) */
    CFNumberRef vn = CFNumberCreate(NULL, kCFNumberIntType, &vid), pn = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    CFDictionarySetValue(m, CFSTR(kUSBVendorID), vn);
    CFDictionarySetValue(m, CFSTR(kUSBProductID), pn);
    CFRelease(vn); CFRelease(pn);
    io_iterator_t it = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, m, &it) != KERN_SUCCESS) return n;
    io_service_t s;
    while ((s = IOIteratorNext(it))) {
        if (n == max) { IOObjectRelease(s); continue; }
        out[n].svc = s;
        out[n].vid = vid;
        out[n].firmware = vid == SL3_VID && svc_has_strings(s);
        IORegistryEntryGetRegistryEntryID(s, &out[n].id);
        n++;
    }
    IOObjectRelease(it);
    return n;
}

/* Every attached SL 3, with or without firmware, plus any FX2 with a blank EEPROM. */
static int find_boxes(box_t *out, int max) {
    int n = find_vid_pid(SL3_VID, SL3_PID, out, 0, max);
    return find_vid_pid(FX2_DEFAULT_VID, FX2_DEFAULT_PID, out, n, max);
}

static void release_boxes(box_t *b, int n) { for (int i = 0; i < n; i++) IOObjectRelease(b[i].svc); }

/* ---- stage 1: load the bootstrap into RAM over EP0 ---- */

static bool fx2_request(IOUSBHostDevice *dev, uint8_t type, uint16_t value, NSMutableData *buf, const char *what) {
    IOUSBDeviceRequest r = { .bmRequestType = type, .bRequest = FX2_REQ_RAM, .wValue = value, .wIndex = 0, .wLength = (uint16_t)buf.length };
    NSError *e = nil; NSUInteger n = 0;
    if (![dev sendDeviceRequest:r data:buf bytesTransferred:&n completionTimeout:2.0 error:&e] || n != buf.length) {
        printf("%s (wValue 0x%04x): control transfer failed: %s (%lu/%lu bytes)\n", what, value,
               e ? e.localizedDescription.UTF8String : "short transfer", (unsigned long)n, (unsigned long)buf.length);
        return false;
    }
    return true;
}

/* Halt the 8051, write the bootstrap into RAM and read it back, then let the 8051 run it. */
static bool stage1(io_service_t svc, NSData *boot) {
    dispatch_queue_t q = dispatch_queue_create("sl3flash.stage1", DISPATCH_QUEUE_SERIAL);
    NSError *e = nil;
    IOUSBHostDevice *dev = nil;
    for (int attempt = 0; attempt < 10 && !dev; attempt++) {   /* in case another client is just letting go */
        dev = [[IOUSBHostDevice alloc] initWithIOService:svc options:IOUSBHostObjectInitOptionsNone queue:q error:&e interestHandler:nil];
        if (!dev) usleep(300000);
    }
    if (!dev) { printf("cannot open the box: %s\n", e.localizedDescription.UTF8String); return false; }

    const uint8_t *img = boot.bytes;
    size_t len = boot.length;
    bool ok = false;
    /* The requests' buffers, from the device's ioDataWithCapacity: (kernel memory the controller uses
       without bouncing; AGENTS.md, "Platform lessons"). Its length is fixed, and each request's wLength
       is its buffer's length (fx2_request), so each buffer is exactly one request's size: one byte for
       CPUCS, one RAM_CHUNK reused for every full chunk, and one for the image's last chunk if shorter. */
    size_t tail = len % RAM_CHUNK;
    NSMutableData *one = [dev ioDataWithCapacity:1 error:&e];
    NSMutableData *chunk = [dev ioDataWithCapacity:RAM_CHUNK error:&e];
    NSMutableData *last = tail ? [dev ioDataWithCapacity:tail error:&e] : nil;
    if (!one || !chunk || (tail && !last)) { printf("cannot allocate the requests' buffers: %s\n", e.localizedDescription.UTF8String); goto done; }
    /* Halt the 8051. */
    ((uint8_t *)one.mutableBytes)[0] = 1;
    if (!fx2_request(dev, 0x40, FX2_CPUCS, one, "halt 8051")) goto done;
    /* Write the bootstrap into RAM, a chunk at a time. */
    for (size_t off = 0; off < len; off += RAM_CHUNK) {
        size_t n = (len - off < RAM_CHUNK) ? len - off : RAM_CHUNK;
        NSMutableData *d = n == RAM_CHUNK ? chunk : last;
        memcpy(d.mutableBytes, img + off, n);
        if (!fx2_request(dev, 0x40, (uint16_t)off, d, "write RAM")) goto done;
    }
    /* Read it back and compare. */
    for (size_t off = 0; off < len; off += RAM_CHUNK) {
        size_t n = (len - off < RAM_CHUNK) ? len - off : RAM_CHUNK;
        NSMutableData *d = n == RAM_CHUNK ? chunk : last;
        memset(d.mutableBytes, 0, n);
        if (!fx2_request(dev, 0xC0, (uint16_t)off, d, "read RAM")) goto done;
        if (memcmp(d.bytes, img + off, n) != 0) { printf("bootstrap RAM verify failed at 0x%04zx\n", off); goto done; }
    }
    printf("bootstrap written to RAM and verified; starting it\n");
    ((uint8_t *)one.mutableBytes)[0] = 0;
    if (!fx2_request(dev, 0x40, FX2_CPUCS, one, "run 8051"))
        printf("(the run request did not complete cleanly; the box may already be restarting)\n");
    ok = true;
done:
    /* Release the buffers before their device goes. */
    one = chunk = last = nil;
    [dev destroy];
    return ok;
}

/* ---- the EEPROM, through the driver ---- */

/* Poll command 0x01 until the box answers through the driver. The driver lists its device only
   once it has opened a box, so the device is looked up again each time. */
static bool wait_for_answer(AudioObjectID *hal, double seconds, uint8_t *maj, uint8_t *min) {
    for (int i = 0; i < (int)(seconds * 4); i++) {
        *hal = sl3h_find_device();
        if (*hal != kAudioObjectUnknown && sl3h_version(*hal, maj, min)) return true;
        usleep(250000);
    }
    return false;
}

static bool read_eeprom(AudioObjectID hal, uint8_t *buf, uint32_t len, const char *what) {
    printf("%s", what); fflush(stdout);
    for (uint32_t a = 0; a < len; a += SL3_EEPROM_BLOCK) {
        if (!sl3h_eeprom_read(hal, (uint16_t)a, buf + a)) { printf("\nEEPROM read failed at 0x%04x\n", a); return false; }
        if ((a & 0xFFF) == 0) { printf("."); fflush(stdout); }
    }
    printf(" done\n");
    return true;
}

/* The whole EEPROM, before anything is written, into sl3-eeprom-backup-<date>.bin here. */
static bool save_backup(const uint8_t *eeprom) {
    char name[64];
    time_t t = time(NULL);
    strftime(name, sizeof name, BACKUP_NAME, localtime(&t));
    /* Write it; fwrite may leave the last of it in stdio's buffer: write that out, have the system put
       the file on the disk, and close it, each checked, before the backup counts as saved. */
    int err = 0;
    FILE *f = fopen(name, "wb");
    if (!f) err = errno;
    else {
        if (fwrite(eeprom, 1, SL3_EEPROM_SIZE, f) != SL3_EEPROM_SIZE || fflush(f) != 0 || fsync(fileno(f)) != 0)
            err = errno ? errno : EIO;
        if (fclose(f) != 0 && !err) err = errno ? errno : EIO;
    }
    /* A failed backup is removed, so a short file is never taken for one. */
    if (err) {
        if (f) unlink(name);
        printf("cannot write the EEPROM backup %s (%s); nothing written to the box\n", name, strerror(err));
        return false;
    }
    printf("saved the EEPROM as it was to %s\n", name);
    return true;
}

/* 0x17, then every block written and checked against the box's own read-back, then the whole image
   range read again and compared with the image. Leaves byte 0 at 0xC0 (not bootable). */
static bool program(AudioObjectID hal, const uint8_t *pay) {
    uint8_t req[SL3_REPORT] = { OP_BEGIN }, reply[SL3_REPORT];
    if (!sl3h_command(hal, req, reply)) { printf("begin (0x17) was not acknowledged; nothing written\n"); return false; }
    printf("EEPROM marked not bootable (0x17); writing 0x%x bytes", IMAGE_LEN);
    fflush(stdout);
    for (uint32_t a = 0; a < IMAGE_LEN; a += SL3_EEPROM_BLOCK) {
        uint8_t rb[SL3_EEPROM_BLOCK];
        if (!sl3h_eeprom_write(hal, (uint16_t)a, pay + a, rb)) { printf("\nwrite failed at 0x%04x\n", a); return false; }
        if (memcmp(rb, pay + a, SL3_EEPROM_BLOCK) != 0) { printf("\nwrite at 0x%04x read back different bytes\n", a); return false; }
        if ((a & 0xFFF) == 0) { printf("."); fflush(stdout); }
    }
    printf(" done\n");

    uint8_t *buf = malloc(IMAGE_LEN);
    bool ok = read_eeprom(hal, buf, IMAGE_LEN, "re-reading the image range");
    if (ok) {
        for (uint32_t i = 0; i < IMAGE_LEN; i++) {
            if (buf[i] != pay[i]) {
                printf("verify failed at 0x%04x: image %02x, EEPROM %02x\n", i, pay[i], buf[i]);
                ok = false;
                break;
            }
        }
    }
    free(buf);
    if (ok) printf("EEPROM matches the image\n");
    return ok;
}

/* 0x16, then wait for the box to drop off the bus and come back running the image's firmware. Prints
   the verdict. */
static bool finalize(AudioObjectID hal, const uint8_t *final_hdr) {
    box_t b[4];
    int n = find_boxes(b, 4);
    uint64_t old_id = n ? b[0].id : 0;
    release_boxes(b, n);

    uint8_t req[SL3_REPORT] = { OP_FINALIZE }, reply[SL3_REPORT];
    if (sl3h_command(hal, req, reply)) printf("EEPROM marked bootable (0x16); the box is restarting\n");
    else printf("0x16 was not acknowledged; waiting to see whether the box restarts anyway\n");

    /* The box disconnects, waits 1 s, resets, boots its firmware and DSP, then enumerates again. */
    bool back = false;
    for (int i = 0; i < 300 && !back; i++) {
        usleep(100000);
        n = find_boxes(b, 4);
        for (int k = 0; k < n; k++) {
            if (b[k].id == old_id) continue;
            if (b[k].firmware) back = true;
            else { printf("the box restarted with no firmware running\n"); release_boxes(b, n); return false; }
        }
        release_boxes(b, n);
    }
    if (!back) { printf("the box did not come back within 30 s\n"); return false; }

    uint8_t maj, min;
    if (!wait_for_answer(&hal, 15, &maj, &min)) { printf("the box is back but does not answer through the driver\n"); return false; }
    if (maj != final_hdr[0x27] || min != final_hdr[0x28]) {
        printf("the box is running firmware %u.%02u, not the image's %u.%02u\n", maj, min, final_hdr[0x27], final_hdr[0x28]);
        return false;
    }
    printf("done: the box is running firmware %u.%02u\n", maj, min);
    return true;
}

/* Ask before changing the box: a typed "yes", or --yes; never without a terminal to ask on. */
static bool confirm(bool yes) {
    if (yes) return true;
    if (!isatty(STDIN_FILENO)) { printf("not asking without a terminal: run again with --yes to go ahead\n"); return false; }
    printf("type yes to go ahead: ");
    fflush(stdout);
    char line[16] = {0};
    if (!fgets(line, sizeof line, stdin)) return false;
    return strncmp(line, "yes", 3) == 0;
}

/* ---- main ---- */

/* The usage: the three actions first, since one must be named. */
static void usage_to(FILE *out, const char *argv0) {
    fprintf(out,
        "usage: %s --update | --check | --backup-only [options]\n"
        "       %s --help | --version\n"
        "actions (exactly one; with none, nothing is done):\n"
        "  --update        write Rane's firmware into the SL 3's EEPROM, if it doesn't already hold it\n"
        "                  (saves the EEPROM first, and asks before writing)\n"
        "  --check         check the images and the box, and say what --update would do; changes nothing\n"
        "                  (--dry-run is the same)\n"
        "  --backup-only   save the EEPROM to sl3-eeprom-backup-<date>.bin; never writes the EEPROM. A running\n"
        "                  box is only read; a box with no firmware first has Rane's bootstrap loaded into\n"
        "                  its RAM to read it (asks first)\n"
        "options, with any action: --firmware DIR, --wait SECONDS, --blank-fx2\n"
        "options with --update or --backup-only (the actions that can change the box's state): --force, --yes\n", argv0, argv0);
}
/* A usage error: why, then the usage, on stderr; exit status 2. */
static int usage(const char *argv0, const char *why) {
    fprintf(stderr, "%s: %s\n\n", argv0, why);
    usage_to(stderr, argv0);
    return 2;
}
/* --help: what it does, the usage, each option, and the exit statuses, on stdout. */
static void help(const char *argv0) {
    printf("sl3flash: write the Rane SL 3's firmware into its boot EEPROM over USB, through the driver.\n"
           "\n"
           "It saves the EEPROM before writing, checks every image before it is sent, and verifies the whole EEPROM\n"
           "before it marks the firmware bootable. A box left with no firmware can be written again; a box that no\n"
           "longer enumerates needs the EEPROM written directly, with a SOIC-8 clip and a programmer.\n"
           "\n");
    usage_to(stdout, argv0);
    printf("\n"
           "  (no action)     nothing: sl3flash changes the box only when told to by name\n"
           "  --firmware DIR  the directory holding the firmware images (*.bin, recognised by content); the default\n"
           "                  is %s\n"
           "  --wait SECONDS  wait up to this long for a box to be connected\n"
           "  --blank-fx2     also take a Cypress FX2 with a blank EEPROM (04b4:8613) as the SL 3\n"
           "  --force         rewrite the EEPROM even if it already holds the image or newer firmware, write an image\n"
           "                  older than Rane's last, and take one that isn't one of Rane's known builds (it must\n"
           "                  pass every other check)\n"
           "  --yes           don't ask before changing the box\n"
           "  --help          this\n"
           "  --version       the version of the driver sl3flash came with\n"
           "\n"
           "Images come from your own copy of Rane's driver: tools/firmware/extract-sl3-firmware.py. Exit status:\n"
           "0 done, or nothing to do; 1 failed; 2 bad arguments (no action included); 3 (--check) the box needs\n"
           "writing. See tools/firmware/README.md.\n", kDefaultDir);
}

int main(int argc, char **argv) {
  @autoreleasepool {
    /* The arguments: exactly one action, and the options that go with it. Nothing below runs until
       they are valid, so a mistyped or missing action never reaches the box. */
    const char *dir = kDefaultDir;
    bool check = false, force = false, yes = false, blank_ok = false, backup_only = false;
    int actions = 0, waitsecs = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) { help(argv[0]); return 0; }
        else if (!strcmp(argv[i], "--version")) { printf("sl3flash %s\n", SL3_VERSION); return 0; }
        else if (!strcmp(argv[i], "--update")) actions++;   /* the one action that is neither --check nor --backup-only */
        else if (!strcmp(argv[i], "--check") || !strcmp(argv[i], "--dry-run")) { check = true; actions++; }
        else if (!strcmp(argv[i], "--backup-only")) { backup_only = true; actions++; }
        else if (!strcmp(argv[i], "--force")) force = true;
        else if (!strcmp(argv[i], "--yes")) yes = true;
        else if (!strcmp(argv[i], "--firmware") && i + 1 < argc) dir = argv[++i];
        else if (!strcmp(argv[i], "--wait") && i + 1 < argc) waitsecs = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--blank-fx2")) blank_ok = true;
        else return usage(argv[0], "unknown argument");
    }
    if (actions == 0) return usage(argv[0], "no action given: name one (sl3flash never writes the box unless asked to)");
    if (actions > 1) return usage(argv[0], "more than one action given: name exactly one");
    /* --force and --yes change how the box is changed, so they go only with an action that can change
       it: --update, or --backup-only (which loads the bootstrap into a box with no firmware). */
    if ((force || yes) && check) return usage(argv[0], "--force and --yes go with --update or --backup-only, not --check");
#ifdef SL3FLASH_ARGS_ONLY
    /* The argument test's build (tools/firmware/test-sl3flash-args.sh): report what was parsed and stop,
       before any image is read or any device is looked for. */
    printf("action %s; force %d; yes %d; firmware %s; wait %d; blank-fx2 %d\n",
           check ? "check" : backup_only ? "backup-only" : "update", force, yes, dir, waitsecs, blank_ok);
    return 0;
#endif

    /* Find the box: a running box answers 0x01 through the driver (the firmware 2.50, or the bootstrap
       2.25 if a previous run loaded it); a box with no firmware is loaded over EP0, but only once the
       driver is there to talk to the bootstrap afterwards. The driver lists its device only while a box
       is attached (one with no firmware included; a blank FX2 not), so it is looked up each time. */
    box_t b[4];
    int n = 0;
    uint8_t maj = 0, min = 0;
    bool running = false, asked = false;
    AudioObjectID hal = kAudioObjectUnknown;
    for (int i = 0; ; i++) {
        n = find_boxes(b, 4);
        if (n > 1) { printf("%d SL 3s (or blank FX2s) are connected; connect only the one to flash\n", n); release_boxes(b, n); return 1; }
        if (n == 1 && b[0].vid == FX2_DEFAULT_VID && !blank_ok) {
            printf("a Cypress FX2 with a blank EEPROM (04b4:8613) is connected. It may be an SL 3 whose EEPROM is\n"
                   "blank, or any other device built on an FX2.\n");
            printf("not touching it: if you are sure it is the SL 3, run again with --blank-fx2\n");
            release_boxes(b, n);
            return 1;
        }
        hal = sl3h_find_device();
        if (n == 1 && !b[0].firmware && (b[0].vid != SL3_VID || hal != kAudioObjectUnknown)) break;
        if (n == 1 && hal != kAudioObjectUnknown && sl3h_version(hal, &maj, &min)) { running = true; break; }
        bool loader = n == 1 && !b[0].firmware;
        int seen = n;
        release_boxes(b, n); n = 0;
        /* Out of time: say which of no box, no driver or no answer it was. */
        if (i >= waitsecs * 4) {
            if (seen == 0) printf("no SL 3 found\n");
            else if (loader) printf("an SL 3 with no firmware is connected, but the SL 3 audio driver has no device for it (is it installed?): nothing loaded into the box\n");
            else if (hal == kAudioObjectUnknown) printf("the SL 3 is connected, but the SL 3 audio driver has no device for it (is it installed?)\n");
            else printf("the SL 3 doesn't answer through the driver (if it was just connected, it may still be starting: run again with --wait 10)\n");
            return 1;
        }
        if (i == 0) printf("waiting up to %d s for an SL 3...\n", waitsecs);
        usleep(250000);
    }

    /* The images, once there is a box to check them against, and before anything that can change it (a
       backup needs none, unless the bootstrap has to be loaded to read the EEPROM). */
    image_t final = {0}, boot = {0};
    if (!load_images(dir, &final, &boot) && !backup_only) { release_boxes(b, n); return 1; }
    const uint8_t *hdr = final.data.bytes, *pay = hdr + RANE_HDR;
    /* Only the newest of Rane's builds is written without --force: an older one would leave the box short of the
       firmware it should run, and an update is where it should go (AGENTS.md, "Work toward the best available
       firmware"). Before anything is loaded into the box. */
    uint16_t best = best_final();
    if (final.data && !force && !backup_only && (hdr[0x27] << 8 | hdr[0x28]) < best) {
        printf("%s firmware %u.%02u without --force: Rane's last for the SL 3 is %u.%02u\n",
               check ? "check: --update would not write" : "not writing", hdr[0x27], hdr[0x28], best >> 8, best & 0xFF);
        release_boxes(b, n);
        return 1;
    }
    if (final.data && !final.known && !force && !check && !backup_only) {
        printf("not writing a final image that isn't one of Rane's known builds without --force\n");
        release_boxes(b, n);
        return 1;
    }

    if (running) {
        release_boxes(b, n);
        bool loader = sl3_is_bootstrap(maj, min);
        printf("SL 3 running %s %u.%02u\n", loader ? "Rane's firmware loader (the bootstrap)" : "firmware", maj, min);
    } else {
        printf("SL 3 with no firmware running (%04x:%04x, no strings)\n", b[0].vid, b[0].vid == SL3_VID ? SL3_PID : FX2_DEFAULT_PID);
        if (!boot.data) { printf("no bootstrap image in %s; it is needed for a box in this state\n", dir); release_boxes(b, n); return 1; }
        if (check) { printf("check: would load the bootstrap, then program the EEPROM\n"); release_boxes(b, n); return EXIT_WOULD_WRITE; }
        if (!boot.known && !force) { printf("not loading a bootstrap that isn't Rane's known build without --force\n"); release_boxes(b, n); return 1; }
        /* Ask once, before the bootstrap goes into RAM; the answer covers the rest of the job. */
        if (backup_only) printf("sl3flash will load Rane's bootstrap into the box's RAM to read the EEPROM; the box runs it until\n"
                                "it is power-cycled, and its EEPROM is not changed\n");
        else printf("sl3flash will load Rane's bootstrap into the box's RAM, save the EEPROM to a backup file here, and\n"
                    "write firmware %u.%02u to it\n", hdr[0x27], hdr[0x28]);
        if (!confirm(yes)) { printf("nothing changed\n"); release_boxes(b, n); return 1; }
        asked = true;
        bool ok = stage1(b[0].svc, boot.data);
        release_boxes(b, n);
        if (!ok) return 1;
        if (!wait_for_answer(&hal, 20, &maj, &min)) { printf("the bootstrap did not answer through the driver within 20 s (is the SL 3 driver installed?)\n"); return 1; }
        printf("bootstrap running (reports %u.%02u)\n", maj, min);
    }
    /* From here the box runs its firmware or the bootstrap (just loaded, or left running earlier). */
    bool bootstrap = sl3_is_bootstrap(maj, min);
    if (sl3h_is_streaming(hal)) { printf("the SL 3 is in use for audio; stop playback (or quit the app using it) and try again\n"); return 1; }

    /* Read the whole EEPROM: the image range decides what to do; all of it is the backup. */
    uint8_t *cur = malloc(SL3_EEPROM_SIZE);
    if (!read_eeprom(hal, cur, SL3_EEPROM_SIZE, "reading the EEPROM")) { free(cur); return 1; }
    if (backup_only) {
        if (bootstrap) printf("the box runs the bootstrap until it is power-cycled; its EEPROM is unchanged\n");
        bool saved = save_backup(cur);
        free(cur);
        return saved ? 0 : 1;
    }
    bool same = memcmp(cur + 1, pay + 1, IMAGE_LEN - 1) == 0;
    uint8_t boot_hdr = cur[0];
    printf("EEPROM %s the image; boot byte 0x%02x (%s)\n", same ? "matches" : "differs from", boot_hdr,
           boot_hdr == HDR_BOOT ? "bootable" : boot_hdr == HDR_NOBOOT ? "not bootable" : "invalid");

    /* Not over newer firmware: the box's version is that of the firmware it runs or, for a box on the
       bootstrap (which reports its own version, 2.25), that of the known build in its EEPROM. If it is
       later than the image's, the EEPROM is left alone. */
    uint8_t have_maj = maj, have_min = min;
    bool have = running && !bootstrap;
    if (!have) have = eeprom_version(cur, &have_maj, &have_min);
    if (have && !same && !force && (hdr[0x27] << 8 | hdr[0x28]) < (have_maj << 8 | have_min)) {
        if (!bootstrap) {
            printf("the box runs firmware %u.%02u, newer than the image's %u.%02u: not writing it (--force writes it anyway)\n",
                   have_maj, have_min, hdr[0x27], hdr[0x28]);
            free(cur);
            return 0;
        }
        printf("The box runs the bootstrap until it is power-cycled, then comes up with no firmware; sl3flash with the\n"
               "%u.%02u images marks the EEPROM bootable again.\n", have_maj, have_min);
        printf("the EEPROM holds Rane's firmware %u.%02u, newer than the image's %u.%02u: not writing it (--force writes it anyway)\n",
               have_maj, have_min, hdr[0x27], hdr[0x28]);
        free(cur);
        return 1;
    }

    /* Decide: nothing to do, a check's answer, or save the backup and write. A box running the
       bootstrap is never "nothing to do": it stays on the bootstrap until 0x16 restarts it. */
    if (same && !force && running && boot_hdr == HDR_BOOT && !bootstrap) {
        printf("nothing to do (--force rewrites it anyway)\n");
        free(cur);
        return 0;
    }
    if (check) {
        printf("check: would %s\n", same && !force ? "mark the EEPROM bootable" : "program the EEPROM");
        free(cur);
        return EXIT_WOULD_WRITE;
    }
    /* Ask before the backup and the write, unless that was asked before the bootstrap went in. */
    if (!asked) {
        if (same && !force) printf("sl3flash will save the EEPROM to a backup file here, then mark it bootable (0x16); the box restarts\n");
        else printf("sl3flash will save the EEPROM to a backup file here, then write firmware %u.%02u to it. From the first\n"
                    "write until the end, the box comes up with no firmware if it is power-cycled; if anything fails, run\n"
                    "sl3flash --update again\n", hdr[0x27], hdr[0x28]);
        if (!confirm(yes)) { printf("nothing changed\n"); free(cur); return 1; }
    }
    bool saved = save_backup(cur);
    free(cur);
    if (!saved) return 1;
    if (same && !force) printf("the EEPROM already holds the image; only marking it bootable\n");
    else if (!program(hal, pay)) {
        printf("FAILED before the EEPROM was marked bootable. The box %s; run sl3flash --update again.\n",
               bootstrap ? "runs the bootstrap until it is power-cycled, then starts with no firmware"
                         : "keeps running until it is power-cycled, then starts with no firmware");
        return 1;
    }
    return finalize(hal, hdr) ? 0 : 1;
  }
}
