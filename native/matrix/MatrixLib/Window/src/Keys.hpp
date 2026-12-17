#pragma once
#include <MatrixPlatform/Input.hpp>
#ifdef MATRIX_SDL2
#include <SDL_keyboard.h>
#else
#include <SDL3/SDL_keyboard.h>
#endif
namespace Matrix::Windowing {
Input::Key translateKey(SDL_Keycode key, SDL_Scancode scan);
}
