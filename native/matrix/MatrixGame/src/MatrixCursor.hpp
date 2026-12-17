// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixMap.hpp"

#define CURSOR_VISIBLE     1
#define CURSOR_REVERSEANIM 2

class CMatrixCursor : public CMain {
    DWORD m_CursorFlags = 0;
    CPoint m_Pos{0, 0};
    CPoint m_HotSpot{0, 0};
    std::wstring m_CurCursor;
    CTextureManaged *m_CursorTexture = nullptr;
    int m_CursorSize = 0;
#ifndef MATRIX_HOSTED
    HICON *m_CursorIcons = nullptr;
    HCURSOR m_OldCursor = SetCursor(nullptr);
#endif
    int m_FramesCnt = 0;
    int m_FrameInc = 0;
    int m_Frame = 0;
    int m_NextCursorTime = 0;
    int m_CursorTimePeriod = 0;
    int m_CursorInTexLine = 0;
    float m_TexSizeXInversed = 0, m_TexSizeYInversed = 0;
    float m_u0 = 0, m_v0 = 0, m_u1 = 0, m_v1 = 0;
    void CalcUV(void);

    int m_Time = 0;

public:
    CMatrixCursor() = default;
    ~CMatrixCursor(void) { Clear(); }

    void Draw(void) const;

    void Select(const std::wstring& name);
    void Takt(int ms);
    void Clear(void);
    void SetVisible(bool flag);

    const CPoint &GetPos(void) const { return m_Pos; }
    int GetPosX(void) const { return m_Pos.x; }
    int GetPosY(void) const { return m_Pos.y; }
    void SetPos(const CPoint &pos) { SetPos(pos.x, pos.y); }
    void SetPos(int xx, int yy) {
        m_Pos.x = xx;
        m_Pos.y = yy;
    }
};
