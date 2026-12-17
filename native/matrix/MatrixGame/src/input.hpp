#pragma once

#include <cstdint>
#include "../Input/KeyState.hpp"

enum EKeyAction : int; // predeclaration

namespace Input {
bool isKeyPressed(EKeyAction ka);
float actionStrength(EKeyAction action);
struct DriveAxes { float throttle, turn; };
DriveAxes driveAxes();
#ifdef MATRIX_HOSTED
float touchStrength(EKeyAction action) noexcept;
bool usingTouch() noexcept;
bool tracksHover() noexcept;
float touchScale() noexcept;
bool edgeScroll() noexcept;
void cancelPointers();
void drawTouchControls();
#endif
} // namespace Input

#define KEY_ESC 1
#define KEY_F1  59
#define KEY_F2  60
#define KEY_F3  61
#define KEY_F4  62
#define KEY_F5  63
#define KEY_F6  64
#define KEY_F7  65
#define KEY_F8  66
#define KEY_F9  67
#define KEY_F10 68
#define KEY_F11 87
#define KEY_F12 88

#define KEY_PAUSE 69

#define KEY_SLOCK 70
#define KEY_CLOCK 58
#define KEY_NLOCK 197

#define KEY_TILDA     41
#define KEY_RSLASH    53
#define KEY_LSLASH    43
#define KEY_COMMA     52
#define KEY_COLON     51
#define KEY_SEMICOLON 39
#define KEY_APOSTROF  40
#define KEY_LBRACKET  26
#define KEY_RBRACKET  27
#define KEY_MINUS     12
#define KEY_EQUAL     13

#define KEY_PADSLASH 181
#define KEY_PADSTAR  55
#define KEY_PADMINUS 74
#define KEY_PADPLUS  78
#define KEY_PADENTER 156
#define KEY_PADDEL   83
#define KEY_PAD0     82
#define KEY_PAD1     79
#define KEY_PAD2     80
#define KEY_PAD3     81
#define KEY_PAD4     75
#define KEY_PAD5     76
#define KEY_PAD6     77
#define KEY_PAD7     71
#define KEY_PAD8     72
#define KEY_PAD9     73

#define KEY_1 2
#define KEY_2 3
#define KEY_3 4
#define KEY_4 5
#define KEY_5 6
#define KEY_6 7
#define KEY_7 8
#define KEY_8 9
#define KEY_9 10
#define KEY_0 11

#define KEY_LEFT  203
#define KEY_RIGHT 205
#define KEY_UP    200
#define KEY_DOWN  208

#define KEY_BACKSPACE 14
#define KEY_TAB       15
#define KEY_ENTER     28
#define KEY_SPACE     57

#define KEY_INSERT 210
#define KEY_DELETE 211
#define KEY_HOME   199
#define KEY_END    207
#define KEY_PGUP   201
#define KEY_PGDN   209

#define KEY_LSHIFT 42
#define KEY_RSHIFT 54
#define KEY_LALT   56
#define KEY_RALT   184
#define KEY_LCTRL  29
#define KEY_RCTRL  157

#define KEY_LWIN 219
#define KEY_RWIN 220
#define KEY_MENU 221

#define KEY_Q 16
#define KEY_W 17
#define KEY_E 18
#define KEY_R 19
#define KEY_T 20
#define KEY_Y 21
#define KEY_U 22
#define KEY_I 23
#define KEY_O 24
#define KEY_P 25

#define KEY_A 30
#define KEY_S 31
#define KEY_D 32
#define KEY_F 33
#define KEY_G 34
#define KEY_H 35
#define KEY_J 36
#define KEY_K 37
#define KEY_L 38

#define KEY_Z 44
#define KEY_X 45
#define KEY_C 46
#define KEY_V 47
#define KEY_B 48
#define KEY_N 49
#define KEY_M 50

// ASCII commands/cheats use the historical key identifiers. Text editing must
// consume platform text events, since key presses do not encode Unicode text.
inline char VKey2Char(uint8_t key) {
    if (key >= Input::Key::A && key <= Input::Key::Z) return static_cast<char>(key);
    if (key >= Input::Key::Digit0 && key <= Input::Key::Digit9) return static_cast<char>(key);
    if (key == Input::Key::Space) return ' ';
    if (key == Input::Key::Slash) return '\\';
    if (key == Input::Key::Period) return '.';
    if (key == Input::Key::Grave) return '~';
    return 0;
}
