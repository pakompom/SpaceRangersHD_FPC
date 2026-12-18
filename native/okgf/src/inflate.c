#include "okgf.h"
#include <zlib.h>

// Keep zlib's platform-dependent uLong width on the C side. uncompress accepts
// trailing bytes, as do the game's ZL01 and ZL02 containers.
int32_t OKGF_CALL sr_inflate(void *dest, int32_t expected, const void *source, int32_t size) {
    if (!dest || !source || expected <= 0 || size <= 0)
        return 0;
    uLongf written = (uLongf)expected;
    if (uncompress(dest, &written, source, (uLong)size) != Z_OK || written != (uLongf)expected)
        return 0;
    return expected;
}
