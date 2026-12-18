// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "3g.hpp"

#include "CBillboard.hpp"

#include <algorithm>
#include <cmath>
#include <vector>

CTextureManaged* CBillboard::m_SortableTex{nullptr};
D3D_VB CBillboard::m_VB{nullptr};
D3D_IB CBillboard::m_IB{nullptr};

namespace {
constexpr int MAX_BBOARDS = 8196;
// Leave 0xffff unused for fixed index restart on WebGL.
constexpr int MAX_BATCH = (1 << 16) / 4 - 1;

struct SortedQuad {
    int depth, order;
    const CBillboard *quad;
};
std::vector<SortedQuad> sorted;

// Additive light, flame and beam sprites can share a draw regardless of
// their shape. Search the handful of textures instead of every particle.
struct AdditiveGroup {
    CTextureManaged *texture;
    std::vector<const CBillboard *> quads;
    std::vector<const CBillboardLine *> lines;
    int first, count;
};
std::vector<AdditiveGroup> groups;
size_t activeGroups;

AdditiveGroup &groupFor(CTextureManaged *texture) {
    for (size_t i = 0; i < activeGroups; ++i) {
        if (groups[i].texture == texture)
            return groups[i];
    }
    if (activeGroups == groups.size())
        groups.emplace_back();
    auto &group = groups[activeGroups++];
    group.texture = texture;
    return group;
}

void clearQueues() {
    sorted.clear();
    for (size_t i = 0; i < activeGroups; ++i) {
        groups[i].quads.clear();
        groups[i].lines.clear();
    }
    activeGroups = 0;
}
} // namespace

void CBillboard::SortEndDraw(const View &view) {
    DTRACE();

    // Reject only sprites wholly outside a side plane. Include the rotated
    // corners, animated position offset and half-pixel raster margin.
    auto hidden = [&](const CBillboard *q) {
        if (!(q->m_Color >> 24)) return true;
        const float radius = std::abs(q->m_Scale) * 1.415f + std::abs(q->m_Offset.x) +
                             std::abs(q->m_Offset.y) + view.margin;
        for (auto *plane : view.sides)
            if (plane->Distance(q->m_Pos) < -radius) return true;
        return false;
    };
    auto hiddenLine = [&](const CBillboardLine *line) {
        if (!(line->m_Color >> 24)) return true;
        const float radius = std::abs(line->m_Width) * 0.5f + view.margin;
        for (auto *plane : view.sides)
            if (plane->Distance(line->m_Pos0) < -radius && plane->Distance(line->m_Pos1) < -radius)
                return true;
        return false;
    };
    std::erase_if(sorted, [&](const SortedQuad &item) { return hidden(item.quad); });
    const int ns = int(sorted.size());
    size_t count = sorted.size();
    for (size_t i = 0; i < activeGroups; ++i) {
        std::erase_if(groups[i].quads, hidden);
        std::erase_if(groups[i].lines, hiddenLine);
        count += groups[i].quads.size() + groups[i].lines.size();
    }
    count = std::min<size_t>(MAX_BATCH, count);

    if (count) {
        if (m_VB == NULL || m_IB == NULL)
            Init();

        std::sort(sorted.begin(), sorted.end(), [](const SortedQuad &a, const SortedQuad &b) {
            return a.depth == b.depth ? a.order < b.order : a.depth < b.depth;
        });
        SBillboardVertex *vb;
        LOCKP_VB_DYNAMIC(m_VB, 0, count * 4 * sizeof(SBillboardVertex), &vb);
        for (const auto &item : sorted) {
            item.quad->UpdateVBSlot(vb, view.inverse);
            vb += 4;
        }

        int used = ns;
        auto emit = [&](const auto &items, const auto &transform) {
            for (auto *item : items) {
                if (used == MAX_BATCH) break;
                item->UpdateVBSlot(vb, transform);
                vb += 4;
                ++used;
            }
        };
        for (size_t i = 0; i < activeGroups; ++i) {
            auto &group = groups[i];
            group.first = used;
            emit(group.quads, view.inverse);
            emit(group.lines, view.eye);
            group.count = used - group.first;
        }
        UNLOCK_VB(m_VB);

        ASSERT_DX(g_D3DD->SetFVF(BILLBOARD_FVF));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, TRUE));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHAREF, 0));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_LIGHTING, FALSE));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));
        ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(1, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_TEXCOORDINDEX, 0));
        ASSERT_DX(g_D3DD->SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, 1));
        ASSERT_DX(g_D3DD->SetTextureStageState(0, D3DTSS_RESULTARG, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_SRCBLEND, D3DBLEND_SRCALPHA));
        SetTextureStages(TextureStages::Sprite);
        ASSERT_DX(g_D3DD->SetStreamSource(0, GET_VB(m_VB), 0, sizeof(SBillboardVertex)));
        ASSERT_DX(g_D3DD->SetIndices(GET_IB(m_IB)));

        if (ns) {
            ASSERT_DX(g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA));
            ASSERT_DX(g_D3DD->SetTexture(0, m_SortableTex->Tex()));
            ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, 0, 0, ns * 4, 0, ns * 2));
        }
        if (activeGroups) {
            g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);
            for (size_t i = 0; i < activeGroups; ++i) {
                const auto &group = groups[i];
                if (!group.count) continue;
                group.texture->Preload();
                ASSERT_DX(g_D3DD->SetTexture(0, group.texture->Tex()));
                ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, 0, group.first * 4, group.count * 4,
                                                       group.first * 6, group.count * 2));
            }
        }
    }
    clearQueues();

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHAREF, 0x08));
}

void CBillboard::SortIntense() const {
    groupFor(m_Tex).quads.push_back(this);
}

void CBillboard::Sort(const D3DXMATRIX &sort) const {
    if (m_Intense) {
        SortIntense();
        return;
    }
    if (sorted.size() < MAX_BBOARDS) {
        const int depth = Double2Int((sort._13 * m_Pos.x + sort._23 * m_Pos.y + sort._33 * m_Pos.z + sort._43) * 256.0);
        sorted.push_back({depth, int(sorted.size()), this});
    }
}

CBillboard::~CBillboard() {
    DTRACE();
#ifdef _DEBUG
    if (activeGroups)
    {
        debugbreak();
    }
#endif
#ifdef _DEBUG
    if (!release_called) {
        debugbreak();
    }
#endif
}

void CBillboard::Release(void) {
    DTRACE();

#ifdef _DEBUG
    if (activeGroups)
    {
        debugbreak();
    }
    release_called = true;
#endif
}

void CBillboard::Init(void) {
    DTRACE();

    if (m_VB == NULL) {
        CREATE_VB_DYNAMIC(MAX_BATCH * 4 * sizeof(SBillboardVertex), BILLBOARD_FVF, m_VB);
    }

    if (m_IB == NULL) {
        CREATE_IB16(MAX_BATCH * 6, m_IB);

        if (m_IB != NULL) {
            WORD *p;
            LOCK_IB(m_IB, &p);
            for (int i = 0; i < MAX_BATCH; ++i) {
                const int v = i * 4;
                *p++ = WORD(v);
                *p++ = WORD(v + 1);
                *p++ = WORD(v + 2);
                *p++ = WORD(v + 1);
                *p++ = WORD(v + 3);
                *p++ = WORD(v + 2);
            }
            UNLOCK_IB(m_IB);
        }
    }
}

void CBillboard::Deinit(void) {
    clearQueues();
    if (m_VB != NULL)
        DESTROY_VB(m_VB);
    if (m_IB != NULL)
        DESTROY_IB(m_IB);
}

CBillboard::CBillboard(TRACE_PARAM_DEF const D3DXVECTOR3 &pos, float scale, float angle, DWORD color,
                       const SBillboardTexture *tex)
  :
#ifdef _DEBUG
    m_file(_file), m_line(_line),
#endif
    m_Intense(false), m_Pos(pos), m_Scale(scale), m_Color(color), m_Texture(tex) {
    DTRACE();

    SetAngle(angle, 0, 0);

#ifdef _DEBUG
    release_called = false;
#endif
}

CBillboard::CBillboard(TRACE_PARAM_DEF const D3DXVECTOR3 &pos, float scale, float angle, DWORD color,
                       CTextureManaged *tex)
  :  // intense
#ifdef _DEBUG
    m_file(_file), m_line(_line),
#endif
    m_Intense(true), m_Pos(pos), m_Scale(scale), m_Color(color), m_Tex(tex) {
    DTRACE();

    SetAngle(angle, 0, 0);

#ifdef _DEBUG
    release_called = false;
#endif
}

void CBillboard::UpdateVBSlot(SBillboardVertex *vb, const D3DXMATRIX &iview) const
{
    const D3DXVECTOR3 right(iview._11, iview._12, iview._13);
    const D3DXVECTOR3 up(iview._21, iview._22, iview._23);
    const auto x = right * (m_Cos * m_Scale) + up * (m_Sin * m_Scale);
    const auto y = right * (-m_Sin * m_Scale) + up * (m_Cos * m_Scale);
    const auto center = right * m_Offset.x + up * m_Offset.y + m_Pos;
    const auto uv = m_Intense ? SBillboardTexture{0, 0, 1, 1} : *m_Texture;
    vb[0] = {center - (x + y), m_Color, uv.tu0, uv.tv1};
    vb[1] = {center - (x - y), m_Color, uv.tu0, uv.tv0};
    vb[2] = {center + (x - y), m_Color, uv.tu1, uv.tv1};
    vb[3] = {center + (x + y), m_Color, uv.tu1, uv.tv0};
}

void CBillboard::DrawNow(const D3DXMATRIX &iview) {
    if (!m_Intense)
        return;

    ASSERT_DX(g_D3DD->SetFVF(BILLBOARD_FVF));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);

    SetTextureStages(TextureStages::Sprite);

    SBillboardVertex vb[4];

    UpdateVBSlot(vb, iview);

    m_Tex->Preload();
    g_D3DD->SetTexture(0, m_Tex->Tex());

    D3DXMATRIX wrld;
    D3DXMatrixIdentity(&wrld);
    g_D3DD->SetTransform(D3DTS_WORLD, &wrld);

    g_D3DD->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, &vb, sizeof(SBillboardVertex));

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
}

////////////////////////////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////////////////////////////

CBillboardLine::CBillboardLine(TRACE_PARAM_DEF const D3DXVECTOR3 &pos0, const D3DXVECTOR3 &pos1, float width,
                               DWORD color, CTextureManaged *tex)
  :
#ifdef _DEBUG
    m_file(_file), m_line(_line),
#endif
    CMain(), m_Pos0(pos0), m_Pos1(pos1), m_Width(width), m_Color(color), m_Tex(tex) {

#ifdef _DEBUG
    release_called = false;
#endif
}

CBillboardLine::~CBillboardLine()
{
    // do nothing
#ifdef _DEBUG
    if (activeGroups)
    {
        debugbreak();
    }
    if (!release_called)
    {
        debugbreak();
    }
#endif
}

void CBillboardLine::Release(void)
{
    DTRACE();

#ifdef _DEBUG
    release_called = true;
#endif
    ASSERT(!activeGroups);
}

void CBillboardLine::UpdateVBSlot(SBillboardVertex *vb, const D3DXVECTOR3 &campos) const {
    const auto dir = m_Pos1 - m_Pos0;
    const auto view = campos - (m_Pos0 + m_Pos1) * 0.5f;
    D3DXVECTOR3 left;
    D3DXVec3Cross(&left, &dir, &view);
    D3DXVec3Normalize(&left, &left);
    left *= m_Width * 0.5f;

    vb[0] = {m_Pos0 + left, m_Color, 0, 1};
    vb[1] = {m_Pos0 - left, m_Color, 0, 0};
    vb[2] = {m_Pos0 + (dir + left), m_Color, 1, 1};
    vb[3] = {m_Pos0 + (dir - left), m_Color, 1, 0};
}

void CBillboardLine::DrawNow(const D3DXVECTOR3 &campos) const
{
    ASSERT_DX(g_D3DD->SetFVF(BILLBOARD_FVF));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);

    SetTextureStages(TextureStages::Sprite);

    SBillboardVertex vb[4];

    UpdateVBSlot(vb, campos);

    m_Tex->Preload();
    g_D3DD->SetTexture(0, m_Tex->Tex());

    D3DXMATRIX wrld;
    D3DXMatrixIdentity(&wrld);
    g_D3DD->SetTransform(D3DTS_WORLD, &wrld);

    g_D3DD->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, &vb, sizeof(SBillboardVertex));

    g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
}

void CBillboardLine::AddToDrawQueue() const {
    groupFor(m_Tex).lines.push_back(this);
}
