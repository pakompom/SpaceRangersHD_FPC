// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#ifndef SHADOW_STENCIL_INCLUDE
#define SHADOW_STENCIL_INCLUDE

#include "VectorObject.hpp"

#include <vector>

class CVOShadowStencil {
    using ClipLength = float (*)(const D3DXVECTOR3 &, const D3DXVECTOR3 &, float);
    static inline ClipLength m_ClipLength{};

#ifndef MATRIX_HOSTED
    // Legacy D3D9 owns a dynamic buffer pair for each caster.
    bool m_DirtyDX = true;
    D3D_VB m_VB{};
    D3D_IB m_IB{};
    size_t m_IBSize{}, m_VBSize{};
    static inline CVOShadowStencil *m_First, *m_Last;
    CVOShadowStencil *m_Prev, *m_Next;
#endif

    CVectorObject *m_vo{};
    int m_FrameFor = -1;
    struct Frame {
        std::vector<D3DXVECTOR3> m_preVerts;
        std::vector<WORD> m_preInds;
        std::vector<BYTE> m_facing;
        bool m_invert{};
        SVONormal m_light{};
        D3DXVECTOR4 m_extent{};
#ifdef MATRIX_HOSTED
        D3DXVECTOR4 m_ray;
#endif
        bool UpdateFacing(const SVOShadowFrame &mesh, SVONormal light, bool invert);
    };
    std::vector<Frame> m_Frames;

public:
    static void StaticInit(ClipLength clip) {
        m_ClipLength = clip;
#ifndef MATRIX_HOSTED
        m_First = m_Last = nullptr;
#endif
    }
    static void BeforeRenderAll() { ASSERT_DX(g_D3DD->SetFVF(D3DFVF_XYZ)); }

#ifdef MATRIX_HOSTED
    static void MarkAllBuffersNoNeed() {}
    void BeforeRender() {}
    void DX_Free() {}
#else
    CVOShadowStencil();
    ~CVOShadowStencil();
    static void MarkAllBuffersNoNeed();
    void BeforeRender();
    void DX_Free();
#endif

    bool IsReady() const { return !m_Frames.empty(); }
    void Build(CVectorObjectAnim &model, const D3DXMATRIX &world, const D3DXMATRIX &inverse,
               const D3DXVECTOR3 &light, float len, bool invert = false);
    void Render(const D3DXMATRIX &world);
};

#endif
