// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include "Touch.hpp"

class CFormMatrixGame;

namespace Input {
// One input state for the lifetime of the active game form. Physical keys
// remain independent of touch actions, including when both are held.
class BattleInput {
    float wheel = 0;
    bool drawn = false;
    void cancel();
    void dispatch(CFormMatrixGame& form, const Event& event);

public:
    TouchControls touch;
    bool scrolling = false;
    explicit BattleInput(float touchScale);
    ~BattleInput();
    BattleInput(const BattleInput&) = delete;
    BattleInput& operator=(const BattleInput&) = delete;
    void cancelPointers();
    void process(CFormMatrixGame& form, const Event* events, int count, int& elapsedMs, bool edgeScroll);
    void frameDrawn() { drawn = true; }
};
}
