// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#ifndef CBILLBOARD_HEADER
#define CBILLBOARD_HEADER

#include "D3DControl.hpp"

#include <cmath>

#define BILLBOARD_FVF (D3DFVF_XYZ | D3DFVF_DIFFUSE | D3DFVF_TEX1)
struct SBillboardVertex {
    D3DXVECTOR3 p;  // Vertex position
    DWORD color;
    float tu, tv;  // Vertex texture coordinates
};

struct SBillboardTexture {
    float tu0, tv0;
    float tu1, tv1;
};

class CBillboard : public Base::CMain {
    static D3D_VB m_VB;
    static D3D_IB m_IB;

    static CTextureManaged *m_SortableTex;
    bool m_Intense;

public:
#ifdef _DEBUG
    DWORD release_called;
    const char *m_file;
    int m_line;
#endif
    D3DXVECTOR3 m_Pos;  // sortable center
private:
    float m_Scale;  // sortable scale
    DWORD m_Color;  // diffuse color

    union {
        const SBillboardTexture *m_Texture;
        CTextureManaged *m_Tex;
    };

    float m_Cos, m_Sin;
    D3DXVECTOR2 m_Offset;

    void UpdateVBSlot(SBillboardVertex *vb, const D3DXMATRIX &iview) const;

public:
    CBillboard(void) {
#ifdef _DEBUG
        release_called = true;
#endif
    };

    static void Init(void);    // prepare VB
    static void Deinit(void);  // prepare VB

    CBillboard(TRACE_PARAM_DEF const D3DXVECTOR3 &pos, float scale, float angle, DWORD color,
               const SBillboardTexture *tex);  // sorted
    CBillboard(TRACE_PARAM_DEF const D3DXVECTOR3 &pos, float scale, float angle, DWORD color,
               CTextureManaged *tex);  // intense
    ~CBillboard();

    void Release(void);

    struct View {
        const D3DXMATRIX &inverse;
        const D3DXVECTOR3 &eye;
        const SPlane *sides[4];
        float margin;
    };
    static void SortEndDraw(const View &view);

    void Sort(const D3DXMATRIX &sort) const;
    void SortIntense(void) const;

    void DrawNow(const D3DXMATRIX &iview);

    static void BeforeDraw(void) { m_SortableTex->Preload(); }

    void SetAngle(float angle, float dx, float dy) {
        m_Cos = std::cos(angle);
        m_Sin = std::sin(angle);
        m_Offset = {dx, dy};
    }

    void SetPos(const D3DXVECTOR3 &pos) { m_Pos = pos; }
    const D3DXVECTOR3 &GetPos(void) { return m_Pos; }
    void DisplaceTo(const D3DXVECTOR2 &d) { m_Offset = d; }
    void SetScale(float scale) { m_Scale = scale; }
    float GetScale(void) const { return m_Scale; }
    void SetAlpha(BYTE a) { m_Color = (m_Color & 0x00FFFFFF) | (a << 24); }
    void SetColor(DWORD c) { m_Color = c; }

    static void SetSortTexture(CTextureManaged *st) { m_SortableTex = st; };
};

class CBillboardLine : public CMain {
    float m_Width;
    DWORD m_Color;
    CTextureManaged *m_Tex;

    D3DXVECTOR3 m_Pos0, m_Pos1;

#ifdef _DEBUG
public:
    bool release_called;
    const char *m_file;
    int m_line;
#endif

public:
    friend void CBillboard::SortEndDraw(const CBillboard::View &view);

    CBillboardLine(void) {
#ifdef _DEBUG
        release_called = true;
#endif
    }
    CBillboardLine(TRACE_PARAM_DEF const D3DXVECTOR3 &pos0, const D3DXVECTOR3 &pos1, float width, DWORD color,
                   CTextureManaged *tex);
    ~CBillboardLine();

    void Release(void);

    void DrawNow(const D3DXVECTOR3 &campos) const;
    void AddToDrawQueue(void) const;
    void UpdateVBSlot(SBillboardVertex *vb, const D3DXVECTOR3 &campos) const;

    void SetPos(const D3DXVECTOR3 &pos0, const D3DXVECTOR3 &pos1) {
        m_Pos0 = pos0;
        m_Pos1 = pos1;
    }
    void SetWidth(float w) { m_Width = w; };
    void SetAlpha(BYTE a) { m_Color = (m_Color & 0x00FFFFFF) | (a << 24); }
    void SetColor(DWORD c) { m_Color = c; }

    const D3DXVECTOR3 &GetPos0(void) { return m_Pos0; }
    const D3DXVECTOR3 &GetPos1(void) { return m_Pos1; }
};

#endif