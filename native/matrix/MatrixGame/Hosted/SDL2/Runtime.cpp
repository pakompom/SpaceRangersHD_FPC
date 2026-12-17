// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Runtime.hpp"
#include "Input.hpp"
#include "HostServices.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <exception>
#include <utility>

namespace {
using Matrix::Input::Event;
struct Output {
    Matrix::SDL2::Cursors cursors;
    bool capture = false;

    static int cursor(void* self, const Matrix::Input::CursorSheet* sheet, int frame) noexcept {
        try { return static_cast<Output*>(self)->cursors.set(sheet, frame); }
        catch (...) { return 0; } // fall back to the in-game cursor
    }
    static void screenshot(void* self) { static_cast<Output*>(self)->capture = true; }
};

// Keep the full scene target. Size the HUD once at startup, leaving room
// for the original fixed-size panels on the smallest mobile displays.
void scaleUI(MatrixBattleSettings& settings, const MatrixViewport& view) {
    if (view.w <= 0 || view.h <= 0 || !(view.density > 0)) return;
    const double w = settings.m_ResolutionX, h = settings.m_ResolutionY;
    const double pixelScale = std::min(view.w / w, view.h / h);
    const double limit = std::min(w / Matrix::Host::MinWidth, h / Matrix::Host::MinHeight);
    const double scale = std::clamp(view.density / pixelScale, 1., limit);
    settings.m_ResolutionX = int(std::nearbyint(w / scale));
    settings.m_ResolutionY = int(std::nearbyint(h / scale));
}

int run(MatrixSession* session, const MatrixPlatform& app, const MatrixBattleSettings& settings,
        Output& output, MatrixError* error) {
    const auto rate = app.rate && app.rate <= 120 ? app.rate : 60u;
    const bool nativeCursor = app.flags & MatrixNativeCursor;
    const bool mobile = app.flags & MatrixMobile;
    std::uint32_t fraction = 0;
    auto last = SDL_GetTicks64(), next = last;
    MatrixViewport view{};
    bool focused = true, pointer = false, refresh = true;
    std::array<Event, 64> events{};
    int n = 0;
    const auto translate = [&](const SDL_Event& raw) {
        if (raw.type == SDL_WINDOWEVENT) {
            if (mobile || (!pointer && !nativeCursor)) return;
            if (nativeCursor && raw.window.event == SDL_WINDOWEVENT_ENTER) output.cursors.reapply();
        }
        if (!Matrix::SDL2::translate(raw, view, settings.m_ResolutionX, settings.m_ResolutionY, events[n])) return;
        const auto kind = events[n++].kind;
        if (kind == Event::Motion || kind == Event::ButtonDown) pointer = true;
        if (kind == Event::FingerDown) pointer = false;
    };
    for (;;) {
        SDL_Event event;
        bool deferred = false;
        while (n < int(events.size())) {
            const int status = app.poll(&event);
            if (status == PollEmpty) break;
            // Loading, resizing and resuming can all replace the viewport.
            // Hold the first event until the new frame is drawn, leaving
            // the rest of the contact in SDL's queue in its original order.
            if (status == PollEvent && focused && refresh) {
                deferred = true;
                break;
            }
            switch (status) {
            case PollEvent: if (focused) translate(event); break;
            case PollCancel:
                refresh = true;
                pointer = false;
                events[n++] = {Event::Cancel};
                break;
            case PollSuspend:
            case PollResume:
                focused = status == PollResume;
                refresh = true;
                pointer = false;
                if (focused && nativeCursor) output.cursors.reapply();
                events[n++] = {Event::Focus, int(focused)};
                break;
            case PollClose: return 0;
            default: return MatrixFailure;
            }
        }
        const auto now = SDL_GetTicks64();
        if (refresh) next = now;
        if (focused && now < next && n < int(events.size())) {
            app.wait(std::uint32_t(next - now));
            continue;
        }
        const bool scroll = pointer && !mobile && SDL_GetMouseFocus();
        const int result = matrix_session_step(session, int(std::min<Uint64>(now - last, 100)),
                                               scroll, events.data(), n, error);
        last = now;
        n = 0;
        if (result != MatrixRunning) return result;
        if (!focused) {
            app.wait(100);
            next = SDL_GetTicks64();
            continue;
        }
        if (now < next) continue;
        fraction += 1000;
        next = std::max(now, next + fraction / rate);
        fraction %= rate;
        const auto* target = app.acquire(&view);
        if (!target || matrix_session_draw(session, target, error) < 0 ||
            !app.present(std::exchange(output.capture, false))) return MatrixFailure;
        if (refresh && nativeCursor && SDL_GetMouseFocus()) {
            SDL_Event motion{};
            motion.type = SDL_MOUSEMOTION;
            SDL_GetMouseState(&motion.motion.x, &motion.motion.y);
            translate(motion);
        }
        refresh = false;
        if (deferred) translate(event);
    }
}
}

int MATRIX_ENTRY matrix_run(const MatrixLaunch* launch, const MatrixPlatform* app,
                            MatrixBattleStats* stats, MatrixError* error) noexcept {
    if (stats) *stats = {};
    if (error) *error = {};
    if (!app || app->size != sizeof(MatrixPlatform) || app->eventSize != sizeof(SDL_Event) ||
        !app->poll || !app->wait || !app->acquire || !app->present) {
        if (error) std::snprintf(error->message, sizeof(error->message), "Invalid SDL platform interface");
        return MatrixFailure;
    }
    if (!Matrix::Host::validateLaunch(launch, error)) return MatrixFailure;
    auto settings = *launch->settings;
    auto request = *launch;
    request.settings = &settings;
    MatrixViewport view{};
    Output output;
    MatrixDisplay sinks{app->acquire(&view), &output, Output::screenshot,
                       app->flags & MatrixNativeCursor ? Output::cursor : nullptr};
    if (!sinks.target) return MatrixFailure;
    if (app->flags & MatrixMobileUI) scaleUI(settings, view);
    if ((app->flags & MatrixMobile) && view.h > 0)
        sinks.touchScale = view.density * settings.m_ResolutionY / view.h;
    auto* session = matrix_session_begin(&request, &sinks, error);
    if (!session) return MatrixFailure;
    int result = MatrixFailure;
    try {
        result = run(session, *app, settings, output, error);
    } catch (const std::exception& e) {
        if (error) std::snprintf(error->message, sizeof(error->message), "%s", e.what());
    } catch (...) {
        if (error) std::snprintf(error->message, sizeof(error->message), "Battle runtime failed");
    }
    // A shutdown warning may accompany a valid outcome. Never replace a
    // previous error or convert a decided battle to a recoverable failure.
    if (result < 0) matrix_session_end(session, nullptr, nullptr);
    else matrix_session_end(session, stats, error);
    return result;
}
