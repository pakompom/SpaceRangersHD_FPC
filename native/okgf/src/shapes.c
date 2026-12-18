#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>
#include <string.h>

void OKGF_CALL OKGR_FillTrapezium_DWORD(OKGF_TRAPEZIUM_ARGS, uint32_t color, const OkgfRect *clip) {
    OkgfRect bounds;
    memcpy(&bounds, clip, sizeof(bounds));
    if (top_y >= bounds.bottom || bottom_y < bounds.top || top_y > bottom_y)
        return;
    int64_t height = (int64_t)bottom_y - top_y;
    int64_t left_delta = (int64_t)bottom_left - top_left;
    int64_t right_delta = (int64_t)bottom_right - top_right;
    int64_t left_step = height ? left_delta / height : 1;
    int64_t right_step = height ? right_delta / height : 1;
    int64_t left_remainder = height ? left_delta % height : left_delta;
    int64_t right_remainder = height ? right_delta % height : right_delta;
    if (left_remainder < 0)
        left_remainder = -left_remainder;
    if (right_remainder < 0)
        right_remainder = -right_remainder;
    int64_t left_error = 0, right_error = 0, left = top_left, right = top_right;
    for (int64_t y = top_y; y <= bottom_y && y < bounds.bottom; ++y) {
        if (y >= bounds.top && left < bounds.right && right >= bounds.left) {
            int64_t first = left < bounds.left ? bounds.left : left;
            int64_t last = right >= bounds.right ? (int64_t)bounds.right - 1 : right;
            uint8_t *p = (uint8_t *)pixels + (ptrdiff_t)y * pitch + (ptrdiff_t)first * 4;
            for (int64_t x = first; x <= last; ++x, p += 4)
                okgf_store32(p, color);
        }
        left += left_step;
        left_error += left_remainder;
        if (left_error >= height) {
            left_error -= height;
            left += left_delta >= 0 ? 1 : -1;
        }
        right += right_step;
        right_error += right_remainder;
        if (right_error >= height) {
            right_error -= height;
            right += right_delta >= 0 ? 1 : -1;
        }
    }
}
