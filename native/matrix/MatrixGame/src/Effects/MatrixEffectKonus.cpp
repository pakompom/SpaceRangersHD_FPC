// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixEffect.hpp"
#include "../MatrixMap.hpp"
#include <cmath>

#include "MatrixEffectKonus.hpp"

D3D_VB CMatrixEffectKonus::m_VB;
D3D_IB CMatrixEffectKonus::m_IB;

CMatrixEffectKonus::CMatrixEffectKonus(const D3DXVECTOR3 &start, const D3DXVECTOR3 &dir, float radius, float height,
                                       float an, float ttl, bool intense, CTextureManaged *tex)
  : CMatrixEffect(), m_Pos(start), m_Dir(dir), m_Radius(radius), m_Height(height), m_TTL(ttl), m_Intense(intense),
    m_Tex(tex), m_Angle(an), _m_TTL(INVERT(ttl)) {
    DTRACE();

    m_Color = 0xFFFFFFFF;

    m_EffectType = EFFECT_KONUS;
    // D3DXVec3Normalize(&m_Dir, &(m_End-m_Pos));
    // m_Prevdist = D3DXVec3Length(&(m_End-m_Pos));

    if (!m_Tex)
        m_Tex = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, TEXTURE_PATH_GUN_FIRE);
    // m_Tex->Prepare();
    m_Tex->RefInc();

    UpdateMatrix();
}

bool CMatrixEffectKonus::PrepareDX(void) {
    DTRACE();
    if (IS_VB(m_VB))
        return true;

    int sz = (2 + KONUS_NUM_SECTORS) * sizeof(SKonusVertex);
    SKonusVertex *v;
    CREATE_VB(sz, KONUS_FVF, m_VB);
    if (!IS_VB(m_VB))
        return false;

    LOCK_VB(m_VB, &v);

    v[0].p = D3DXVECTOR3(0, 0, 0);
    v[0].tu = 0.5f;
    v[0].tv = 0.5f;
    v[1].p = D3DXVECTOR3(1, 1, 0);
    v[1].tu = 1;
    v[1].tv = 0.5f;
    v[KONUS_NUM_SECTORS + 1].p = D3DXVECTOR3(1, 1, 0);
    v[KONUS_NUM_SECTORS + 1].tu = 1;
    v[KONUS_NUM_SECTORS + 1].tv = 0.5f;
    for (int i = 2; i <= KONUS_NUM_SECTORS; ++i) {
        float angle = M_PI_MUL((2.0 / KONUS_NUM_SECTORS) * (i - 1));
        float ss = TableSin(angle);
        float cc = TableCos(angle);

        v[i].p = D3DXVECTOR3(1, cc, ss);
        v[i].tu = (cc + 1.0f) * 0.5f;
        v[i].tv = (ss + 1.0f) * 0.5f;
    }
    UNLOCK_VB(m_VB);
    // Keep this shared fan indexed. Expanding it at every muzzle flash
    // allocates and streams the same indices on portable renderers.
    CREATE_IB16(3 * KONUS_NUM_SECTORS, m_IB);
    if (!IS_IB(m_IB)) {
        DESTROY_VB(m_VB);
        return false;
    }
    WORD *indices;
    LOCK_IB(m_IB, &indices);
    for (int i = 0; i < KONUS_NUM_SECTORS; ++i) {
        *indices++ = 0;
        *indices++ = WORD(i + 1);
        *indices++ = WORD(i + 2);
    }
    UNLOCK_IB(m_IB);

    return true;
}

CMatrixEffectKonus::~CMatrixEffectKonus() {
    DTRACE();
    m_Tex->RefDecUnload();
}

void CMatrixEffectKonus::Release(void) {
    DTRACE();
    SetDIP();
    HDelete(CMatrixEffectKonus, this, m_Heap);
}

void CMatrixEffectKonus::Draw(void) const
{
    DTRACE();

    if (!IS_VB(m_VB))
        return;

    ASSERT_DX(g_D3DD->SetFVF(KONUS_FVF));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    if (m_Intense)
        g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);

    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m_Mat));

    ASSERT_DX(g_D3DD->SetTexture(0, m_Tex->Tex()));

    g_D3DD->SetStreamSource(0, GET_VB(m_VB), 0, sizeof(SKonusVertex));
    g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, m_Color);

    SetTextureStages(TextureStages::Tinted);

    // Bound the transformed unit cone, including non-unit weapon directions.
    const auto &m = m_Mat;
    const D3DXVECTOR3 radius(std::abs(m._11) + std::abs(m._21) + std::abs(m._31),
                             std::abs(m._12) + std::abs(m._22) + std::abs(m._32),
                             std::abs(m._13) + std::abs(m._23) + std::abs(m._33));
    if (g_MatrixMap->m_Camera.IsBoxVisible(m_Pos - radius, m_Pos + radius)) {
        g_D3DD->SetIndices(GET_IB(m_IB));
        g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, 0, 0, 2 + KONUS_NUM_SECTORS, 0, KONUS_NUM_SECTORS);
    }

    if (m_Intense)
        g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
}

void CMatrixEffectKonus::Takt(float step) {
    DTRACE();

    m_TTL -= step;
    if (m_TTL < 0) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, this);
#else
        g_MatrixMap->SubEffect(this);
#endif
        return;
    }

    m_Color = (m_Color & 0x00FFFFFF) | (Float2Int(255 * (m_TTL * _m_TTL)) << 24);
}

void CMatrixEffectKonus::UpdateMatrix(void) {
    DTRACE();

    float ss = TableSin(m_Angle);
    float cc = TableCos(m_Angle);

    m_Mat._11 = m_Height;
    m_Mat._12 = 0;
    m_Mat._13 = 0;
    m_Mat._14 = 0;
    m_Mat._21 = 0;
    m_Mat._22 = cc * m_Radius;
    m_Mat._23 = ss * m_Radius;
    m_Mat._24 = 0;
    m_Mat._31 = 0;
    m_Mat._32 = -ss * m_Radius;
    m_Mat._33 = cc * m_Radius;
    m_Mat._34 = 0;
    m_Mat._41 = 0;
    m_Mat._42 = 0;
    m_Mat._43 = 0;
    m_Mat._44 = 1;

    D3DXMATRIX m;
    VecToMatrixX(m, m_Pos, m_Dir);

    m_Mat = m_Mat * m;
}

void CMatrixEffectKonusSplash::Takt(float step) {
    DTRACE();

    m_TTL -= step;
    if (m_TTL < 0) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, this);
#else
        g_MatrixMap->SubEffect(this);
#endif
        return;
    }
    float t = (m_TTL * _m_TTL);

    m_Height = m_HeightInit * TableSin(M_PI_MUL((1.0 - t) * 1.5));
    m_Radius = m_RadiusInit * TableSin(M_PI_MUL((1.0 - t) * 0.5));

    m_Pos = m_PosInit;
    m_Pos.z += 0.5f * m_HeightInit * TableSin(M_PI_MUL(1.0 - t));
    m_Color = (m_Color & 0x00FFFFFF) | (Float2Int(255 * t) << 24);

    UpdateMatrix();
}
