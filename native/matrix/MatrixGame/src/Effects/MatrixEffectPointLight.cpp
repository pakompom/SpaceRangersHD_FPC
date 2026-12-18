// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <new>
#include <type_traits>
#include <utility>

#include "MatrixEffect.hpp"
#include "../MatrixMap.hpp"
#include "../TerrainStrip.hpp"
#include <math.h>

#include "MatrixEffectPointLight.hpp"

CMatrixEffectPointLight::CMatrixEffectPointLight(const D3DXVECTOR3 &pos, float r, DWORD color, bool drawbill)
  : CMatrixEffect(), m_Pos(pos), m_Radius(r), m_Color(color), m_Time(0), m_Bill(nullptr)
{
    DTRACE();

    m_EffectType = EFFECT_POINT_LIGHT;
    ELIST_ADD(EFFECT_POINT_LIGHT);

    if (!g_Config.m_VertexLight) {
        m_Tex = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, TEXTURE_PATH_POINTLIGHT);
    }
    else {
        m_Tex = NULL;
    }

    if (drawbill) {
        m_Bill = (CBillboard *)HAlloc(sizeof(CBillboard), m_Heap);
        if (m_BBTextures[BBT_POINTLIGHT].IsIntense()) {
            new(m_Bill) CBillboard(TRACE_PARAM_CALL pos, r * POINTLIGHT_BILLSCALE, 0, color,
                                           m_BBTextures[BBT_POINTLIGHT].tex);
        }
        else {
            new(m_Bill) CBillboard(TRACE_PARAM_CALL pos, r * POINTLIGHT_BILLSCALE, 0, color,
                                           &m_BBTextures[BBT_POINTLIGHT].bbt);
        }
    }

    UpdateData();
}

CMatrixEffectPointLight::~CMatrixEffectPointLight() {
    DTRACE();

    ELIST_DEL(EFFECT_POINT_LIGHT);

    RemoveColorData();

    if (m_Bill) {
        m_Bill->Release();
        HFree(m_Bill, m_Heap);
    }
}

template <class Vertex>
void CMatrixEffectPointLight::BuildLand(std::vector<Vertex> &vertices) {
    DTRACE();
    constexpr bool vertexLight = std::is_same_v<Vertex, SPointLightVertexV>;
    struct Sample : TerrainSample {
        D3DXVECTOR3 pos;
        SMatrixMapPoint *point = nullptr;
        float lum;
    };

    const int left = Float2Int((m_Pos.x - m_Radius) * INVERT(GLOBAL_SCALE)) - 1;
    const int top = Float2Int((m_Pos.y - m_Radius) * INVERT(GLOBAL_SCALE)) - 1;
    const int width = Float2Int((m_Pos.x + m_Radius) * INVERT(GLOBAL_SCALE)) + 2 - left;
    const int height = Float2Int((m_Pos.y + m_Radius) * INVERT(GLOBAL_SCALE)) + 2 - top;
    m_BoundsMin = {left * GLOBAL_SCALE, top * GLOBAL_SCALE, m_Pos.z};
    m_BoundsMax = {(left + width - 1) * GLOBAL_SCALE, (top + height - 1) * GLOBAL_SCALE, m_Pos.z};
    const D3DXVECTOR3 center(m_Pos.x - m_BoundsMin.x, m_Pos.y - m_BoundsMin.y, m_Pos.z);
    const float invRadius = INVERT(m_Radius);

    // Keep the part over open water, but only real map points receive light.
    // Updates run serially. Reuse the temporary grid across all moving lights.
    static std::vector<Sample> grid;
    grid.assign(width * height, Sample{});
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            auto &sample = grid[y * width + x];
            sample.pos = {x * GLOBAL_SCALE, y * GLOBAL_SCALE, WATER_LEVEL};
            const int mx = left + x, my = top + y;
            if (mx >= 0 && mx <= g_MatrixMap->m_Size.x && my >= 0 && my <= g_MatrixMap->m_Size.y) {
                sample.point = g_MatrixMap->PointGet(mx, my);
                sample.pos.z = std::max(WATER_LEVEL, sample.point->z + POINTLIGHT_ALTITUDE);
            }
            const auto delta = (center - sample.pos) * invRadius;
            const float lum = 1.0f - D3DXVec3LengthSq(&delta);
            sample.outside = lum < 0;
            sample.lum = std::max(0.0f, lum);
        }
    }

    vertices.clear();
    vertices.reserve(grid.size());
    auto emit = [&](const Sample &sample) {
        m_BoundsMin.z = std::min(m_BoundsMin.z, sample.pos.z);
        m_BoundsMax.z = std::max(m_BoundsMax.z, sample.pos.z);
        if (sample.point && sample.lum > 0)
            m_PointLum.push_back({sample.point, sample.lum, 0, 0, 0});
        if constexpr (vertexLight) {
            const DWORD alpha = Float2Int(sample.lum * 255);
            vertices.push_back({sample.pos, (alpha << 24) | 0x00FFFFFF});
        }
        else {
            const auto uv = (center - sample.pos) * invRadius * 0.5f + D3DXVECTOR3(0.5f, 0.5f, 0.5f);
            vertices.push_back({sample.pos, 0, uv.x, uv.y, uv.z, 0.5f});
        }
    };
    m_Indices = BuildTerrainStrip(grid, width, emit, [](int, int) { return true; }, std::move(m_Indices));
}

void CMatrixEffectPointLight::UpdateData() {
    DTRACE();
    RemoveColorData();
    m_PointLum.clear();

    if (m_Bill) {
        m_Bill->SetPos(m_Pos);
        m_Bill->SetColor(m_Color);
        m_Bill->SetScale(m_Radius * POINTLIGHT_BILLSCALE);
    }

    if (g_Config.m_VertexLight) {
        BuildLand(m_Lit);
    }
    else {
        BuildLand(m_Textured);
    }
    AddColorData();
    g_MatrixMap->MarkNeedRecalcTerainColor();
}

void CMatrixEffectPointLight::RemoveColorData(void)
{
    if (m_PointLum.empty())
    {
        return;
    }

    for (auto& item : m_PointLum)
    {
        item.mp->lum_r -= item.addlum_r;
        item.mp->lum_g -= item.addlum_g;
        item.mp->lum_b -= item.addlum_b;
    }
}

void CMatrixEffectPointLight::AddColorData(void)
{
    if (m_PointLum.empty())
    {
        return;
    }

    for (auto& item : m_PointLum)
    {
        item.addlum_r = Float2Int(item.lum * float((m_Color >> 16) & 255));
        item.addlum_g = Float2Int(item.lum * float((m_Color >> 8) & 255));
        item.addlum_b = Float2Int(item.lum * float((m_Color >> 0) & 255));

        item.mp->lum_r += item.addlum_r;
        item.mp->lum_g += item.addlum_g;
        item.mp->lum_b += item.addlum_b;
    }

    g_MatrixMap->MarkNeedRecalcTerainColor();
}

void CMatrixEffectPointLight::Draw(void) const
{
    DTRACE();

    if (m_Bill)
        m_Bill->Sort(g_MatrixMap->m_Camera.GetViewMatrix());
    if (m_Indices.empty())
        return;

    // Stream visible strips straight from their last simulation update.
    // The local origin keeps texture and lighting coordinates unchanged.
    D3DXMATRIX m(g_MatrixMap->GetIdentityMatrix());
    m._41 = m_BoundsMin.x;
    m._42 = m_BoundsMin.y;
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));
    auto draw = [&](const auto &vertices, DWORD fvf) {
        // Later effects inherit the light's blend and depth state even when
        // the strip misses the viewport. Cull only the geometry.
        if (!g_MatrixMap->m_Camera.IsBoxVisible(m_BoundsMin, m_BoundsMax))
            return;
        ASSERT_DX(g_D3DD->SetFVF(fvf));
        ASSERT_DX(g_D3DD->DrawIndexedPrimitiveUP(D3DPT_TRIANGLESTRIP, 0, UINT(vertices.size()), UINT(m_Indices.size() - 2),
                                                m_Indices.data(), D3DFMT_INDEX16, vertices.data(), sizeof(vertices[0])));
    };

    g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, m_Color);
    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    if (g_Config.m_VertexLight) {
        SetColorOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_TFACTOR);
        SetAlphaOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_TFACTOR);
        SetColorOpDisable(1);
        draw(m_Lit, POINTLIGHT_FVF_V);
    }
    else {
        g_D3DD->SetTexture(0, m_Tex->Tex());
        g_D3DD->SetTexture(1, m_Tex->Tex());

        ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXCOORDINDEX, 0));
        ASSERT_DX(g_D3DD->SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, 1));

        SetColorOpSelect(0, D3DTA_TEXTURE | D3DTA_COMPLEMENT);
        SetAlphaOpSelect(0, D3DTA_TEXTURE);

        SetColorOp(1, D3DTOP_SUBTRACT, D3DTA_CURRENT, D3DTA_TEXTURE);
        SetAlphaOpSelect(1, D3DTA_CURRENT);

        SetColorOpAnyOrder(2, D3DTOP_MODULATE, D3DTA_CURRENT, D3DTA_TFACTOR);
        SetAlphaOpSelect(2, D3DTA_CURRENT);
        SetColorOpDisable(3);

        draw(m_Textured, POINTLIGHT_FVF);
    }

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
}

void CMatrixEffectPointLight::Takt(float step) {
    DTRACE();

    if (FLAG(m_Flags, PLF_KIP)) {
        if (m_Time < m_KillTime) {
            int a2 = int((m_InitColor >> 24) & 255);
            int r2 = int((m_InitColor >> 16) & 255);
            int g2 = int((m_InitColor >> 8) & 255);
            int b2 = int((m_InitColor >> 0) & 255);

            float k = float(m_KillTime - m_Time) * _m_KT;

            int a = Float2Int(k * a2);
            int r = Float2Int(k * r2);
            int g = Float2Int(k * g2);
            int b = Float2Int(k * b2);
            SetColor((a << 24) | (r << 16) | (g << 8) | b);
        }
        else {
#ifdef _DEBUG
            g_MatrixMap->SubEffect(DEBUG_CALL_INFO, this);
#else
            g_MatrixMap->SubEffect(this);
#endif
            return;
        }
    }
    m_Time += step;
}

void CMatrixEffectPointLight::Release(void) {
    DTRACE();
    SetDIP();
    HDelete(CMatrixEffectPointLight, this, m_Heap);
}

void CMatrixEffectPointLight::Kill(float time) {
    SETFLAG(m_Flags, PLF_KIP);
    m_KillTime = m_Time + time;
    m_InitColor = m_Color;
    _m_KT = INVERT(time);
}

int CMatrixEffectPointLight::Priority(void) {
    return g_MatrixMap->m_Camera.IsInFrustum(m_Pos) ? (500) : (5);
}
