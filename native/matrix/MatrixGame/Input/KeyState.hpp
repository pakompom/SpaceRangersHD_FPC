#pragma once
#include <MatrixPlatform/Input.hpp>

namespace Input {
using Key = Matrix::Input::Key;
void onKeyDown(int vk);
void onKeyUp(int vk);
bool isVKeyPressed(int vk);
void clear();
}
