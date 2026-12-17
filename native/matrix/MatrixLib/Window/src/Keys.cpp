#include "Keys.hpp"
namespace Matrix::Windowing {
Input::Key translateKey(SDL_Keycode key, SDL_Scancode scan) {
    using K = Input::Key;
    // Latin layouts use their logical letters. Non-Latin layouts retain the
    // conventional control positions; committed text arrives separately.
    if (key >= 'a' && key <= 'z') return static_cast<K>(K::A + key - 'a');
    if (key >= 'A' && key <= 'Z') return static_cast<K>(key);
    if (scan >= SDL_SCANCODE_A && scan <= SDL_SCANCODE_Z) return static_cast<K>(K::A + static_cast<int>(scan) - SDL_SCANCODE_A);
    if (scan >= SDL_SCANCODE_1 && scan <= SDL_SCANCODE_9) return static_cast<K>(K::Digit1 + static_cast<int>(scan) - SDL_SCANCODE_1);
    if (scan == SDL_SCANCODE_0) return K::Digit0;
    if (scan >= SDL_SCANCODE_F1 && scan <= SDL_SCANCODE_F12) return static_cast<K>(K::F1 + static_cast<int>(scan) - SDL_SCANCODE_F1);
    if (scan >= SDL_SCANCODE_KP_1 && scan <= SDL_SCANCODE_KP_9) return static_cast<K>(K::Pad1 + static_cast<int>(scan) - SDL_SCANCODE_KP_1);
    switch (scan) {
        case SDL_SCANCODE_ESCAPE: return K::Escape;
        case SDL_SCANCODE_RETURN: case SDL_SCANCODE_KP_ENTER: return K::Enter;
        case SDL_SCANCODE_BACKSPACE: return K::Backspace;
        case SDL_SCANCODE_TAB: return K::Tab;
        case SDL_SCANCODE_SPACE: return K::Space;
        case SDL_SCANCODE_LSHIFT: return K::LeftShift;
        case SDL_SCANCODE_RSHIFT: return K::RightShift;
        case SDL_SCANCODE_LCTRL: return K::LeftControl;
        case SDL_SCANCODE_RCTRL: return K::RightControl;
        case SDL_SCANCODE_LALT: return K::LeftAlt;
        case SDL_SCANCODE_RALT: return K::RightAlt;
        case SDL_SCANCODE_LGUI: return K::LeftMeta;
        case SDL_SCANCODE_RGUI: return K::RightMeta;
        case SDL_SCANCODE_CAPSLOCK: return K::CapsLock;
        case SDL_SCANCODE_NUMLOCKCLEAR: return K::NumLock;
        case SDL_SCANCODE_SCROLLLOCK: return K::ScrollLock;
        case SDL_SCANCODE_PAUSE: return K::Pause;
        case SDL_SCANCODE_PRINTSCREEN: return K::PrintScreen;
        case SDL_SCANCODE_APPLICATION: return K::Menu;
        case SDL_SCANCODE_INSERT: return K::Insert;
        case SDL_SCANCODE_DELETE: return K::Delete;
        case SDL_SCANCODE_HOME: return K::Home;
        case SDL_SCANCODE_END: return K::End;
        case SDL_SCANCODE_PAGEUP: return K::PageUp;
        case SDL_SCANCODE_PAGEDOWN: return K::PageDown;
        case SDL_SCANCODE_LEFT: return K::Left;
        case SDL_SCANCODE_RIGHT: return K::Right;
        case SDL_SCANCODE_UP: return K::Up;
        case SDL_SCANCODE_DOWN: return K::Down;
        case SDL_SCANCODE_MINUS: return K::Minus;
        case SDL_SCANCODE_EQUALS: return K::Plus;
        case SDL_SCANCODE_LEFTBRACKET: return K::LeftBracket;
        case SDL_SCANCODE_RIGHTBRACKET: return K::RightBracket;
        case SDL_SCANCODE_BACKSLASH: return K::Backslash;
        case SDL_SCANCODE_NONUSBACKSLASH: return K::NonUSBackslash;
        case SDL_SCANCODE_SEMICOLON: return K::Semicolon;
        case SDL_SCANCODE_APOSTROPHE: return K::Apostrophe;
        case SDL_SCANCODE_GRAVE: return K::Grave;
        case SDL_SCANCODE_COMMA: return K::Comma;
        case SDL_SCANCODE_PERIOD: return K::Period;
        case SDL_SCANCODE_SLASH: return K::Slash;
        case SDL_SCANCODE_KP_0: return K::Pad0;
        case SDL_SCANCODE_KP_PERIOD: return K::PadDecimal;
        case SDL_SCANCODE_KP_PLUS: return K::PadAdd;
        case SDL_SCANCODE_KP_MINUS: return K::PadSubtract;
        case SDL_SCANCODE_KP_MULTIPLY: return K::PadMultiply;
        case SDL_SCANCODE_KP_DIVIDE: return K::PadDivide;
        default: return K::Unknown;
    }
}
}
