// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include <memory>
#include <span>
#include "Common.hpp"
#include "D3DControl.hpp"

class CMatrixMapGroup;

#define INSHORE_SPEED (0.0005f)

#define INSHOREWAVES_CNT 7
struct SInshorewave {
    static CTextureManaged *m_Tex;
    static int m_RefCount;

    static SInshorewave Create(int index, const D3DXVECTOR2 &pos, const D3DXVECTOR2 &dir);

    static void DrawBegin(void);
    static void DrawEnd(void);

    static void StaticInit(void) {
        m_Tex = NULL;
        m_RefCount = 0;
    }

    void Release(void);
    void Draw(void) const;

    int m_Index;

    D3DXVECTOR2 pos;
    D3DXVECTOR2 dir;
    float len;
    float t;
    float speed;
    float scale;
};

#define MATRIX_WATER_VERTEX_FORMAT (D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_TEX2)
struct SMatrixMapWaterVertex {
    D3DXVECTOR3 v;
    D3DXVECTOR3 n;
    float au, av;
    float tu, tv;
};

struct WaterMask {
    std::shared_ptr<CTextureManaged> texture;
    D3DXVECTOR3 uv; // offset and scale in the page
};

class WaterMasks {
    int remaining;
    int side = 0, slot = 0, pixelSize = 0;
    std::shared_ptr<CTextureManaged> page;
    D3DLOCKED_RECT lock{};

public:
    explicit WaterMasks(std::span<CMatrixMapGroup *const> groups);
    WaterMask Add(const BYTE (&alpha)[WATER_ALPHA_SIZE][WATER_ALPHA_SIZE]);
};

class CMatrixWater : public CMain {
    float h[WATER_SIZE * WATER_SIZE];
    int f[WATER_SIZE * WATER_SIZE];

    int m_angle;
    int m_next_time;

public:
    static constexpr float WaveAmplitude = 512.0f / 2500.0f;

    D3D_VB m_VB;
    D3D_IB m_IB;
    CTextureManaged *m_WaterTex1;
    CTextureManaged *m_WaterTex2;

    CMatrixWater(void);
    ~CMatrixWater();

    void Clear(void);
    void Init(void);

    bool IsReadyForDraw(void) const { return IS_VB(m_VB); }

    void BeforeDraw(void);
    void Draw(const D3DXMATRIX &m);
    void DrawShore(D3DXMATRIX m, std::span<CMatrixMapGroup *const> groups, int pass);

    void Takt(int step);
    void FillVB(int step);
};
