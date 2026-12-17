// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include <bit>
#include <span>
#include <vector>
#include "MatrixWater.hpp"
#include "CReminder.hpp"

#include "BigVB.hpp"
#include "BigIB.hpp"

class MapReader;

//#define TEXTURES_OFF

//#define LANDSCAPE_BOTTOM_USE_NORMALES
#define LANDSCAPE_TOP_USE_NORMALES
#define LANDSCAPE_SURF_USE_NORMALES

typedef struct {
    D3DXVECTOR2 pos;
    D3DXVECTOR2 dir;
    bool used;
} SPreInshorewave;

#ifdef LANDSCAPE_BOTTOM_USE_NORMALES
#define MATRIX_MAP_BOTTOM_VERTEX_FORMAT (D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_DIFFUSE | D3DFVF_TEX2)
#else
#define MATRIX_MAP_BOTTOM_VERTEX_FORMAT (D3DFVF_XYZ | D3DFVF_DIFFUSE | D3DFVF_TEX2)
#endif

typedef struct {
    float u, v;
} Svtc;

struct SMatrixMapVertexBottomInt {
    D3DXVECTOR3 v;
#ifdef LANDSCAPE_BOTTOM_USE_NORMALES
    D3DXVECTOR3 n;
#endif
    DWORD defcol;
};

struct SMatrixMapVertexBottom {
    SMatrixMapVertexBottomInt ivd;
    Svtc tc[2];

    static const DWORD FVF = MATRIX_MAP_BOTTOM_VERTEX_FORMAT;
};

struct SMapZVertex {
    D3DXVECTOR3 v;
    float weight;

    static const DWORD FVF = D3DFVF_XYZB1;
};

class CMatrixMapStatic;
class CMatrixMapTextureFinal;
class CMatrixMapGroup;
class CTerSurface;
class CMatrixShadowProj;

//#define GRPFLAG_VISIBLE     SETBIT(0)
#define GRPFLAG_HASWATER SETBIT(1)
//#define GRPFLAG_HASFLYER    SETBIT(2)
#define GRPFLAG_HASBASE SETBIT(3)

struct SBottomGeometry {
    int idxbase;  // index base
    int tricnt;   // primitives count
    int vertcnt;  // verts count
    int minvidx;  // min vertex index
    int texture;  // texture index
};

struct SObjectCore;

/**
 * @brief A group is basically a chunk a map terrain consists from.
 *
 * This is done for optimization purposes to enable frustum culling and other techniques.
 *
 * Includes a group of geometry to draw, integrates VBO, IBO etc.
 *
 * Seems like all static objects (including mesh map objects and robots) are bound to a chunk(or multiple chunks),
 *      and are drawn only if this chunk is drawn itself(if the chunk is visible)
 *
 * It also includes inshore waves! They are rendered in chunks as well.
 */
class CMatrixMapGroup : public CMain {
    // Release GPU pages after a period of inactivity.
    SRemindCore m_RemindCore;
    static CBigVB<SMatrixMapVertexBottom> *m_BigVB_bottom;
    static CBigIB *m_BigIB_bottom;
    SBigVBSource<SMatrixMapVertexBottom> m_VertsSource_bottom;
    SBigIBSource m_IdxsSource_bottom;
    std::vector<SBottomGeometry> m_BottomGeometry;

    D3DXVECTOR2 p0{}, p1{};
    D3DXMATRIX m_Matrix{};

    float m_maxz{}, m_minz{};
    float m_maxz_obj{};         // with objects (except robots and flyers)
    float m_maxz_obj_robots{};  // same as m_maxz_obj, but with robots

    DWORD m_Flags{};

    CTextureManaged *m_WaterAlpha{};
#ifdef MATRIX_HOSTED
    CMatrixWater::Cells m_WaterCells{};
#endif

    std::vector<SInshorewave> m_Inshorewaves;
    std::vector<SPreInshorewave> m_PreInshorewaves;

    std::vector<CMatrixMapStatic *> m_Objects;
    std::uint64_t m_NonScenerySlots{};
    void UpdateObjectSlot(int i);

    std::vector<CTerSurface *> m_Surfaces;
    std::vector<CMatrixShadowProj *> m_Shadows;

    float m_CamDistSq{};  // squared camera distance, updated in GraphicTakt

    SObjectCore *m_RenderShadowObject{};

public:
#ifdef _DEBUG
    static int m_DPCalls;
#endif

    static void StaticInit(void) {
        m_BigVB_bottom = NULL;
        m_BigIB_bottom = NULL;
    }

    CMatrixMapGroup();
    ~CMatrixMapGroup();

    CMatrixMapStatic *GetObject(int i) const { return m_Objects[i]; }
    int ObjectsCnt() const { return int(m_Objects.size()); }
    // Unit-only queries skip scenery without changing the order seen by
    // callbacks. Densely populated groups scan the tail normally.
    int NextObjectSlot(int start, bool includeScenery) const {
        if (includeScenery || start >= 64) return start;
        return std::countr_zero(m_NonScenerySlots & (~std::uint64_t{} << start));
    }

    // bool IsVisible(void) const {return FLAG(m_Flags, GRPFLAG_VISIBLE);}
    // void SetVisible(bool vis) {INITFLAG(m_Flags, GRPFLAG_VISIBLE, vis);}

    bool HasWater(void) const { return FLAG(m_Flags, GRPFLAG_HASWATER); }
    // bool HasFlyer(void) const {return FLAG(m_Flags, GRPFLAG_HASFLYER);}
    CTextureManaged *GetWaterAlpha(void) { return m_WaterAlpha; }
#ifdef MATRIX_HOSTED
    const CMatrixWater::Cells &GetWaterCells() const { return m_WaterCells; }
#endif

    bool IsBaseOn(void) const { return FLAG(m_Flags, GRPFLAG_HASBASE); }

    const D3DXVECTOR2 &GetPos0() const { return p0; }
    const D3DXVECTOR2 &GetPos1() const { return p1; }

    float GetMinZ(void) const { return m_minz; }
    float GetMaxZObj(void) const { return m_maxz_obj; }
    float GetMaxZObjRobots(void) const { return m_maxz_obj_robots; }
    float GetMaxZLand(void) const { return m_maxz; }

    void RecalcMaxZ(void);
    void AddNewZObj(float z) {
        if (z > m_maxz_obj) {
            m_maxz_obj = z;
        }
        if (m_maxz_obj_robots < m_maxz_obj) {
            m_maxz_obj_robots = m_maxz_obj;
        }
    }
    void AddNewZObjRobots(float z) {
        if (z > m_maxz_obj_robots)
            m_maxz_obj_robots = z;
    }

    bool IsInFrustum(void) const;
    inline bool IsPointIn(const D3DXVECTOR2 &p) {
        return (p.x >= p0.x) && (p.x < p1.x) && (p.y >= p0.y) && (p.y < p1.y);
    }

    void AddObject(CMatrixMapStatic *obj);
    void SubObject(CMatrixMapStatic *obj);

    CMatrixMapStatic *FindObjectAny(DWORD mask, const D3DXVECTOR3 &pos, float maxdist, float scale_radius, int &i);
    CMatrixMapStatic *FindObjectAny(DWORD mask, const D3DXVECTOR2 &pos, float maxdist, float scale_radius, int &i);

    void BuildBottom(int x, int y, MapReader &rawbottom);
    void BuildWater(int x, int y);
    void InitInshoreWaves(int n, const float *xx, const float *yy, const float *nxx, const float *nyy);

    void RemoveShadow(const CMatrixShadowProj *s);
    void AddShadow(CMatrixShadowProj *s);
    void DrawShadowProj(std::vector<CMatrixShadowProj *> *stencil = nullptr);

    void AddSurface(CTerSurface *surf) { m_Surfaces.push_back(surf); }

    static void MarkAllBuffersNoNeed(void);

    static void BeforeDrawAll(void) {
        m_BigVB_bottom->BeforeDraw();
        m_BigIB_bottom->BeforeDraw();
    };
    void BeforeDraw(void);

    /**
     * @brief Draws the bottom layer terrain.
     */
    void Draw(void);
#ifdef MATRIX_HOSTED
    static void DrawVisible(std::span<CMatrixMapGroup *const> groups);
#endif
    // void DrawZ(void);

    void DX_Free(void) {
        m_VertsSource_bottom.MarkNoNeed(m_BigVB_bottom);
        m_IdxsSource_bottom.MarkNoNeed(m_BigIB_bottom);
    }
    void DX_Prepare(void) {
        m_VertsSource_bottom.Prepare(m_BigVB_bottom);
        m_IdxsSource_bottom.Prepare(m_BigIB_bottom);
    };
    void BeforeDrawSurfaces(void);

    void DrawInshorewaves(void);
    void SortObjects(const D3DXMATRIX &sort);
    /**
     * @brief Draws inshore waves (flushes) near beaches.
     */
    void GraphicTakt(int step);
    void PauseTakt(int step);

#ifdef _DEBUG
    void DrawBBox(void);
#endif
};

typedef CMatrixMapGroup *PCMatrixMapGroup;
