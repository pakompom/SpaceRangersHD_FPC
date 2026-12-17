#include "Test.hpp"
#include "KeyState.hpp"

int main() {
    using namespace Input;
    onKeyDown(Key::LeftShift); onKeyDown(Key::RightShift);
    CHECK(isVKeyPressed(Key::Shift));
    onKeyUp(Key::LeftShift);
    CHECK(isVKeyPressed(Key::Shift) && !isVKeyPressed(Key::LeftShift));
    onKeyUp(Key::RightShift); CHECK(!isVKeyPressed(Key::Shift));
    onKeyDown(Key::RightControl); onKeyDown(Key::MouseLeft); onKeyDown(Key::W);
    CHECK(isVKeyPressed(Key::Control) && isVKeyPressed(Key::MouseLeft) && isVKeyPressed(Key::W));
    onKeyDown(-1); onKeyDown(256 + Key::A);
    CHECK(!isVKeyPressed(-1) && !isVKeyPressed(256 + Key::A) && !isVKeyPressed(Key::A));
    clear();
    for (int i = 0; i < 256; ++i) CHECK(!isVKeyPressed(i));
    CHECK(Key::W == 0x57 && Key::Shift == 0x10); // original config identifiers
}
