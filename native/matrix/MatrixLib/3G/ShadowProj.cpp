// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "ShadowProj.hpp"

CBigVB<SVOShadowProjVertex> *CVOShadowProj::m_VB;
CBigIB *CVOShadowProj::m_IB;

CVOShadowProj::CVOShadowProj(CHeap *heap)
    : m_Tex(nullptr), m_Heap(heap), m_DX(0), m_DY(0), m_TriCnt(0), m_VertCnt(0) {}

CVOShadowProj::~CVOShadowProj() {
    ReleaseGeometry();
    DestroyTexture();
}

void CVOShadowProj::RegisterGeometry() {
    if (!m_VB) m_VB = CBigVB<SVOShadowProjVertex>::NewBigVB(m_Heap);
    if (!m_IB) m_IB = CBigIB::NewBigIB(m_Heap);
    m_VB->AddSource(&m_preVB);
    m_IB->AddSource(&m_preIB);
}

void CVOShadowProj::ReleaseGeometry() {
    if (!m_preVB.verts) return;
    if (m_IB && m_IB->DelSource(&m_preIB)) {
        CBigIB::DestroyBigIB(m_IB);
        m_IB = nullptr;
    }
    if (m_VB && m_VB->DelSource(&m_preVB)) {
        CBigVB<SVOShadowProjVertex>::DestroyBigVB(m_VB);
        m_VB = nullptr;
    }
    HFree(m_preVB.verts, m_Heap); // indices share this allocation
    m_preVB.verts = nullptr;
    m_preIB.inds = nullptr;
    m_VertCnt = m_TriCnt = 0;
}

#ifdef MATRIX_HOSTED
void CVOShadowProj::SetTexture(CBaseTexture *tex, float extent, float x, float y) {
    m_Tex = tex;
    // A recreated atlas can retain the original layout and vertex buffer.
    if (!m_VertCnt || m_preVB.Page() < 0) return;
    auto *v = m_preVB.verts;
    if (v->extent == extent && v->x == x && v->y == y) return;
    for (int i = 0; i < m_VertCnt; ++i) {
        v[i].extent = extent;
        v[i].x = x;
        v[i].y = y;
    }
    m_preVB.Invalidate(m_VB);
}
#endif

void CVOShadowProj::DestroyTexture(void) {
    DTRACE();

    if (m_Tex) {
        m_Tex->RefDec();
        if (m_Tex->Ref() <= 0) {
            CCache::Destroy(m_Tex);
        }
        m_Tex = NULL;
    }
}

void CVOShadowProj::Prepare(float dx, float dy, SVOShadowProjVertex *verts, int vertscnt, WORD *idxs, int idxscnt) {
    DTRACE();

    ReleaseGeometry();
    if (vertscnt <= 0) {
        DestroyTexture();
        return;
    }
    m_DX = dx;
    m_DY = dy;

    m_VertCnt = vertscnt;
    m_TriCnt = idxscnt - 2;

    m_preVB.size = vertscnt * sizeof(SVOShadowProjVertex);
    m_preIB.size = idxscnt * sizeof(WORD);

    m_preVB.verts = (SVOShadowProjVertex *)HAlloc(m_preVB.size + m_preIB.size, m_Heap);
    memcpy(m_preVB.verts, verts, m_preVB.size);

    m_preIB.inds = (WORD *)(((BYTE *)m_preVB.verts) + m_preVB.size);
    memcpy(m_preIB.inds, idxs, m_preIB.size);
#ifndef MATRIX_HOSTED
    RegisterGeometry();
#endif
}

void CVOShadowProj::RenderMin(void) {
    DTRACE();

#ifdef MATRIX_HOSTED
    // Dynamic receiver geometry may be replaced every animation step. Do
    // not register it repeatedly or invalidate the immutable map pages.
    if (m_preVB.Page() < 0) {
        if (m_TriCnt > 0)
            ASSERT_DX(g_D3DD->DrawIndexedPrimitiveUP(D3DPT_TRIANGLESTRIP, 0, m_VertCnt, m_TriCnt, m_preIB.inds,
                                                      D3DFMT_INDEX16, m_preVB.verts, sizeof(SVOShadowProjVertex)));
        return;
    }
#endif
    int vbase = m_preVB.Select(m_VB);
    if (vbase < 0)
        return;
    int ibase = m_preIB.Select(m_IB);
    if (ibase < 0)
        return;

    ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLESTRIP, vbase, 0, m_VertCnt, ibase, m_TriCnt));

    // for (int i = 0; i<m_StripsCnt; ++i)
    //{
    //    ASSERT_DX(g_D3DD->DrawIndexedPrimitive( D3DPT_TRIANGLESTRIP, vbase, m_Strips[i].minidx, m_Strips[i].vcnt,
    //    m_Strips[i].index + ibase, m_Strips[i].tricnt));
    //}
}
