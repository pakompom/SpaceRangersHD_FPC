// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixInstantDraw.hpp"
#include <algorithm>

// Stay below the fixed 16-bit primitive restart index used by WebGL.
static constexpr int MaxQuadVertices = (1 << 16) - 4;

SFVF_VB CInstDraw::m_FVFs[IDFVF_CNT];
E_FVF CInstDraw::m_Current;
D3D_IB CInstDraw::m_IB;
int CInstDraw::m_IB_Count;

void CInstDraw::MarkAllBuffersNoNeed(void) {
    for (int i = 0; i < IDFVF_CNT; ++i) {
        if (IS_VB(m_FVFs[i].vb)) {
            DESTROY_VB(m_FVFs[i].vb);
            m_FVFs[i].cursize = 0;
        }
    }

    if (IS_IB(m_IB))
        DESTROY_IB(m_IB);
    m_IB_Count = 0;
}

void CInstDraw::ClearAll(void) {
    for (int i = 0; i < IDFVF_CNT; ++i) {
        if (IS_VB(m_FVFs[i].vb)) {
            DESTROY_VB(m_FVFs[i].vb);
        }
        if (m_FVFs[i].sets) {
            for (int s = 0; s < m_FVFs[i].sets_alloc; ++s) {
                HFree(m_FVFs[i].sets[s].accum, g_MatrixHeap);
            }
            HFree(m_FVFs[i].sets, g_MatrixHeap);
        }
    }
#ifdef _DEBUG
    m_Current = IDFVF_CNT;
#endif
    memset(m_FVFs, 0, sizeof(m_FVFs));

    if (IS_IB(m_IB))
        DESTROY_IB(m_IB);
    m_IB_Count = 0;
}

void CInstDraw::BeginDraw(E_FVF fvf) {
#ifdef _DEBUG
    if (m_Current != IDFVF_CNT)
        ERROR_S(L"Error #1 in instant draw");
#endif

    m_Current = fvf;
}

void CInstDraw::AddSprite(const SVert_V4_UV *quad, CBaseTexture *tex, DWORD color) {
    ASSERT(m_Current == IDFVF_V4_C_UV);
    SVert_V4_C_UV vertices[4];
    for (int i = 0; i < 4; ++i)
        vertices[i] = {quad[i].p, color, quad[i].tu, quad[i].tv};
    AddVerts(vertices, tex);
}

void CInstDraw::AddVerts(const void *v, CBaseTexture *tex, std::optional<DWORD> tf) {
#ifdef _DEBUG
    if (m_Current == IDFVF_CNT)
        ERROR_S(L"Error #2 in instant draw");
#endif
    auto &batch = m_FVFs[m_Current];
    // HUD sprites can overlap. Only extend the last run for these quads.
    int i = m_Current == IDFVF_V4_C_UV && batch.sets_cnt ? batch.sets_cnt - 1 : 0;
    for (; i < batch.sets_cnt; ++i) {
        const auto &set = batch.sets[i];
        if (set.tex == tex && (!tf || (set.tf_used && set.tf == *tf)))
            break;
    }

    if (i == batch.sets_cnt) {
        if (i == batch.sets_alloc) {
            const int capacity = std::max(1, batch.sets_alloc * 2);
            batch.sets = static_cast<SOneSet *>(HAllocEx(batch.sets, sizeof(SOneSet) * capacity, g_MatrixHeap));
            std::fill(batch.sets + i, batch.sets + capacity, SOneSet{});
            batch.sets_alloc = capacity;
        }
        auto &set = batch.sets[i];
        set.accumcnt = 0;
        set.tex = tex;
        set.tf_used = tf.has_value();
        set.tf = tf.value_or(0);
        ++batch.sets_cnt;
    }

    auto &set = batch.sets[i];
    if (set.accumcnt + 4 > set.accumcntalloc) {
        const int capacity = std::max(4, set.accumcntalloc * 2);
        set.accum = HAllocEx(set.accum, size_t(batch.stride) * capacity, g_MatrixHeap);
        set.accumcntalloc = capacity;
    }
    memcpy(static_cast<BYTE *>(set.accum) + size_t(batch.stride) * set.accumcnt, v, batch.stride * 4);
    set.accumcnt += 4;
    batch.statistic += 4;
    batch.statistic_max_tex = std::max(batch.statistic_max_tex, std::min(MaxQuadVertices, set.accumcnt));
}

void CInstDraw::DrawFrameBegin(void) {
    for (int i = 0; i < IDFVF_CNT; ++i) {
        m_FVFs[i].disp = 0;
    }
}

void CInstDraw::ActualDraw(void) {
#ifdef _DEBUG
    if (m_Current == IDFVF_CNT)
        ERROR_S(L"Error #0 in instant draw");
#endif
    SFVF_VB *cvb = m_FVFs + m_Current;

    if (cvb->statistic == 0)
        goto final;

#ifndef MATRIX_HOSTED
    if (!IS_VB(cvb->vb) || (cvb->statistic + cvb->disp) > cvb->cursize) {
        cvb->cursize = (cvb->statistic + cvb->disp);

        if (IS_VB(cvb->vb))
            DESTROY_VB(cvb->vb);
        CREATE_VB_DYNAMIC(cvb->stride * (cvb->statistic + cvb->disp), cvb->fvf, cvb->vb);
        if (!IS_VB(cvb->vb)) {
            cvb->cursize = 0;
            goto final;
        }
    }

    byte *verts;
    if (cvb->disp == 0) {
        LOCKP_VB_DYNAMIC(cvb->vb, 0, cvb->stride * cvb->statistic, &verts);
    }
    else {
        LOCKP_VB_NO(cvb->vb, cvb->stride * cvb->disp, cvb->stride * cvb->statistic, &verts);
    }

    for (int i = 0; i < cvb->sets_cnt; ++i) {
        int sz = cvb->sets[i].accumcnt * cvb->stride;
        memcpy(verts, cvb->sets[i].accum, sz);
        verts += sz;
    }

    UNLOCK_VB(cvb->vb);
    g_D3DD->SetStreamSource(0, GET_VB(cvb->vb), 0, cvb->stride);
#endif

    // Every group starts with the same quad pattern. Reuse an immutable
    // index buffer across passes and grow it only when a larger group arrives.
    if (cvb->statistic_max_tex > m_IB_Count) {
        m_IB_Count = std::min(MaxQuadVertices, std::max(cvb->statistic_max_tex, m_IB_Count * 2));
        if (IS_IB(m_IB))
            DESTROY_IB(m_IB);
        CREATE_IB16(m_IB_Count / 4 * 6, m_IB);
        if (!IS_IB(m_IB)) {
            m_IB_Count = 0;
            goto final;
        }

        WORD *p;
        LOCK_IB(m_IB, &p);
        for (int i = 0; i < m_IB_Count; i += 4) {
            *p++ = WORD(i);
            *p++ = WORD(i + 1);
            *p++ = WORD(i + 2);
            *p++ = WORD(i + 1);
            *p++ = WORD(i + 3);
            *p++ = WORD(i + 2);
        }
        UNLOCK_IB(m_IB);
    }

    ASSERT_DX(g_D3DD->SetIndices(GET_IB(m_IB)));
    g_D3DD->SetFVF(cvb->fvf);

    for (int i = 0; i < cvb->sets_cnt; ++i) {
        CBaseTexture *tex = cvb->sets[i].tex;

        if (cvb->sets[i].tf_used) {
            g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, cvb->sets[i].tf);
        }

        if (tex != NULL) {
            if (tex->IsTextureManaged()) {
                ASSERT_DX(g_D3DD->SetTexture(0, ((CTextureManaged *)tex)->Tex()));
            }
            else {
                ASSERT_DX(g_D3DD->SetTexture(0, ((CTexture *)tex)->Tex()));
            }
        }

        const auto &set = cvb->sets[i];
        for (int start = 0; start < set.accumcnt; start += m_IB_Count) {
            int count = std::min(m_IB_Count, set.accumcnt - start);
#ifdef MATRIX_HOSTED
            // The renderer snapshots each group directly into its current
            // pass. Appending to a frame-long D3D buffer would copy its prefix
            // again on every unlock.
            const auto *vertices = static_cast<const BYTE *>(set.accum) + size_t(start) * cvb->stride;
            g_D3DD->DrawIndexedTransient(D3DPT_TRIANGLELIST, count, count / 2, vertices, cvb->stride);
#else
            g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, cvb->disp, 0, count, 0, count / 2);
            cvb->disp += count;
#endif
        }
    }

final:
    cvb->statistic = 0;
    cvb->statistic_max_tex = 0;
    cvb->sets_cnt = 0;

#ifdef _DEBUG
    m_Current = IDFVF_CNT;
#endif
}
