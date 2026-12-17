#include "input.hpp"
#include "MatrixConfig.hpp"
#include <algorithm>

extern CMatrixConfig g_Config;
namespace Input {
float actionStrength(EKeyAction action) {
    if (action < 0 || action >= KA_LAST) return 0;
    if (isVKeyPressed(g_Config.m_KeyActions[action])) return 1;
#ifdef MATRIX_HOSTED
    if (action >= KA_UNIT_FORWARD && action <= KA_FIRE) return touchStrength(action);
#endif
    return 0;
}

DriveAxes driveAxes() {
    const auto strength = [](EKeyAction primary, EKeyAction alternate) {
        return std::max(actionStrength(primary), actionStrength(alternate));
    };
    float throttle = strength(KA_UNIT_FORWARD, KA_UNIT_FORWARD_ALT);
    if (!throttle) throttle = -strength(KA_UNIT_BACKWARD, KA_UNIT_BACKWARD_ALT);
    float turn = -strength(KA_UNIT_LEFT, KA_UNIT_LEFT_ALT);
    if (!turn) turn = strength(KA_UNIT_RIGHT, KA_UNIT_RIGHT_ALT);
    return {throttle, turn};
}

bool isKeyPressed(EKeyAction action) { return actionStrength(action) > 0; }
}
