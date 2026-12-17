// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include "Session.hpp"

union SDL_Event;
struct MatrixViewport {
    int windowW, windowH, outputW, outputH, x, y, w, h;
    float density;
};
static_assert(sizeof(MatrixViewport) == 36);

// The application owns the SDL queue, display and shared device. Pass through
// physical input unchanged. The runtime controls when to wait, update and draw.
enum MatrixPoll { PollFailed = -1, PollEmpty, PollEvent, PollCancel, PollSuspend, PollResume, PollClose };
enum MatrixPlatformFlags : std::uint32_t { MatrixNativeCursor = 1, MatrixMobile = 2, MatrixMobileUI = 4 };
struct MatrixPlatform {
    std::uint32_t size, eventSize, rate, flags;
    int (MATRIX_ENTRY *poll)(SDL_Event*);
    void (MATRIX_ENTRY *wait)(std::uint32_t ms);
    const MatrixRenderTarget* (MATRIX_ENTRY *acquire)(MatrixViewport*);
    int (MATRIX_ENTRY *present)(int screenshot);
};
static_assert(sizeof(MatrixPlatform) == 16 + 4 * sizeof(void*));

// A nonnegative outcome remains final if cleanup raises a diagnostic.
extern "C" MATRIX_EXPORT int MATRIX_ENTRY matrix_run(const MatrixLaunch*, const MatrixPlatform*,
                                                     MatrixBattleStats*, MatrixError*) noexcept;
