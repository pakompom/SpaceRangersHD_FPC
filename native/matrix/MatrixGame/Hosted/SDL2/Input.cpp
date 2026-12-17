// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Input.hpp"
#include "Keys.hpp"
#include "Runtime.hpp"
#include <climits>
#include <cmath>
#include <cstring>

namespace Matrix::SDL2 {
using Input::Event;
namespace {
Input::Key button(Uint8 value) {
    switch (value) {
        case SDL_BUTTON_LEFT: return Input::MouseLeft;
        case SDL_BUTTON_RIGHT: return Input::MouseRight;
        case SDL_BUTTON_MIDDLE: return Input::MouseMiddle;
        case SDL_BUTTON_X1: return Input::MouseX1;
        case SDL_BUTTON_X2: return Input::MouseX2;
        default: return Input::Unknown;
    }
}
} // namespace

bool translate(const SDL_Event& event, const MatrixViewport& v, int width, int height, Event& out) {
    out = {};
    out.timestamp = event.common.timestamp;
    if (event.type == SDL_KEYDOWN || event.type == SDL_KEYUP) {
        if (event.type == SDL_KEYDOWN && event.key.repeat) return false;
        const auto& key = event.key.keysym;
        // Keep battle controls at the same physical positions across layouts.
        out.code = key.scancode == SDL_SCANCODE_AC_BACK ? Input::Escape :
            Windowing::translateKey(key.scancode == SDL_SCANCODE_UNKNOWN ? key.sym : SDLK_UNKNOWN, key.scancode);
        out.kind = event.type == SDL_KEYDOWN ? Event::KeyDown : Event::KeyUp;
        return out.code != Input::Unknown;
    }

    if (v.outputW <= 0 || v.outputH <= 0 || v.w <= 0 || v.h <= 0 || width <= 0 || height <= 0) return false;
    const auto position = [&](double x, double y) {
        if (!(x >= INT_MIN && x <= INT_MAX && y >= INT_MIN && y <= INT_MAX)) return false;
        out.x = int(x);
        out.y = int(y);
        return true;
    };
    // Keep coordinates outside the content rectangle outside the battle.
    // Mouse events use window units. Touch positions span the whole output.
    const auto mouse = [&](int x, int y) {
        if (v.windowW <= 0 || v.windowH <= 0) return false;
        return position(std::floor((double(x) * v.outputW / v.windowW - v.x) * width / v.w),
                        std::floor((double(y) * v.outputH / v.windowH - v.y) * height / v.h));
    };
    switch (event.type) {
        case SDL_MOUSEMOTION:
            out.kind = Event::Motion;
            return event.motion.which != SDL_TOUCH_MOUSEID && mouse(event.motion.x, event.motion.y);
        case SDL_MOUSEBUTTONDOWN:
        case SDL_MOUSEBUTTONUP: {
            const auto& b = event.button;
            if (b.which == SDL_TOUCH_MOUSEID) return false;
            out.code = button(b.button);
            out.kind = event.type == SDL_MOUSEBUTTONUP ? Event::ButtonUp :
                       b.clicks && b.clicks % 2 == 0 ? Event::ButtonDouble : Event::ButtonDown;
            return out.code != Input::Unknown && mouse(b.x, b.y);
        }
        case SDL_MOUSEWHEEL: {
            const auto& wheel = event.wheel;
            if (wheel.which == SDL_TOUCH_MOUSEID) return false;
            out.kind = Event::Wheel;
            // Preserve the host's scroll direction, including natural scrolling.
            out.value = wheel.preciseY != 0 ? wheel.preciseY : float(wheel.y);
            if (!std::isfinite(out.value) || out.value == 0) return false;
#if SDL_VERSION_ATLEAST(2, 26, 0)
            return mouse(wheel.mouseX, wheel.mouseY);
#else
            int x, y;
            SDL_GetMouseState(&x, &y);
            return mouse(x, y);
#endif
        }
        case SDL_FINGERDOWN:
        case SDL_FINGERMOTION:
        case SDL_FINGERUP: {
            const auto& f = event.tfinger;
            if (f.touchId == SDL_MOUSE_TOUCHID || SDL_GetTouchDeviceType(f.touchId) != SDL_TOUCH_DEVICE_DIRECT)
                return false;
            const double x = double(f.x) * v.outputW - v.x;
            const double y = double(f.y) * v.outputH - v.y;
            // A contact cannot start in a letterbox bar, but a drag can end there.
            if (event.type == SDL_FINGERDOWN && (x < 0 || y < 0 || x >= v.w || y >= v.h)) return false;
            out.kind = event.type == SDL_FINGERDOWN ? Event::FingerDown :
                       event.type == SDL_FINGERUP ? Event::FingerUp : Event::FingerMove;
            out.device = f.touchId;
            out.finger = f.fingerId;
            out.value = v.density * height / v.h;
            return std::isfinite(out.value) && position(std::round(x * width / v.w), std::round(y * height / v.h));
        }
        case SDL_WINDOWEVENT: {
            out.kind = Event::Motion;
            if (event.window.event == SDL_WINDOWEVENT_LEAVE) {
                out.x = out.y = -1;
                return true;
            }
            if (event.window.event != SDL_WINDOWEVENT_ENTER) return false;
            int x, y;
            SDL_GetMouseState(&x, &y);
            return mouse(x, y);
        }
        default: return false;
    }
}

Cursors::~Cursors() {
    if (frames_.empty()) return;
    SDL_ShowCursor(SDL_DISABLE);
    SDL_SetCursor(original_ ? original_ : SDL_GetDefaultCursor());
}

bool Cursors::reapply() const noexcept {
    if (frame_ < 0) {
        const bool hidden = SDL_ShowCursor(SDL_DISABLE) >= 0;
        // A hidden atlas can replace one whose frame is still selected.
        if (!frames_.empty()) SDL_SetCursor(frames_.front().get());
        return hidden;
    }
    SDL_SetCursor(frames_[frame_].get());
    return SDL_ShowCursor(SDL_ENABLE) >= 0;
}

int Cursors::set(const Matrix::Input::CursorSheet* sheet, int frame) {
    if (frame < -1 || frame >= (sheet ? sheet->count : int(frames_.size()))) return 0;
    // Build the whole atlas before replacing the active cursor. The game
    // releases the PNG pixels as soon as this callback returns.
    std::vector<Cursor> next;
    if (sheet) {
        const int size = sheet->size;
        if (!sheet->rgba || sheet->count <= 0 || size <= 0 || sheet->columns <= 0 ||
            sheet->pitch / 4 / size < sheet->columns || sheet->hotX < 0 || sheet->hotX >= size ||
            sheet->hotY < 0 || sheet->hotY >= size) return 0;
        std::unique_ptr<SDL_Surface, decltype(&SDL_FreeSurface)> image(
            SDL_CreateRGBSurfaceWithFormat(0, size, size, 32, SDL_PIXELFORMAT_RGBA32), SDL_FreeSurface);
        if (!image) return 0;
        next.reserve(sheet->count);
        for (int i = 0; i < sheet->count; ++i) {
            const auto* src = static_cast<const Uint8*>(sheet->rgba) +
                size_t(i / sheet->columns) * size * sheet->pitch + size_t(i % sheet->columns) * size * 4;
            for (int y = 0; y < size; ++y) {
                auto* dst = static_cast<Uint8*>(image->pixels) + size_t(y) * image->pitch;
                std::memcpy(dst, src + size_t(y) * sheet->pitch, size_t(size) * 4);
            }
            next.emplace_back(SDL_CreateColorCursor(image.get(), sheet->hotX, sheet->hotY), SDL_FreeCursor);
            if (!next.back()) return 0;
        }
        if (frames_.empty()) original_ = SDL_GetCursor();
        frames_.swap(next);
    }
    frame_ = frame;
    return reapply();
}
} // namespace Matrix::SDL2
