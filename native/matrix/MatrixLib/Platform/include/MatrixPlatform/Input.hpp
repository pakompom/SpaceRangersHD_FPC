#pragma once
#include <bitset>
#include <cstdint>

namespace Matrix::Input {
// Stable game/configuration identifiers. Values retain the original bindings;
// they are translated at the platform boundary, not taken from SDL keycodes.
enum Key : std::uint8_t {
    Unknown = 0, MouseLeft = 1, MouseRight = 2, MouseMiddle = 4,
    MouseX1 = 5, MouseX2 = 6, Backspace = 8, Tab = 9, Enter = 13,
    Shift = 0x10, Control = 0x11, Alt = 0x12, Pause = 0x13, CapsLock = 0x14,
    Escape = 0x1b, Space = 0x20, PageUp = 0x21, PageDown = 0x22,
    End = 0x23, Home = 0x24, Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28,
    PrintScreen = 0x2c, Insert = 0x2d, Delete = 0x2e,
    Digit0 = '0', Digit1, Digit2, Digit3, Digit4, Digit5, Digit6, Digit7, Digit8, Digit9,
    A = 'A', B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z,
    LeftMeta = 0x5b, RightMeta = 0x5c, Menu = 0x5d,
    Pad0 = 0x60, Pad1, Pad2, Pad3, Pad4, Pad5, Pad6, Pad7, Pad8, Pad9,
    PadMultiply = 0x6a, PadAdd, PadSeparator, PadSubtract, PadDecimal, PadDivide,
    F1 = 0x70, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12,
    NumLock = 0x90, ScrollLock = 0x91,
    LeftShift = 0xa0, RightShift, LeftControl, RightControl, LeftAlt, RightAlt,
    Semicolon = 0xba, Plus, Comma, Minus, Period, Slash, Grave,
    LeftBracket = 0xdb, Backslash, RightBracket, Apostrophe, NonUSBackslash = 0xe2
};

// A frame-driven host supplies physical events in logical scene coordinates.
// Preserve contact identity and the device clock during a stalled frame.
struct Event {
    enum Kind {
        KeyDown, KeyUp, Motion, ButtonDown, ButtonUp, ButtonDouble, Wheel,
        Focus, Close, FingerDown, FingerMove, FingerUp, Cancel
    } kind;
    int code = 0; // binding ID or focus state
    int x = 0, y = 0;
    std::uint32_t timestamp = 0; // milliseconds, wraps at 32 bits
    float value = 0; // logical units per dp for touch, signed ticks for the wheel
    std::int64_t device = 0, finger = 0;
};

// A borrowed atlas of tightly spaced square RGBA frames.
struct CursorSheet {
    const void* rgba;
    int pitch, size, columns, count, hotX, hotY;
};

class State {
    std::bitset<256> held_;
public:
    void set(int key, bool down) noexcept {
        if (key > Unknown && key < 256) held_[static_cast<unsigned>(key)] = down;
    }
    bool pressed(int key) const noexcept {
        if (key <= Unknown || key >= 256) return false;
        if (key == Shift) return held_[Shift] || held_[LeftShift] || held_[RightShift];
        if (key == Control) return held_[Control] || held_[LeftControl] || held_[RightControl];
        if (key == Alt) return held_[Alt] || held_[LeftAlt] || held_[RightAlt];
        return held_[static_cast<unsigned>(key)];
    }
    void clear() noexcept { held_.reset(); }
};
}
