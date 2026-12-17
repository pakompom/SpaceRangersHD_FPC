#include "FormEvents.hpp"
#include "KeyState.hpp"
#include <cmath>
#include <limits>
#include <algorithm>
#include <stdexcept>

namespace Matrix::Runtime {
namespace {
int pixel(float value, float scale) {
    const double transformed = double(value) * scale;
    if (!std::isfinite(transformed)) throw std::invalid_argument("Invalid mouse coordinate");
    return static_cast<int>(std::round(std::clamp(transformed,
        double(std::numeric_limits<int>::min()), double(std::numeric_limits<int>::max()))));
}
}
bool FormEvents::dispatch(CForm& form, const Windowing::Event& event, const Windowing::Metrics& size) {
    using namespace Windowing;
    if (const auto* key = std::get_if<KeyEvent>(&event)) {
        if (key->down) ::Input::onKeyDown(key->key); else ::Input::onKeyUp(key->key);
        form.Keyboard(key->down, key->key);
    } else if (const auto* motion = std::get_if<MotionEvent>(&event)) {
        form.MouseMove(pixel(motion->x, size.scaleX()), pixel(motion->y, size.scaleY()));
    } else if (const auto* button = std::get_if<ButtonEvent>(&event)) {
        if (button->down) ::Input::onKeyDown(button->button); else ::Input::onKeyUp(button->button);
        const auto status = !button->down ? B_UP : button->clicks && button->clicks % 2 == 0 ? B_DOUBLE : B_DOWN;
        form.MouseKey(status, button->button, pixel(button->x, size.scaleX()), pixel(button->y, size.scaleY()));
    } else if (const auto* wheel = std::get_if<WheelEvent>(&event)) {
        if (!std::isfinite(wheel->y)) throw std::invalid_argument("Invalid wheel delta");
        wheel_ += wheel->y;
        const int steps = pixel(std::trunc(wheel_), 1);
        wheel_ -= steps;
        if (steps) form.MouseKey(B_WHEEL, steps, pixel(wheel->mouseX, size.scaleX()), pixel(wheel->mouseY, size.scaleY()));
    } else if (const auto* focus = std::get_if<FocusEvent>(&event)) {
        if (!focus->focused) { ::Input::clear(); wheel_ = 0; }
        form.SystemEvent(focus->focused ? SYSEV_ACTIVATED : SYSEV_DEACTIVATING);
    } else {
        if (std::holds_alternative<CloseEvent>(event)) { ::Input::clear(); wheel_ = 0; }
        return false;
    }
    return true;
}
}
