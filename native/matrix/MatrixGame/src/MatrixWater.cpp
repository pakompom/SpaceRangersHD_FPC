// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include "MatrixWater.hpp"
#include "MatrixSampleStateManager.hpp"
#include "MatrixMap.hpp"
#include "MatrixInstantDraw.hpp"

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

WaterMasks::WaterMasks(std::span<CMatrixMapGroup *const> groups) {
    remaining = int(std::ranges::count_if(groups, [](auto *g) { return g && g->HasWater(); }));
}

WaterMask WaterMasks::Add(const BYTE (&alpha)[WATER_ALPHA_SIZE][WATER_ALPHA_SIZE]) {
    // Pack the one-level masks with a repeated edge for linear filtering.
    // Anisotropic taps and MSAA edge extrapolation can exceed that border.
    constexpr int N = WATER_ALPHA_SIZE;
#ifdef MATRIX_HOSTED
    const int border = g_Sampler.m_AFDegree <= 1 && g_D3Dpp.MultiSampleType <= 1 ? 1 : 0;
#else
    constexpr int border = 0;
#endif
    const int pitch = N + 2 * border;
    if (!page) {
        side = border ? std::min(2048 / pitch, int(std::ceil(std::sqrt(remaining)))) : 1;
        const int size = side * pitch;
        slot = 0;
        page.reset(CACHE_CREATE_TEXTUREMANAGED(), CCache::Destroy);
        // Row pitch can include padding. Alpha is the last byte in each format.
        if (page->CreateLock(D3DFMT_A8, size, size, 1, lock) == D3D_OK)
            pixelSize = 1;
        else if (page->CreateLock(D3DFMT_A8L8, size, size, 1, lock) == D3D_OK ||
                 page->CreateLock(D3DFMT_A8R3G3B2, size, size, 1, lock) == D3D_OK)
            pixelSize = 2;
        else if (page->CreateLock(D3DFMT_A8R8G8B8, size, size, 1, lock) == D3D_OK)
            pixelSize = 4;
        else
            throw std::runtime_error("Cannot allocate water mask");
    }

    const int x = (slot % side) * pitch + border, y = (slot / side) * pitch + border;
    for (int j = -border; j < N + border; ++j) {
        auto *row = static_cast<BYTE *>(lock.pBits) + (y + j) * lock.Pitch;
        for (int i = -border; i < N + border; ++i)
            row[(x + i + 1) * pixelSize - 1] = alpha[std::clamp(j, 0, N - 1)][std::clamp(i, 0, N - 1)];
    }
    const float inv = 1.0f / (side * pitch);
    WaterMask mask{page, {x * inv, y * inv, N * inv}};
    --remaining;
    if (++slot == side * side || !remaining) {
        page->UnlockRect();
        page.reset();
    }
    return mask;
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

void CMatrixWater::DrawShore(D3DXMATRIX m, std::span<CMatrixMapGroup *const> groups, int pass) {
    // The scene and minimap reuse the same animated grid for each tile.
    // Only the first texture stage samples the shore mask.
#ifdef MATRIX_HOSTED
    ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_COUNT2));
    auto st = g_MatrixMap->GetIdentityMatrix();
#endif
    for (auto *group : groups) {
        if (!group || !group->HasWater()) continue;
        m._41 = group->GetPos0().x;
        m._42 = group->GetPos0().y;
        const auto &mask = group->GetWaterMask();
#ifdef MATRIX_HOSTED
        st._11 = st._22 = mask.uv.z;
        st._31 = mask.uv.x;
        st._32 = mask.uv.y;
        ASSERT_DX(g_D3DD->SetTransform(D3DTS_TEXTURE0, &st));
#endif
        if (!pass) ASSERT_DX(g_D3DD->SetTexture(0, mask.texture->Tex()));
        Draw(m);
    }
#ifdef MATRIX_HOSTED
    ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE));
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
