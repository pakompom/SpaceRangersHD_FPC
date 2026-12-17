// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include <MatrixPlatform/Battle.hpp>
#include <MatrixPlatform/Input.hpp>

struct MatrixSession;
struct MatrixRenderTarget;

// Host-driven interface. All calls and callbacks run on the game thread.
// One session owns the engine globals, including during startup and teardown.
// The synchronous start call borrows strings and copies the callback table.
// Native paths are UTF-8. Game strings and text callbacks are UTF-16.
constexpr std::uint32_t MatrixSessionVersion = 3;
struct MatrixLaunch {
    std::uint32_t version, size, settingsSize, seed;
    const char* dataRoot;
    const char* writeRoot;
    const RobotChar *map, *language, *briefing, *victory, *defeat, *planet;
    const MatrixBattleSettings* settings;
    const MatrixBattleServices* callbacks;
};
static_assert(sizeof(MatrixLaunch) == 16 + 10 * sizeof(void*));

// Per-run display services. A null cursor requests the in-game cursor.
struct MatrixDisplay {
    const MatrixRenderTarget* target;
    void* context;
    void (*screenshot)(void*);
    int (*cursor)(void*, const Matrix::Input::CursorSheet* sheet, int frame);
    float touchScale = 0; // logical units per dp, zero when starting with a mouse
};

struct MatrixError {
    char message[1024]; // UTF-8, zero terminated
};

// The frame-driven interface is available to static hosts and the SDL
// runtime. Only the complete run crosses the shared-library boundary.
// A negative result indicates failure. On error the caller still owns a
// successfully created session and must end it before starting another.
constexpr int MatrixFailure = -1;
constexpr int MatrixRunning = 5;
extern "C" {
MatrixSession* MATRIX_ENTRY matrix_session_begin(const MatrixLaunch* launch, const MatrixDisplay* output,
                                                 MatrixError* error) noexcept;
// Returns MatrixRunning or the original 0..4 result. Pass unscaled elapsed
// milliseconds. Paused time is discarded and 4x mode is applied internally.
int MATRIX_ENTRY matrix_session_step(MatrixSession* session, int elapsedMs, int allowEdgeScroll,
                                     const Matrix::Input::Event* events, int count, MatrixError* error) noexcept;
int MATRIX_ENTRY matrix_session_draw(MatrixSession* session, const MatrixRenderTarget* target,
                                     MatrixError* error) noexcept;
// Copies the signed battle duration and five counters before releasing the map.
// Returns zero on success or MatrixFailure on shutdown error.
int MATRIX_ENTRY matrix_session_end(MatrixSession* session, MatrixBattleStats* stats, MatrixError* error) noexcept;
}
