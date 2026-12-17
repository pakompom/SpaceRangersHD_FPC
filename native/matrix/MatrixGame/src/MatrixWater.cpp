// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <bit>
#include "MatrixWater.hpp"
#include "MatrixSampleStateManager.hpp"
#include "MatrixMap.hpp"
#include "MatrixInstantDraw.hpp"
#include <math.h>

#include <random.hpp>

CTextureManaged *SInshorewave::m_Tex;
int SInshorewave::m_RefCount;

SInshorewave SInshorewave::Create(int index, const D3DXVECTOR2 &pos, const D3DXVECTOR2 &dir) {
    DTRACE();
    const float len = 10 + FRND(5);
    float a = FSRND(0.2f);
    float sn = TableSin(a);
    float cs = TableCos(a);

    SInshorewave iw;
    iw.pos = pos;
    iw.dir = D3DXVECTOR2(cs * dir.x - sn * dir.y, sn * dir.x + cs * dir.y);
    iw.len = len;
    iw.t = 0;
    iw.speed = FRND(0.3f) + 0.7f;
    iw.scale = 10;
    iw.m_Index = index;

    if (m_RefCount == 0) {
        m_Tex = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, g_MatrixData->BlockGet(PAR_SOURCE_WATER)
                                                                           ->BlockGet(g_MatrixMap->m_WaterName)
                                                                           ->ParGet(PAR_SOURCE_WATER_INSHORE).c_str());
        g_Cache->Up(m_Tex);
    }
    ++m_RefCount;
    return iw;
}

void SInshorewave::Release(void) {
    DTRACE();
    if (--m_RefCount == 0) {
        m_Tex->Unload();
        m_Tex = nullptr;
    }
}

void SInshorewave::DrawBegin(void) {
    DTRACE();
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
    SetTextureStages(TextureStages::Sprite);
    CInstDraw::BeginDraw(IDFVF_V3_C_UV);
}

void SInshorewave::DrawEnd(void) {
    DTRACE();
    CInstDraw::ActualDraw();
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
}

void SInshorewave::Draw(void) const {
    DTRACE();
    // Bake the wave transform and tint into the quad to batch in draw order.
    const float xx = pos.x + dir.x * t * len;
    const float yy = pos.y + dir.y * t * len;
    const BYTE a = BYTE((KSCALE(t, 0, 0.6f) * 255) - (KSCALE(t, 0.6f, 1.0f) * 255));
    const DWORD color = (g_MatrixMap->m_InshorewaveColor & 0x00FFFFFF) | (DWORD(a) << 24);
    const float x = dir.x * scale, y = dir.y * scale;
    const SVert_V3_C_UV quad[] = {
        {{}, {xx - x + y, yy - y - x, WATER_LEVEL}, color, 0, 0},
        {{}, {xx + x + y, yy + y - x, WATER_LEVEL}, color, 1, 0},
        {{}, {xx - x - y, yy - y + x, WATER_LEVEL}, color, 0, 1},
        {{}, {xx + x - y, yy + y + x, WATER_LEVEL}, color, 1, 1},
    };
    CInstDraw::AddVerts(quad, m_Tex);
}

static constexpr int WaterVertexCount = (WATER_SIZE + 1) * (WATER_SIZE + 1);
// Each strip joins the previous one with two degenerate indices.
static constexpr int WaterIndexCount = 2 * (WATER_SIZE + 1) * WATER_SIZE + 2 * (WATER_SIZE - 1);

CMatrixWater::CMatrixWater() : CMain() {
    DTRACE();

    m_WaterTex1 = NULL;
    m_WaterTex2 = NULL;

    m_VB = NULL;
    m_IB = NULL;

    const int pole = (WATER_SIZE) * (WATER_SIZE);
    for (int i = 0; i < pole; ++i) {
        f[i] = MatrixRandom::Rnd() % (SIN_TABLE_SIZE - 1);
    }

    m_angle = 0;
    m_next_time = WATER_TIME_PERIOD;
}

CMatrixWater::~CMatrixWater() {
    DTRACE();
    Clear();
}

void CMatrixWater::Clear() {
    DTRACE();
    if (IS_VB(m_VB)) {
        DESTROY_VB(m_VB);
    }
    if (IS_IB(m_IB)) {
        DESTROY_IB(m_IB);
    }
    m_WaterTex1 = NULL;
    m_WaterTex2 = NULL;
}

void CMatrixWater::Init() {
    DTRACE();

    CBlockPar *bp = g_MatrixData->BlockGet(PAR_SOURCE_WATER)->BlockGet(g_MatrixMap->m_WaterName);

    m_WaterTex1 = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, bp->ParGet(PAR_SOURCE_WATER_WATER).c_str());
    m_WaterTex2 = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, bp->ParGet(PAR_SOURCE_WATER_MIRROR).c_str());

#ifndef MATRIX_HOSTED
    m_WaterTex1->Tex()->SetPriority(0xFFFFFFFF);
    m_WaterTex2->Tex()->SetPriority(0xFFFFFFFF);
#endif

    CREATE_VB_DYNAMIC(WaterVertexCount * sizeof(SMatrixMapWaterVertex), MATRIX_WATER_VERTEX_FORMAT, m_VB);
    CREATE_IB16(WaterIndexCount, m_IB);

    WORD *ibuf;
    LOCK_IB(m_IB, &ibuf);
    int k = 0;
    for (int y = 0; y < WATER_SIZE; ++y) {
        const int row = y * (WATER_SIZE + 1);
        if (y != 0) {
            ibuf[k] = ibuf[k - 1];
            ++k;
            ibuf[k++] = WORD(row + WATER_SIZE + 1);
        }
        for (int x = 0; x <= WATER_SIZE; ++x) {
            ibuf[k++] = WORD(row + WATER_SIZE + 1 + x);
            ibuf[k++] = WORD(row + x);
        }
    }
    UNLOCK_IB(m_IB);

    FillVB(0);
}

void CMatrixWater::BeforeDraw(void) {
    if (SInshorewave::m_Tex)
        SInshorewave::m_Tex->Preload();
    m_WaterTex1->Preload();
    m_WaterTex2->Preload();
}

void CMatrixWater::Draw(const D3DXMATRIX &m) {
    DTRACE();

    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));

    ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLESTRIP, 0, 0, WaterVertexCount, 0, WaterIndexCount - 2));
}

void CMatrixWater::DrawVisible(const D3DXMATRIX &m, [[maybe_unused]] const CMatrixMapGroup *shore) {
#ifndef MATRIX_HOSTED
    Draw(m);
#else
    Cells rows;
    if (shore && g_Sampler.m_AFDegree <= 1 && g_D3Dpp.MultiSampleType <= 1)
        rows = shore->GetWaterCells();
    else
        rows.fill(UINT16_MAX);

    // Along each row the maximum signed distance of a water cell from a
    // frustum plane is linear. Clip whole spans, allowing for wave crests
    // and the half-pixel raster offset at the far end of the frustum.
    const auto &camera = g_MatrixMap->m_Camera;
    const float margin = MAX_VIEW_DISTANCE / g_ScreenY;
    const D3DXVECTOR3 origin(m._41, m._42, m._43);
    for (const auto *plane : {&camera.GetFrustPlaneL(), &camera.GetFrustPlaneR(),
                              &camera.GetFrustPlaneT(), &camera.GetFrustPlaneB()}) {
        const float dx = m._11 * plane->norm.x, dy = m._22 * plane->norm.y;
        const float start = plane->Distance(origin) + margin + std::abs(m._33 * plane->norm.z) * WaveAmplitude +
                            std::max(dx, 0.f) + std::max(dy, 0.f);
        const float width = dx * (WATER_SIZE - 1), height = dy * (WATER_SIZE - 1);
        if (start + std::min(width, 0.f) + std::min(height, 0.f) >= 0.f) continue;
        if (start + std::max(width, 0.f) + std::max(height, 0.f) < 0.f) return;
        for (int y = 0; y < WATER_SIZE; ++y) {
            const float left = start + dy * y, right = left + width;
            // A crossing is at most WATER_SIZE - 1 steps away and implies dx != 0.
            if (left < 0.f && right < 0.f) rows[y] = 0;
            else if (left < 0.f) rows[y] &= WORD(unsigned(UINT16_MAX) << int(-left / dx));
            else if (right < 0.f) rows[y] &= WORD(unsigned(UINT16_MAX) >> int(right / dx));
        }
    }

    if (std::all_of(rows.begin(), rows.end(), [](WORD row) { return row == UINT16_MAX; })) {
        Draw(m);
        return;
    }
    // Preserve the two triangles, diagonal and order of each surviving quad.
    WORD indices[6 * WATER_SIZE * WATER_SIZE];
    int count = 0;
    for (int y = 0; y < WATER_SIZE; ++y) {
        for (unsigned row = rows[y]; row; row &= row - 1) {
            const int a = y * (WATER_SIZE + 1) + std::countr_zero(row);
            const int b = a + WATER_SIZE + 1;
            indices[count++] = b;
            indices[count++] = a;
            indices[count++] = b + 1;
            indices[count++] = b + 1;
            indices[count++] = a;
            indices[count++] = a + 1;
        }
    }
    if (!count) return;
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));
    ASSERT_DX(g_D3DD->DrawTransientIndices(D3DPT_TRIANGLELIST, 0, count / 3, indices));
#endif
}

void CMatrixWater::Takt(int)
{
    bool skip = true;

    int k = 1;

    while (g_MatrixMap->GetTime() > m_next_time) {
        m_next_time += WATER_TIME_PERIOD;
        ++k;
        skip = false;
    }
    if (skip)
        return;

    FillVB(k);
}

void CMatrixWater::FillVB(int step) {
    DTRACE();
    m_angle += step;
    for (int i = 0; i < WATER_SIZE * WATER_SIZE; ++i)
        h[i] = WaveAmplitude * SinCosTable[(m_angle + f[i]) & (SIN_TABLE_SIZE - 1)];

    // Adjacent tiles share edge heights and normals, but their UVs run
    // all the way to 1. Sample the periodic height field for both edges.
    const auto height = [&](int x, int y) { return h[(y % WATER_SIZE) * WATER_SIZE + x % WATER_SIZE]; };
    SMatrixMapWaterVertex *vertices;
    LOCK_VB_DYNAMIC(m_VB, &vertices);
    for (int y = 0; y <= WATER_SIZE; ++y) {
        for (int x = 0; x <= WATER_SIZE; ++x) {
            auto &vertex = vertices[y * (WATER_SIZE + 1) + x];
            vertex.v = D3DXVECTOR3(float(x), float(y), height(x, y));
            vertex.tu = float(x * WATER_TEXTURE_SCALE);
            vertex.tv = float(y * WATER_TEXTURE_SCALE);
            vertex.au = float(x) / WATER_SIZE;
            vertex.av = float(y) / WATER_SIZE;
            vertex.n = D3DXVECTOR3(height(x + WATER_SIZE - 1, y) - height(x + 1, y),
                                   height(x, y + WATER_SIZE - 1) - height(x, y + 1), 1);
            D3DXVec3Normalize(&vertex.n, &vertex.n);
            vertex.n *= g_MatrixMap->m_WaterNormalLen;
        }
    }
    UNLOCK_VB(m_VB);
}
