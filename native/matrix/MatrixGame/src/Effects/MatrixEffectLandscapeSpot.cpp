// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixEffect.hpp"
#include "../MatrixMap.hpp"
#include <algorithm>
#include <math.h>

#include "MatrixEffectLandscapeSpot.hpp"
#include "../TerrainStrip.hpp"
#include "../MatrixInstantDraw.hpp"

////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////

CMatrixEffectLandscapeSpot *CMatrixEffectLandscapeSpot::m_First;
CMatrixEffectLandscapeSpot *CMatrixEffectLandscapeSpot::m_Last;

#define TIME_TO_OFF (0.1f)
#define TIME_TO_ON  (0.03f)
void SpotTaktConstant(CMatrixEffectLandscapeSpot *spot, float) {
    DTRACE();
    if (spot->m_LifeTime > spot->m_Props->ttl) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, spot);
#else
        g_MatrixMap->SubEffect(spot);
#endif

        return;
    }

    float k = (float(spot->m_Props->ttl - spot->m_LifeTime) / float(spot->m_Props->ttl));

    if (k < TIME_TO_OFF) {
        byte c = byte(k * (1.0f / TIME_TO_OFF) * 255);

        // byte c = byte(k * 255.0f);

        spot->m_Color = (spot->m_Color & 0x00FFFFFF) + (c << 24);
    }
    else {
        spot->m_Color = (spot->m_Color & 0x00FFFFFF) + (255 << 24);
    }
}

void SpotTaktVoronka(CMatrixEffectLandscapeSpot *spot, float) {
    DTRACE();
    if (spot->m_LifeTime > spot->m_Props->ttl) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, spot);
#else
        g_MatrixMap->SubEffect(spot);
#endif
        return;
    }

    float k = (float(spot->m_Props->ttl - spot->m_LifeTime) / float(spot->m_Props->ttl));

    if (k < TIME_TO_OFF) {
        byte c = byte(k * (1.0 / TIME_TO_OFF) * 255);
        spot->m_Color = (spot->m_Color & 0x00FFFFFF) + (c << 24);
    }
    else {
        if (k > (1.0f - TIME_TO_ON)) {
            byte c = byte((1.0 - k) * (1.0 / TIME_TO_ON) * 255);
            spot->m_Color = (spot->m_Color & 0x00FFFFFF) + (c << 24);
        }
        else
            spot->m_Color = 0xFFFFFFFF;
    }
}
#undef TIME_TO_ON
#undef TIME_TO_OFF

void SpotTaktAlways(CMatrixEffectLandscapeSpot *, float) {
    DTRACE();
}

void SpotTaktMoveTo(CMatrixEffectLandscapeSpot *spot, float) {
    DTRACE();
    if (spot->m_LifeTime > spot->m_Props->ttl) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, spot);
#else
        g_MatrixMap->SubEffect(spot);
#endif
        return;
    }
    float k = 1.0f - (float(spot->m_Props->ttl - spot->m_LifeTime) / float(spot->m_Props->ttl));

    byte a = byte((1.0f - KSCALE(k, 0.5f, 1.0f)) * 255);
    byte r = byte((1.0f - KSCALE(k, 0.3f, 1.0f)) * 255);
    byte g = byte((1.0f - KSCALE(k, 0.3f, 0.7f)) * 255);
    byte b = byte((1.0f - KSCALE(k, 0.0f, 1.0f)) * 255);

    spot->m_Color = (a << 24) | (r << 16) | (g << 8) | (b);
}

void SpotTaktPointlight(CMatrixEffectLandscapeSpot *spot, float) {
    DTRACE();
    if (spot->m_LifeTime > spot->m_Props->ttl) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, spot);
#else
        g_MatrixMap->SubEffect(spot);
#endif
        return;
    }
    float k = 1.0f - (float(spot->m_Props->ttl - spot->m_LifeTime) / float(spot->m_Props->ttl));

    byte c = byte((1.0f - KSCALE(k, 0.0f, 0.7f)) * 255);
    byte r = byte((1.0f - KSCALE(k, 0.0f, 1.0f)) * 255);

    spot->m_Color = 0xFF000000 | (r << 16) | (c << 8) | (c);
}

void SpotTaktPlasmaHit(CMatrixEffectLandscapeSpot *spot, float) {
    DTRACE();
    if (spot->m_LifeTime > spot->m_Props->ttl) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, spot);
#else
        g_MatrixMap->SubEffect(spot);
#endif
        return;
    }

    float k = 1.0f - (float(spot->m_Props->ttl - spot->m_LifeTime) / float(spot->m_Props->ttl));

    byte a = byte((1.0f - KSCALE(k, 0.5f, 1.0f)) * 255);
    byte r = byte((1.0f - KSCALE(k, 0.3f, 1.0f)) * 255);
    byte g = byte((1.0f - KSCALE(k, 0.3f, 0.7f)) * 255);
    byte b = byte((1.0f - KSCALE(k, 0.0f, 1.0f)) * 255);

    spot->m_Color = (a << 24) | (r << 16) | (g << 8) | (b);
}

void CMatrixEffectLandscapeSpot::BuildLand(const D3DXVECTOR2 &pos, float angle, float scale) {
    DTRACE();

    float sine, cosine;
    SinCos(angle, &sine, &cosine);
    const float c = SPOT_SIZE * scale * cosine, s = SPOT_SIZE * scale * sine;
    float sx = 1, sy = 1;
    if (FLAG(m_Props->flags, LSFLAG_SCALE_BY_NORMAL)) {
        D3DXVECTOR3 normal;
        g_MatrixMap->GetNormal(&normal, pos.x, pos.y);
        sx = float(acos(fabs(normal.x)) * (2.0 / M_PI));
        sy = float(acos(fabs(normal.y)) * (2.0 / M_PI));
    }

    const D3DXVECTOR2 p[] = {
        {pos.x + (-c + s) * sx, pos.y + (-s - c) * sy},
        {pos.x + ( c + s) * sx, pos.y + ( s - c) * sy},
        {pos.x + ( c - s) * sx, pos.y + ( s + c) * sy},
        {pos.x + (-c - s) * sx, pos.y + (-s + c) * sy},
    };
    CRect rect(g_MatrixMap->m_Size.x, g_MatrixMap->m_Size.y, 0, 0);
    for (const auto &corner : p) {
        const int x = Float2Int(corner.x * INVERT(GLOBAL_SCALE));
        const int y = Float2Int(corner.y * INVERT(GLOBAL_SCALE));
        rect.left = std::min(rect.left, x - 1);
        rect.right = std::max(rect.right, x + 1);
        rect.top = std::min(rect.top, y - 1);
        rect.bottom = std::max(rect.bottom, y + 1);
    }
    rect.left = std::max(0, rect.left);
    rect.top = std::max(0, rect.top);
    rect.right = std::min(g_MatrixMap->m_Size.x - 1, rect.right);
    rect.bottom = std::min(g_MatrixMap->m_Size.y - 1, rect.bottom);
    if (rect.IsEmpty())
        return;

    // Project the grid onto the rotated footprint. Retain the original
    // bilinear terms for the rounded coordinates of the four corners.
    const double b11 = p[2].x - p[3].x - p[1].x + p[0].x;
    const double b12 = -(p[2].y - p[3].y - p[1].y + p[0].y);
    const double b13 = (p[3].x - p[0].x) * (p[0].y - p[1].y) - (p[0].x - p[1].x) * (p[3].y - p[0].y);
    const double c11 = p[3].x - p[0].x, c12 = -(p[3].y - p[0].y);
    const double b21 = p[3].x - p[0].x - p[2].x + p[1].x;
    const double b22 = -(p[3].y - p[0].y - p[2].y + p[1].y);
    const double b23 = (p[0].x - p[1].x) * (p[1].y - p[2].y) - (p[1].x - p[2].x) * (p[0].y - p[1].y);
    const double c21 = p[0].x - p[1].x, c22 = -(p[0].y - p[1].y);

    struct Sample : TerrainSample {
        SLandscapeSpotVertex vertex;
    };
    const int width = rect.right - rect.left + 1;
    std::vector<Sample> grid(width * (rect.bottom - rect.top + 1));
    m_BoundsMin = {rect.left * GLOBAL_SCALE, rect.top * GLOBAL_SCALE,
                   g_MatrixMap->PointGet(rect.left, rect.top)->z + SPOT_ALTITUDE};
    m_BoundsMax = {rect.right * GLOBAL_SCALE, rect.bottom * GLOBAL_SCALE, m_BoundsMin.z};
    for (int y = rect.top; y <= rect.bottom; ++y) {
        for (int x = rect.left; x <= rect.right; ++x) {
            auto &sample = grid[(y - rect.top) * width + x - rect.left];
            auto &v = sample.vertex;
            v.p = {x * GLOBAL_SCALE, y * GLOBAL_SCALE, g_MatrixMap->PointGet(x, y)->z + SPOT_ALTITUDE};
            m_BoundsMin.z = std::min(m_BoundsMin.z, v.p.z);
            m_BoundsMax.z = std::max(m_BoundsMax.z, v.p.z);

            const double dxu = v.p.x - p[0].x, dyu = v.p.y - p[0].y;
            const double dxv = v.p.x - p[1].x, dyv = v.p.y - p[1].y;
            v.tu = float(-(c11 * dyu + c12 * dxu) / (b11 * dyu + b12 * dxu + b13));
            v.tv = float(-(c21 * dyv + c22 * dxv) / (b21 * dyv + b22 * dxv + b23));
            sample.outside = (v.tu < 0 || v.tu > 1) && (v.tv < 0 || v.tv > 1);
        }
    }

    m_Vertices.reserve(grid.size());
    auto emit = [&](const Sample &sample) { m_Vertices.push_back(sample.vertex); };
    m_Indices = BuildTerrainStrip(grid, width, emit, [](int, int) { return true; });
}

CMatrixEffectLandscapeSpot::CMatrixEffectLandscapeSpot(const D3DXVECTOR2 &pos, float angle, float scale, ESpotType type)
  : CMatrixEffect(), m_Props(&m_SpotProperties[type]), m_Texture(m_Props->texture),
    m_LifeTime(0), m_Color(m_Props->color) {
    DTRACE();
    m_EffectType = EFFECT_LANDSCAPE_SPOT;
    ELIST_ADD(EFFECT_LANDSCAPE_SPOT);
    m_Texture->RefInc();
    BuildLand(pos, angle, scale);
    LIST_ADD(this, m_First, m_Last, m_Prev, m_Next);
}

CMatrixEffectLandscapeSpot::~CMatrixEffectLandscapeSpot() {
    DTRACE();
    DCS_INDESTRUCTOR();

    LIST_DEL(this, m_First, m_Last, m_Prev, m_Next);
    m_Texture->RefDecUnload();

    ELIST_DEL(EFFECT_LANDSCAPE_SPOT);
}

void CMatrixEffectLandscapeSpot::Release(void) {
    DTRACE();
    SetDIP();
    HDelete(CMatrixEffectLandscapeSpot, this, m_Heap);
}

void CMatrixEffectLandscapeSpot::Takt(float step) {
    DTRACE();
    if (m_Vertices.empty()) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, this);
#else
        g_MatrixMap->SubEffect(this);
#endif
        return;
    };
    m_LifeTime += step;
    m_Props->func(this, step);
}

void CMatrixEffectLandscapeSpot::DrawAll(void)
{
    DTRACE();

    if (!m_First)
        return;

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
    ASSERT_DX(g_D3DD->SetFVF(D3DFVF_XYZ | D3DFVF_DIFFUSE | D3DFVF_TEX1));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSU, D3DTADDRESS_CLAMP));
    ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSV, D3DTADDRESS_CLAMP));

    SetTextureStages(TextureStages::Sprite);

    // Keep painter order for overlapping craters and flashes. Join adjacent
    // strips of the same material with degenerate triangles, carrying the
    // fade in each vertex instead of a draw-wide texture factor.
    static std::vector<SVert_V3_C_UV> vertices;
    static std::vector<WORD> indices;
    auto flush = [] {
        if (indices.empty()) return;
        ASSERT_DX(g_D3DD->DrawIndexedPrimitiveUP(D3DPT_TRIANGLESTRIP, 0, UINT(vertices.size()), UINT(indices.size() - 2),
                                                indices.data(), D3DFMT_INDEX16, vertices.data(), sizeof(vertices[0])));
        vertices.clear();
        indices.clear();
    };

    CTextureManaged *texture = nullptr;
    bool additive = false;
    for (auto *el = m_First; el; el = el->m_Next) {
        if (el->m_Indices.empty() || !g_MatrixMap->m_Camera.IsBoxVisible(el->m_BoundsMin, el->m_BoundsMax))
            continue;
        const bool intense = FLAG(el->m_Props->flags, LSFLAG_INTENSE);
        if (texture != el->m_Texture || additive != intense || vertices.size() + el->m_Vertices.size() > UINT16_MAX) {
            flush();
            texture = el->m_Texture;
            additive = intense;
            ASSERT_DX(g_D3DD->SetTexture(0, texture->Tex()));
            g_D3DD->SetRenderState(D3DRS_DESTBLEND, additive ? D3DBLEND_ONE : D3DBLEND_INVSRCALPHA);
        }
        const WORD base = WORD(vertices.size());
        for (const auto &v : el->m_Vertices)
            vertices.push_back({{}, v.p, el->m_Color, v.tu, v.tv});
        if (!indices.empty()) {
            indices.push_back(indices.back());
            indices.push_back(WORD(base + el->m_Indices.front()));
        }
        for (const auto index : el->m_Indices)
            indices.push_back(WORD(base + index));
    }
    flush();
    ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSU, D3DTADDRESS_WRAP));
    ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSV, D3DTADDRESS_WRAP));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
    // g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW );
    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
}

int CMatrixEffectLandscapeSpot::Priority(void) {
    if (m_Props->func == SpotTaktAlways)
        return MAX_EFFECT_PRIORITY;
    if (m_Props->func == SpotTaktConstant)
        return 100;
    if (m_Props->func == SpotTaktPlasmaHit)
        return 0;
    if (m_Props->func == SpotTaktVoronka)
        return 500;

    return 0;
};
