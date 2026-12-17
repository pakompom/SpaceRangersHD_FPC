// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "BattleInput.hpp"
#include "MatrixFormGame.hpp"
#include "MatrixMap.hpp"
#include "Interface/CInterface.h"
#include "input.hpp"
#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace Input {
namespace { BattleInput* current; }

BattleInput::BattleInput(float touchScale) : touch(touchScale) {
    current = this;
}
BattleInput::~BattleInput() {
    if (current == this) current = nullptr;
}

bool edgeScroll() noexcept { return current && current->scrolling && !usingTouch(); }
bool usingTouch() noexcept { return current && current->touch.active; }
bool tracksHover() noexcept { return !usingTouch() || current->touch.inspecting(); }
float touchScale() noexcept { return current ? current->touch.scale() : 1.f; }
float touchStrength(EKeyAction action) noexcept { return current ? current->touch.strength(action) : 0; }
void drawTouchControls() { if (current) current->touch.draw(); }
void cancelPointers() { if (current) current->cancelPointers(); }

void BattleInput::cancelPointers() {
    touch.reset();
    for (auto key : {Key::MouseLeft, Key::MouseRight, Key::MouseMiddle, Key::MouseX1, Key::MouseX2})
        onKeyUp(key);
    wheel = 0;
    g_MatrixMap->MouseCam(false);
    RESETFLAG(g_IFaceList->m_IfListFlags, MINIMAP_BUTTON_DOWN | MINIMAP_ENABLE_DRAG);
    g_MatrixMap->m_Selection.End();
}

void BattleInput::cancel() {
    cancelPointers();
    clear();
    g_MatrixMap->m_VKeyDown = 0;
}

void BattleInput::dispatch(CFormMatrixGame& form, const Event& e) {
    switch (e.kind) {
    case Event::KeyDown:
    case Event::KeyUp:
        if (e.kind == Event::KeyDown && e.code == Key::Escape && touch.back()) break;
        if (e.code > 0 && e.code <= 255) form.Keyboard(e.kind == Event::KeyDown, std::uint8_t(e.code));
        break;
    case Event::FingerDown:
    case Event::FingerMove:
    case Event::FingerUp:
        if (!drawn) break;
        if (!touch.active) {
            if (e.kind != Event::FingerDown) break;
            cancelPointers();
        }
        touch.contact(e);
        break;
    case Event::Motion:
    case Event::ButtonDown:
    case Event::ButtonDouble:
    case Event::ButtonUp: {
        if (e.kind == Event::ButtonUp && !isVKeyPressed(e.code)) break;
        if (touch.active) {
            touch.reset();
            touch.active = false;
        }
        if (e.kind == Event::Motion || g_MatrixMap->m_Cursor.GetPos() != Base::CPoint(e.x, e.y))
            form.MouseMove(e.x, e.y);
        if (e.kind == Event::Motion || e.code <= 0 || e.code > 6) break;
        // A button can arrive between frames before hover/trace has run.
        g_IFaceList->UpdatePointerFocus();
        if (drawn && g_IFaceList->m_InFocus == UNKNOWN) g_MatrixMap->UpdatePointerTrace();
        const auto status = e.kind == Event::ButtonUp ? B_UP : e.kind == Event::ButtonDouble ? B_DOUBLE : B_DOWN;
        form.MouseKey(status, e.code, e.x, e.y);
        break;
    }
    case Event::Wheel:
        if (std::isfinite(e.value)) {
            wheel += std::clamp(e.value, -16.f, 16.f);
            const int steps = int(wheel);
            wheel -= float(steps);
            if (steps) form.MouseKey(B_WHEEL, steps, e.x, e.y);
        }
        break;
    default: throw std::invalid_argument("Invalid battle input event");
    }
}

void BattleInput::process(CFormMatrixGame& form, const Event* events, int count, int& elapsedMs, bool edgeScroll) {
    scrolling = edgeScroll;
    const auto exiting = [] { return FLAG(g_Flags, GFLAG_EXITLOOP | GFLAG_APPCLOSE); };
    for (int i = 0; i < count && !exiting(); ++i) {
        const auto& e = events[i];
        if (e.kind == Event::Close) SETFLAG(g_Flags, GFLAG_APPCLOSE);
        else if (e.kind == Event::Cancel) cancel();
        else if (e.kind == Event::Focus) {
            elapsedMs = 0;
            if (!e.code) cancel();
            INITFLAG(g_Flags, GFLAG_APPACTIVE, e.code != 0);
            form.SystemEvent(e.code ? SYSEV_ACTIVATED : SYSEV_DEACTIVATING);
        }
        else if (FLAG(g_Flags, GFLAG_APPACTIVE)) dispatch(form, e);
    }
    if (!exiting() && touch.active && FLAG(g_Flags, GFLAG_APPACTIVE)) touch.update(elapsedMs);
}
}
