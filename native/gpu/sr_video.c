#include <stddef.h>
#include "sr_gpu.h"
#include "xvid.h"

// Keep the versioned Xvid structures on the C side of the Pascal boundary.
SR_API void *sr_video_open(int width, int height) {
    xvid_gbl_init_t init = {.version = XVID_VERSION};
    if (xvid_global(NULL, XVID_GBL_INIT, &init, NULL) < 0)
        return NULL;

    xvid_dec_create_t decoder = {.version = XVID_VERSION, .width = width, .height = height};
    if (xvid_decore(NULL, XVID_DEC_CREATE, &decoder, NULL) < 0)
        return NULL;
    return decoder.handle;
}

SR_API void sr_video_close(void *decoder) { xvid_decore(decoder, XVID_DEC_DESTROY, NULL, NULL); }

SR_API int sr_video_decode(void *decoder, uint8_t *data, int size, void *pixels, int pitch) {
    // LOWDELAY handles the packed B-frames in the original logo and jump videos.
    xvid_dec_frame_t frame = {.version = XVID_VERSION, .general = XVID_LOWDELAY};
    frame.output.csp = XVID_CSP_BGRA;
    frame.output.plane[0] = pixels;
    frame.output.stride[0] = pitch;
    while (size > 1) {
        frame.bitstream = data;
        frame.length = size;
        // The original requests stats, so Xvid returns after a VOL header.
        xvid_dec_stats_t stats = {.version = XVID_VERSION};
        int used = xvid_decore(decoder, XVID_DEC_DECODE, &frame, &stats);
        if (used <= 0 || used > size)
            return 0;
        data += used;
        size -= used;
    }
    return 1;
}
