// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#ifdef MATRIX_HOSTED
#include <MatrixPlatform/Battle.hpp>
// Shared engine code uses the same names for both host interfaces.
using SRobotsSettings = MatrixBattleSettings;
using SMGDRangersInterface = MatrixBattleServices;
#else
#include "MatrixGameDll.hpp"
#endif

#include <MatrixPlatform/Text.hpp>

namespace Base {
inline std::basic_string<RobotChar> robotText(std::wstring_view text) {
#ifdef _WIN32
    return std::wstring(text);
#else
    return Matrix::Text::toUtf16(text);
#endif
}
}

extern SMGDRangersInterface *g_RangersInterface;

// 0-exit to windows (terminate)
// 1-exit to main menu
// 2-loss
// 3-win
// 4-cancel
// +100-with error
extern int g_ExitState;
