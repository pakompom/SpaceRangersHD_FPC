#include "KeyState.hpp"

namespace Input {
namespace { Matrix::Input::State keys; }
void onKeyDown(int key) { keys.set(key, true); }
void onKeyUp(int key) { keys.set(key, false); }
void clear() { keys.clear(); }
bool isVKeyPressed(int key) { return keys.pressed(key); }
}
