// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixLoadProgress.hpp"
#include "BattleHost.hpp"
#include "Math3D.hpp"
#include <stdexcept>

static SLoadProcessProps lp_props[] = {
        {L"Preloading robots", 70},
        {L"Loading map", 300},
        {L"Preparing objects", 150},
        {L"Preparing Interface", 30},

};

CLoadProgress::CLoadProgress(void) {
    m_CurLoadProcess = -1;
    const int n = sizeof(lp_props) / sizeof(SLoadProcessProps);
    m_fullsize = 0;
    for (int i = 0; i < n; ++i) {
        m_fullsize += lp_props[i].len;
    }

    m_cursizedone = 0;
    m_fullsize1 = 1.0f / float(m_fullsize);

    m_lastacc = 0;
}

void CLoadProgress::SetCurLP(int lp) {
    if (m_CurLoadProcess >= 0) {
        m_cursizedone += lp_props[m_CurLoadProcess].len;
    };
    m_CurLoadProcess = lp;

#if defined(_DEBUG) && !defined(MATRIX_HOSTED)
    OutputDebugStringW(utils::format(L"\n%ls", lp_props[lp].description).c_str());
#endif
}
void CLoadProgress::SetCurLPPos(int i) {
    float k = m_fullsize1 * (m_cursizedone + ((m_cur_lp_size1 * float(i)) * lp_props[m_CurLoadProcess].len));

    int ac = Float2Int(k * LPACCURACY);
    if (ac > m_lastacc) {
        if (g_RangersInterface) {
#ifdef MATRIX_HOSTED
            if (!g_RangersInterface->m_ProgressBar(float(ac) / LPACCURACY))
                throw std::runtime_error("Planetary battle loading cancelled");
#else
            g_RangersInterface->m_ProgressBar(float(ac) / LPACCURACY);
#endif
        }

#if defined(_DEBUG) && !defined(MATRIX_HOSTED)
        OutputDebugStringW(utils::format(L"\n%d", ac).c_str());
#endif

        m_lastacc = ac;
    }
}
