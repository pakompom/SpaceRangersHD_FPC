// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <new>
#include <type_traits>

#include "MatrixEffect.hpp"
#include "../MatrixMap.hpp"
#include "../TerrainStrip.hpp"
#include <math.h>

#include "MatrixEffectPointLight.hpp"

SPL_VBIB *SPL_VBIB::m_FirstFree;
SPL_VBIB *SPL_VBIB::m_LastFree;
SPL_VBIB *SPL_VBIB::m_FirstAll;
SPL_VBIB *SPL_VBIB::m_LastAll;

static bool UnloadDX(uintptr_t user) {
    auto r = reinterpret_cast<SPL_VBIB*>(user);
    r->Release();
    return true;  // dead
}

void *SPL_VBIB::LockVB(int vbsize) {
    if (vbsize > m_VBSize) {
        const int add = 2 * sizeof(SPointLightVertex) * sizeof(SPointLightVertexV);
        if (IS_VB(m_VB))
            DESTROY_VB(m_VB);
        CREATE_VB_DYNAMIC(vbsize + add, m_FVF, m_VB);
        m_VBSize = vbsize + add;
    }
    if (!IS_VB(m_VB))
        return NULL;

    void *buf;
    LOCKP_VB_DYNAMIC(m_VB, 0, vbsize, &buf);
    return buf;
}
void *SPL_VBIB::LockIB(int ib_size) {
    if (ib_size > m_IBSize) {
        if (IS_IB(m_IB))
            DESTROY_IB(m_IB);
        CREATE_IBD16((ib_size + 256), m_IB);
        m_IBSize = (ib_size + 256);
    }

    if (!IS_IB(m_IB))
        return NULL;

    void *buf;
    LOCKPD_IB(m_IB, 0, ib_size, &buf);
    return buf;
}

void SPL_VBIB::Release(void) {
    LIST_DEL(this, m_FirstAll, m_LastAll, m_PrevAll, m_NextAll);
    LIST_DEL(this, m_FirstFree, m_LastFree, m_PrevFree, m_NextFree);
    m_RemindCore.Down();

    if (IS_VB(m_VB))
        DESTROY_VB(m_VB);
    if (IS_IB(m_IB))
        DESTROY_IB(m_IB);

    HFree(this, CMatrixEffect::m_Heap);
}

SPL_VBIB *SPL_VBIB::GetCreate(int vbsize, int ibsize, DWORD fvf) {
    SPL_VBIB *r;
    if (m_FirstFree) {
        SPL_VBIB *candidate = NULL;
        r = m_FirstFree;
        for (; r; r = r->m_NextFree) {
            if (r->m_FVF != fvf)
                continue;
            if (candidate == NULL)
                candidate = r;
            if (vbsize <= r->m_VBSize && ibsize <= r->m_IBSize) {
                candidate = r;
                break;
            }
            if (ibsize <= r->m_IBSize) {
                candidate = r;
                continue;
            }
            if (vbsize <= r->m_VBSize) {
                candidate = r;
                continue;
            }
        }

        if (candidate == NULL)
            goto create;

        LIST_DEL_CLEAR(candidate, m_FirstFree, m_LastFree, m_PrevFree, m_NextFree);
        candidate->m_RemindCore.Down();
        r = candidate;
    }
    else {
    create:
        r = (SPL_VBIB *)HAllocClear(sizeof(SPL_VBIB), CMatrixEffect::m_Heap);
        new(&r->m_RemindCore) SRemindCore(UnloadDX, reinterpret_cast<uintptr_t>(r));
        r->m_FVF = fvf;
        LIST_ADD(r, m_FirstAll, m_LastAll, m_PrevAll, m_NextAll);
    }
    return r;
}

////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////

CMatrixEffectPointLight::CMatrixEffectPointLight(const D3DXVECTOR3 &pos, float r, DWORD color, bool drawbill)
  : CMatrixEffect(), m_Pos(pos), m_Radius(r), m_Color(color), m_Time(0), m_DX(nullptr), m_Bill(nullptr)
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

void CMatrixEffectPointLight::MarkAllBuffersNoNeed(void) {
    SPL_VBIB::ReleaseFree();
    SPL_VBIB::ReleaseBuffers();
}

void CMatrixEffectPointLight::Clear(void) {
    DTRACE();

    // if(IS_VB(m_VB)) { DESTROY_VB(m_VB); }
    // if(IS_IB(m_IB)) { DESTROY_IB(m_IB); }

    RemoveColorData();
    m_PointLum.clear();
    // m_StripsCnt=0;
}

CMatrixEffectPointLight::~CMatrixEffectPointLight() {
    DTRACE();

    ELIST_DEL(EFFECT_POINT_LIGHT);

    Clear();

    if (m_Bill) {
        m_Bill->Release();
        HFree(m_Bill, m_Heap);
    }

    if (m_DX)
        m_DX->NoNeed();

    // HFree(m_Strips, m_Heap);
}

template <class Vertex>
void CMatrixEffectPointLight::BuildLand() {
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
    m_RealDisp = {left * GLOBAL_SCALE, top * GLOBAL_SCALE};
    const D3DXVECTOR3 center(m_Pos.x - m_RealDisp.x, m_Pos.y - m_RealDisp.y, m_Pos.z);
    const float invRadius = INVERT(m_Radius);

    // Keep the part over open water, but only real map points receive light.
    std::vector<Sample> grid(width * height);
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

    std::vector<Vertex> vertices;
    vertices.reserve(grid.size());
    auto emit = [&](const Sample &sample) {
        if (sample.point)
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
    const auto indices = BuildTerrainStrip(grid, width, emit, [](int, int) { return true; });
    m_NumVerts = int(vertices.size());
    if (!m_NumVerts)
        return;

    m_NumTris = int(indices.size()) - 2;
    const int vbSize = m_NumVerts * sizeof(Vertex);
    const int ibSize = int(indices.size()) * sizeof(WORD);
    if (!m_DX)
        m_DX = SPL_VBIB::GetCreate(vbSize, ibSize, vertexLight ? POINTLIGHT_FVF_V : POINTLIGHT_FVF);

    void *vb = m_DX->LockVB(vbSize);
    if (!vb) {
        m_DX->DX_Free();
        return;
    }
    memcpy(vb, vertices.data(), vbSize);
    m_DX->UnLockVB();

    void *ib = m_DX->LockIB(ibSize);
    if (!ib) {
        m_DX->DX_Free();
        return;
    }
    memcpy(ib, indices.data(), ibSize);
    m_DX->UnLockIB();
}

void CMatrixEffectPointLight::UpdateData(void) {
    DTRACE(); // TODO: fix crashes happening after this trace sometimes when game is ongoing, yet rare.
    Clear();

    if (m_Bill) {
        m_Bill->SetPos(m_Pos);
        m_Bill->SetColor(m_Color);
        m_Bill->SetScale(m_Radius * POINTLIGHT_BILLSCALE);
    }

    // RemoveColorData();
    if (g_Config.m_VertexLight) {
        BuildLand<SPointLightVertexV>();
    }
    else {
        BuildLand<SPointLightVertex>();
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
    // if (IS_VB(m_VB) && g_MatrixMap->m_Config.m_VertexLight)
    //{

    //    SPointLightVertexV *verts;
    //    LOCK_VB(m_VB,&verts);
    //    for (int i = 0; i<m_NumVerts; ++i)
    //    {
    //        verts->color = (verts->color&0xFF000000) | (0x00FFFFFF | m_Color);
    //        ++verts;
    //    }
    //    UNLOCK_VB(m_VB);
    //}
}

void CMatrixEffectPointLight::Draw(void) const
{
    DTRACE();

    if (m_Bill)
        m_Bill->Sort(g_MatrixMap->m_Camera.GetViewMatrix());
    if (!m_DX)
        return;
    if (m_NumVerts == 0 || !m_DX->DX_Ready())
        return;

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    if (g_Config.m_VertexLight) {
        g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, m_Color);

        // CDText::T("col", (int)m_Color);
        SetColorOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_TFACTOR);
        SetAlphaOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_TFACTOR);
        // SetColorOpSelect(0, D3DTA_DIFFUSE);
        // SetAlphaOpSelect(0, D3DTA_DIFFUSE);
        SetColorOpDisable(1);

        ASSERT_DX(g_D3DD->SetFVF(POINTLIGHT_FVF_V));
        ASSERT_DX(g_D3DD->SetStreamSource(0, GET_VB(m_DX->DX_GetVB()), 0, sizeof(SPointLightVertexV)));
    }
    else {
        g_D3DD->SetTexture(0, m_Tex->Tex());
        g_D3DD->SetTexture(1, m_Tex->Tex());

        g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, m_Color);

        ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXCOORDINDEX, 0));
        ASSERT_DX(g_D3DD->SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, 1));

        // SetColorOp(0, D3DTOP_SUBTRACT, D3DTA_TFACTOR,  D3DTA_TEXTURE);
        // SetColorOpSelect(0, D3DTA_TEXTURE );
        SetColorOpSelect(0, D3DTA_TEXTURE | D3DTA_COMPLEMENT);
        SetAlphaOpSelect(0, D3DTA_TEXTURE);

        SetColorOp(1, D3DTOP_SUBTRACT, D3DTA_CURRENT, D3DTA_TEXTURE);
        SetAlphaOpSelect(1, D3DTA_CURRENT);

        SetColorOpAnyOrder(2, D3DTOP_MODULATE, D3DTA_CURRENT, D3DTA_TFACTOR);
        SetAlphaOpSelect(2, D3DTA_CURRENT);
        SetColorOpDisable(3);

        // SetColorOpSelect(0, D3DTA_TEXTURE);
        ASSERT_DX(g_D3DD->SetFVF(POINTLIGHT_FVF));
        ASSERT_DX(g_D3DD->SetStreamSource(0, GET_VB(m_DX->DX_GetVB()), 0, sizeof(SPointLightVertex)));
    }

    D3DXMATRIX m(g_MatrixMap->GetIdentityMatrix());
    m._41 = m_RealDisp.x;
    m._42 = m_RealDisp.y;

    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));

    ASSERT_DX(g_D3DD->SetIndices(GET_IB(m_DX->DX_GetIB())));

    ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLESTRIP, 0, 0, m_NumVerts, 0, m_NumTris));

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

    /*
        static float dz = 1;

        m_Pos.z += dz * (step) * 0.1f;
        if (m_Pos.z > m_Radius) dz = -dz;
        if (m_Pos.z < 1) dz = -dz;

        CDText::T("Z", m_Pos.z);
    */
    // UpdateData();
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
