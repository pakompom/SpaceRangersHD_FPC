// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixMultiSelection.hpp"
#include "MatrixMap.hpp"
#include "MatrixRobot.hpp"
#include "MatrixMapStatic.hpp"

#include <algorithm>

namespace {
constexpr int FadeMs = 50;
constexpr int MaxSelected = 30;

void drawOutline(const Base::CRect &rect, int age) {
    constexpr DWORD green = 0xff00ff00, black = 0x80000000;
    const auto line = [&](int inset, DWORD color) {
        const float x0 = float(rect.left + inset), y0 = float(rect.top + inset);
        const float x1 = float(rect.right - inset), y1 = float(rect.bottom - inset);
        const D3DXVECTOR4 v[] = {{x0, y0, 0, 1}, {x1, y0, 0, 1}, {x1, y1, 0, 1},
                                {x0, y1, 0, 1}, {x0, y0, 0, 1}};
        g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, LIC(color, color & 0x00ffffff, float(age) / FadeMs));
        g_D3DD->DrawPrimitiveUP(D3DPT_LINESTRIP, 4, v, sizeof(D3DXVECTOR4));
    };
    line(0, green);
    line(-1, black);
    line(1, black);
}
}

bool CMultiSelection::DrawPass1() const {
    if (!active) return false;

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILENABLE, TRUE));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILFUNC, D3DCMP_ALWAYS));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILZFAIL, D3DSTENCILOP_KEEP));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILFAIL, D3DSTENCILOP_KEEP));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILREF, 0x1));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILMASK, 0xffffffff));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILWRITEMASK, 0xffffffff));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILPASS, D3DSTENCILOP_REPLACE));

    auto box = bounds;
    box.Normalize();
    D3DRECT r{box.left, box.top, box.right, box.bottom};
    ASSERT_DX(g_D3DD->Clear(1, &r, D3DCLEAR_ZBUFFER | D3DCLEAR_STENCIL | D3DCLEAR_TARGET, 0, 1.0f, 1));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILFUNC, D3DCMP_NOTEQUAL));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILZFAIL, D3DSTENCILOP_KEEP));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILFAIL, D3DSTENCILOP_KEEP));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILPASS, D3DSTENCILOP_KEEP));

    return true;
}

void CMultiSelection::DrawPass2() const {
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILFUNC, D3DCMP_EQUAL));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILPASS, D3DSTENCILOP_ZERO));
    g_D3DD->SetRenderState(D3DRS_FILLMODE, D3DFILL_WIREFRAME);
}

void CMultiSelection::DrawPassEnd() const {
    g_D3DD->SetRenderState(D3DRS_FILLMODE, D3DFILL_SOLID);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_STENCILENABLE, FALSE));
}

void CMultiSelection::Draw() const {
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
    if (active || !fading.empty()) {
        SetColorOpSelect(0, D3DTA_TFACTOR);
        SetAlphaOpSelect(0, D3DTA_TFACTOR);
        SetColorOpDisable(1);
        g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
        g_D3DD->SetFVF(D3DFVF_XYZRHW);
        for (const auto &outline : fading) drawOutline(outline.rect, outline.age);
        if (active) drawOutline(bounds, 0);
    }
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
    g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}

void CMultiSelection::Tick(int ms) {
    for (auto &outline : fading) outline.age += ms;
    std::erase_if(fading, [](const Outline &outline) { return outline.age > FadeMs; });
}

void CMultiSelection::Begin(const Base::CPoint &pos) {
    if (active || g_MatrixMap->IsPaused()) return;
    bounds = {pos.x, pos.y, pos.x, pos.y};
    active = true;
}

void CMultiSelection::Update(const Base::CPoint &pos) {
    if (!active) return;
    bounds.right = pos.x;
    bounds.bottom = pos.y;
    auto box = bounds;
    box.Normalize();

    // A click can stop at the first robot. Any robots inside a rectangle
    // take priority over buildings, independent of visibility-list order.
    const bool single = (box.right - box.left) * (box.bottom - box.top) < 9;
    items.clear();
    bool robots = false;
    for (int i = 0; i < CMatrixMapStatic::GetVisObjCnt(); ++i) {
        auto *o = CMatrixMapStatic::GetVisObj(i);
        if (o->GetSide() != PLAYER_SIDE) continue;
        if (o->IsLiveRobot()) {
            if (o->AsRobot()->IsCrazy() || !o->InRect(box)) continue;
            if (!robots) items.clear();
            robots = true;
            if (!o->AsRobot()->IsSelected()) o->AsRobot()->SelectByGroup();
        }
        else if (robots || !o->IsLiveBuilding() || !o->InRect(box)) continue;
        if (items.size() < MaxSelected) items.push_back(o);
        if (robots && (single || items.size() == MaxSelected)) break;
    }
}

void CMultiSelection::End(CMatrixGroup *destination) {
    if (!active) return;
    if (destination) {
        for (auto *item : items) destination->AddObject(item, -4);
    }
    items.clear();
    active = false;
    fading.push_back({bounds, 0});
}

bool CMultiSelection::Contains(const CMatrixMapStatic *object) const {
    return std::ranges::find(items, object) != items.end();
}

void CMultiSelection::Remove(const CMatrixMapStatic *object) {
    std::erase(items, object);
}
