// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixEffect.hpp"
#include "../MatrixMap.hpp"
#include "MatrixEffectSelection.hpp"
#include <algorithm>
#include <cmath>

CMatrixEffectSelection::CMatrixEffectSelection(const D3DXVECTOR3 &pos, float r, DWORD color)
    : m_Pos(pos), m_Radius(r), m_Color_current(0) {
    m_EffectType = EFFECT_SELECTION;
    const int count = std::max(10, Float2Int(M_PI_MUL(2 * r) / SEL_PP_DIST));
    const float da = M_PI_MUL(2.0 / float(count));
    auto &texture = m_BBTextures[BBT_SELDOT];
    m_Points.reserve(count);
    for (int i = 0; i < count; ++i) {
        float s, c;
        SinCos(float(i) * da, &s, &c);
        const D3DXVECTOR3 offset(s * r, c * r, 0);
        if (texture.IsIntense()) m_Points.emplace_back(offset, color, texture.tex);
        else m_Points.emplace_back(offset, color, &texture.bbt);
    }
    SetColor(color);
}

CMatrixEffectSelection::~CMatrixEffectSelection() {
    for (auto &point : m_Points) point.dot.Release();
}

void CMatrixEffectSelection::BeforeDraw() {
    for (auto &point : m_Points) point.dot.SetPos(m_Pos + point.offset);
}

void CMatrixEffectSelection::Draw() const {
    for (const auto &point : m_Points) point.dot.Sort(g_MatrixMap->m_Camera.GetViewMatrix());
}

void CMatrixEffectSelection::Takt(float step) {
    if (FLAG(m_Flags, SELF_KIP)) {
#ifdef _DEBUG
        g_MatrixMap->SubEffect(DEBUG_CALL_INFO, this);
#else
        g_MatrixMap->SubEffect(this);
#endif
        return;
    }
    if (m_ColorTime >= 0) {
        m_Color_current = LIC(m_ColorTo, m_ColorFrom, m_ColorTime * INVERT(SEL_COLOR_CHANGE_TIME));
        m_ColorTime -= step;
        if (m_ColorTime < 0) m_Color_current = m_ColorTo;
    }

    // On a regular ring the other dots' tangential forces cancel, so the
    // normalized repulsion is radial. Preserve the small extra rotation from
    // the old sequential sweep: half the dots had moved on average, and a
    // chord's direction changes by half the endpoint's angular displacement.
    const float dt = 0.1f * step;
    const float speed = SEL_SPEED * (1.f + 0.25f * dt / std::max(1.f, dt + m_Radius));
    for (auto &point : m_Points) {
        auto &p = point.offset;
        const float r = std::sqrt(p.x * p.x + p.y * p.y);
        if (r > 0) {
            const float dx = p.x * (dt / r), dy = p.y * (dt / r);
            p.x += dx + dy * speed;
            p.y += dy - dx * speed;
        }
        p.z = std::max(0.f, g_MatrixMap->GetZ(m_Pos.x + p.x, m_Pos.y + p.y) + SEL_SIZE - m_Pos.z);
        const float length = D3DXVec3Length(&p);
        if (length > m_Radius) p *= m_Radius / length;
        point.dot.SetColor(m_Color_current);
    }
}

void CMatrixEffectSelection::Release(void) {
    DTRACE();
    SetDIP();
    HDelete(CMatrixEffectSelection, this, m_Heap);
}
