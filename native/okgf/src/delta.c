#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>

static void channel_shifts(const uint8_t *p, unsigned shifts[4]) {
    for (unsigned i = 0; i < 4; ++i) {
        unsigned precision = (p[i / 2] >> (4 * (i & 1))) & 15;
        shifts[i] = (8u - precision) & 31;
    }
}

// F5 processes one channel per scanline, with a leading row index table.
static int decode_f5(uint8_t *dest, int pitch, const uint8_t *header, int size, int width,
                     int height) {
    if (size < 16 || okgf_load32(header + 8) > (unsigned)(size - 16) / 4)
        return 0;
    const uint8_t *stream = header + 16 + 4 * okgf_load32(header + 8), *end = header + size;
    unsigned shifts[4], channel = 0;
    int x = 0, y = 0;
    channel_shifts(header + 12, shifts);
    while (stream < end) {
        unsigned command = *stream++;
        if (command & 128) {
            int count = (command & 15) + 1;
            unsigned mode = (command >> 4) & 7;
            int bits = 1 << (mode & 3);
            if (end - stream < (count * bits + 7) / 8 || y >= height || count > width - x)
                return 0;
            uint8_t *p = dest + (ptrdiff_t)y * pitch + 4 * (ptrdiff_t)x + channel;
            x += count;
            unsigned packed = 0;
            for (int i = 0; i < count; ++i) {
                if (!(i * bits & 7))
                    packed = *stream++;
                unsigned delta = ((packed & ((1u << bits) - 1)) + 1) << shifts[channel];
                p[4 * i] = (uint8_t)(mode & 4 ? p[4 * i] - delta : p[4 * i] + delta);
                packed >>= bits;
            }
        } else if (!command) {
            if (++channel == 4) {
                channel = 0;
                ++y;
            }
            x = 0;
        } else if (command < 64) {
            int skip = (int)command;
            if (command == 63) {
                if (end - stream < 2)
                    return 0;
                skip = okgf_load16(stream);
                stream += 2;
            }
            if (skip > width - x)
                return 0;
            x += skip;
        } else if (command == 64)
            return 1;
    }
    return 0;
}

typedef struct DeltaBits {
    const uint8_t *next, *end;
    unsigned offset;
} DeltaBits;

// F6 reads low bits first, but concatenates fragments in high-to-low order.
// For example a 10-bit field at offset zero is (byte[0] << 2) | (byte[1] & 3).
static unsigned read_bits(DeltaBits *stream, unsigned count) {
    unsigned result = 0;
    do {
        if (stream->next == stream->end)
            return 0;
        unsigned take = 8 - stream->offset;
        if (take > count)
            take = count;
        result = (result << take) | ((*stream->next >> stream->offset) & ((1u << take) - 1));
        stream->offset += take;
        if (stream->offset == 8) {
            stream->offset = 0;
            ++stream->next;
        }
        count -= take;
    } while (count);
    return result;
}

static int decode_f6(uint8_t *dest, int pitch, const uint8_t *header, int size, int width,
                     int height) {
    if (size < 4)
        return 0;
    unsigned shifts[4];
    channel_shifts(header, shifts);
    DeltaBits stream = {header + 4, header + size, 0};
    unsigned segments = okgf_load16(header + 2);
    for (unsigned segment = 0; segment < segments; ++segment) {
        int start = (int)read_bits(&stream, 10);
        int y = (int)read_bits(&stream, 10);
        for (;;) {
            // At zero bit depth channel 0 advances the row, 1 ends the segment
            // and 2 or 3 selects a run that clears whole pixels.
            unsigned bits = read_bits(&stream, 3);
            unsigned channel = read_bits(&stream, 2);
            if (!bits && channel == 1)
                break;
            if (stream.next == stream.end)
                return 0;
            if (!bits && channel == 0) {
                ++y;
                continue;
            }
            unsigned subtract = bits ? read_bits(&stream, 1) : 0;
            int x = start;
            for (;;) {
                if (read_bits(&stream, 1)) {
                    if (x >= width || y >= height)
                        return 0;
                    uint8_t *pixel = dest + (ptrdiff_t)y * pitch + 4 * (ptrdiff_t)x;
                    if (bits) {
                        unsigned delta = (read_bits(&stream, bits) + 1) << shifts[channel];
                        pixel[channel] =
                            (uint8_t)(subtract ? pixel[channel] - delta : pixel[channel] + delta);
                    } else
                        okgf_store32(pixel, 0);
                    ++x;
                } else {
                    int skip = (int)read_bits(&stream, 3);
                    if (!skip)
                        break;
                    if (skip > width - x)
                        return 0;
                    x += skip;
                }
            }
        }
    }
    return 1;
}

int32_t OKGF_CALL apply_frame_delta(void *dest, int32_t pitch, const void *source, int32_t size,
                                    int32_t width, int32_t height, int32_t format) {
    if (width <= 0 || height <= 0)
        return 0;
    if (format == 5)
        return decode_f5(dest, pitch, source, size, width, height);
    if (format == 6)
        return decode_f6(dest, pitch, source, size, width, height);
    return 0;
}
