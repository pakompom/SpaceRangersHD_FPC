// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#ifndef MATRIX_TER_SURFACE_INCLUDE
#define MATRIX_TER_SURFACE_INCLUDE

#include "BigVB.hpp"
#include "BigIB.hpp"
#include "MapReader.hpp"
#include <memory>
#include <vector>

#define SURFF_MACRO SETBIT(0)
#define SURFF_GLOSS SETBIT(1)
#define SURFF_WHITE SETBIT(2)

#define SURFF_WRAPY SETBIT(3)

#define SURF_TYPES_COUNT 8

#define SURF_TYPE                   (0)
#define SURF_TYPE_MACRO             (SURFF_MACRO)
#define SURF_TYPE_GLOSS             (SURFF_GLOSS)
#define SURF_TYPE_MACRO_GLOSS       (SURFF_MACRO | SURFF_GLOSS)
#define SURF_TYPE_WHITE             (SURFF_WHITE)
#define SURF_TYPE_MACRO_WHITE       (SURFF_MACRO | SURFF_WHITE)
#define SURF_TYPE_GLOSS_WHITE       (SURFF_GLOSS | SURFF_WHITE)
#define SURF_TYPE_MACRO_GLOSS_WHITE (SURFF_MACRO | SURFF_GLOSS | SURFF_WHITE)
#define SURF_FLAG_MASK              (SURFF_MACRO | SURFF_GLOSS | SURFF_WHITE)

class CTerSurface : public Base::CMain {
    struct STerSurfVertex {
        D3DXVECTOR3 p;
        D3DXVECTOR3 n;
        DWORD color;
        float tu;
        float tv;

        static const DWORD FVF = (D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_DIFFUSE | D3DFVF_TEX1);
    };
    struct STerSurfVertexM {
        D3DXVECTOR3 p;
        D3DXVECTOR3 n;
        DWORD color;
        float tu;
        float tv;
        float tum;
        float tvm;

        static const DWORD FVF = (D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_DIFFUSE | D3DFVF_TEX2);
    };

    DWORD m_Flags{};
    DWORD m_Color;
    CTextureManaged *m_Tex{};
    CTextureManaged *m_TexGloss{};

    unsigned m_DrawFrameMarker = 0;
    int m_Index;  // draw order

    static CBigIB *m_BigIB;
    static CBigVB<STerSurfVertex> *m_BigVB;
    static CBigVB<STerSurfVertexM> *m_BigVBM;

    SBigVBSource<STerSurfVertex> m_VertsSource;
    SBigVBSource<STerSurfVertexM> m_VertsSourceM;
#ifdef MATRIX_HOSTED
    // Immutable indices relative to a 16-bit window within one vertex page.
    std::vector<WORD> m_Triangles;
    int m_Page, m_Base;
    CTerSurface *m_Next;
#else
    SBigIBSource m_IdxsSource;
    float m_DispX, m_DispY;
#endif

    // Groups and vertex pages hold pointers into this array. Sort the draw list only.
    static std::unique_ptr<CTerSurface[]> m_Surfaces;
    static std::vector<CTerSurface *> m_SurfacesDraw;
    static unsigned m_DrawMarker;
    D3DXVECTOR3 m_BoundsMin{}, m_BoundsMax{};
    void Draw(std::span<const WORD> indices = {});

public:
    static void StaticInit(void) {
        m_BigIB = NULL;
        m_BigVB = NULL;
        m_BigVBM = NULL;
        m_DrawMarker = 0;
    }

    static bool IsSurfacesPresent(void) { return !m_SurfacesDraw.empty(); }
    static void AllocSurfaces(int n);
    static void SortSurfaces();
    static void ClearSurfaces(void);

    static void Load(int i, MapReader raw, bool macro);

    static void BeforeDrawAll(void) {
        if (m_BigVB)
            m_BigVB->BeforeDraw();
        if (m_BigVBM)
            m_BigVBM->BeforeDraw();
        if (m_BigIB)
            m_BigIB->BeforeDraw();

        ++m_DrawMarker;
    }

    static void MarkAllBuffersNoNeed(void) {
        if (m_BigVB)
            m_BigVB->ReleaseBuffers();
        if (m_BigVBM)
            m_BigVBM->ReleaseBuffers();
        if (m_BigIB)
            m_BigIB->ReleaseBuffers();
    }

    static void DrawAll(bool all);

    CTerSurface() = default;
    ~CTerSurface(void);

    void BeforeDraw(void);

private:
    template<class Vertex>
    void LoadGeometry(MapReader &raw, SBigVBSource<Vertex> &source, CBigVB<Vertex> *&buffer);
};

#endif
