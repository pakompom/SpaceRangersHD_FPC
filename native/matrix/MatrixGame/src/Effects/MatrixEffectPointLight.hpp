// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include <vector>

// point light
#define POINTLIGHT_FVF   (D3DFVF_XYZ | D3DFVF_DIFFUSE | D3DFVF_TEX2)
#define POINTLIGHT_FVF_V (D3DFVF_XYZ | D3DFVF_DIFFUSE)

typedef struct {
    D3DXVECTOR3 p;  // Vertex position
    DWORD color;
    float tu0, tv0;  // Vertex texture coordinates
    float tu1, tv1;  // Vertex texture coordinates
    // float       tu;
} SPointLightVertex;

typedef struct {
    D3DXVECTOR3 p;  // Vertex position
    DWORD color;
} SPointLightVertexV;

#define POINTLIGHT_ALTITUDE (0.7f)

#define POINTLIGHT_BILLSCALE 1

struct SMatrixMapPoint;

struct SMapPointLight {
    SMatrixMapPoint *mp;
    float lum;
    int addlum_r, addlum_g, addlum_b;
};

class CMatrixEffectPointLight : public CMatrixEffect {
    D3DXVECTOR3 m_Pos;
    float m_Radius;
    DWORD m_Color;
    DWORD m_InitColor;

    float m_KillTime;
    float m_Time;
    float _m_KT;

    D3DXVECTOR3 m_BoundsMin{}, m_BoundsMax{};
    std::vector<SPointLightVertexV> m_Lit;
    std::vector<SPointLightVertex> m_Textured;
    std::vector<WORD> m_Indices;

    CTextureManaged *m_Tex;

    CBillboard *m_Bill;

    std::vector<SMapPointLight> m_PointLum;

    CMatrixEffectPointLight(const D3DXVECTOR3 &pos, float r, DWORD color, bool drawbill = false);
    virtual ~CMatrixEffectPointLight();

    template <class Vertex> void BuildLand(std::vector<Vertex> &vertices);

    void UpdateData(void);
    void RemoveColorData(void);
    void AddColorData(void);

public:
    friend class CMatrixEffect;

    void SetPosAndRadius(const D3DXVECTOR3 &pos, float r) {
        ASSERT(r > 0);
        m_Pos = pos;
        m_Radius = r;
        UpdateData();
    }

    void SetPos(const D3DXVECTOR3 &pos) {
        m_Pos = pos;
        UpdateData();
    }

    void SetColor(DWORD c) {
        if (m_Color == c) return;
        if (m_Bill) {
            m_Bill->SetColor(c);
        }
        RemoveColorData();
        m_Color = c;
        AddColorData();
    }

    void SetRadius(float r) {
        if (m_Radius == r) return;
        ASSERT(r > 0);
        m_Radius = r;
        UpdateData();
    }

    void SetColorAndRadius(DWORD c, float r) {
        if (r == m_Radius) {
            SetColor(c);
            return;
        }
        m_Color = c;
        SetRadius(r);
    }

    void Kill(float time);

    DWORD GetColor(void) { return m_Color; }

    virtual void BeforeDraw(void) override {
        if (FLAG(m_before_draw_done, BDDF_PLIGHT))
            return;
        if (m_Tex)
            m_Tex->Preload();

        SETFLAG(m_before_draw_done, BDDF_PLIGHT);
    };
    virtual void Draw(void) const override;
    virtual void Takt(float step) override;
    virtual void Release(void) override;

    virtual int Priority(void) override;
};
