// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once
#include <type_traits>
#include <vector>

class CMatrixMapObject;
class MapReader;

class CMatrixShadowProj : public CVOShadowProj {
    DWORD m_DrawFrame;
    CMatrixMapStatic *m_Owner;
    D3DXVECTOR3 m_BoundsMin{}, m_BoundsMax{};

public:
    bool ShouldDraw();
    void UpdateBounds();
#ifdef MATRIX_HOSTED
    bool HasStaticGeometry() const { return m_preVB.Page() >= 0; }
    static void BakeMasks(const std::vector<CMatrixMapStatic *> &objects);
    static void DrawStencil(std::vector<CMatrixShadowProj *> &shadows);
#endif
    void ReadGeometry(MapReader &raw);

    CMatrixMapStatic *GetOwner(void) { return m_Owner; }

    CMatrixShadowProj(CHeap *heap, CMatrixMapStatic *owner) : CVOShadowProj(heap), m_DrawFrame(-1), m_Owner(owner) {}
    ~CMatrixShadowProj();
};

class CMatrixShadowCliper : public CVOShadowCliper {
    CVOShadowProj *m_Shadowproj;
    D3DXMATRIX m_World;

public:
    CMatrixShadowCliper(CVOShadowProj *sp) : m_Shadowproj(sp), CVOShadowCliper(){};
    virtual ~CMatrixShadowCliper(void){};

    D3DXMATRIX *WorldMatrix(void) { return &m_World; }

    virtual void Render(void);
    virtual void BeforeRender(void);
};

void ShadowProjBuildGeom(CVOShadowProj &sp, CVectorObjectAnim &obj, int noframe, const D3DXMATRIX &objma,
                         const D3DXMATRIX &iobjma, D3DXVECTOR3 &light, int mapradius, bool join_to_group);
void ShadowProjBuildTexture(CVOShadowProj &sp, CVectorObjectAnim &obj, const D3DXMATRIX &inverse,
                            int texsize, bool doclip, CMatrixMapObject *special);

void ShadowProjBuildUnits(CVOShadowProj &shadow, int count, CVectorObjectAnim **models, const int *frames,
                          const D3DXMATRIX *local, const SObjectCore &core, DWORD request, int textureSize, bool grouped);

// Robots render their own receivers. Cannons register theirs with the map groups.
// Gather the same pose once even when both geometry and texture need refreshing.
template<class Shadow, class Unit, size_t N>
void UpdateUnitShadow(Shadow *&shadow, const Unit (&units)[N], int count, const SObjectCore &core,
                      EShadowType type, DWORD request, int textureSize) {
    constexpr bool grouped = std::is_same_v<Shadow, CMatrixShadowProj>;
    if (request & MR_ShadowProjGeom) {
        if (type != SHADOW_PROJ_DYNAMIC) {
            if (shadow) HDelete(Shadow, shadow, g_MatrixHeap);
            shadow = nullptr;
            return;
        }
        if (!shadow) {
            if constexpr (grouped)
                shadow = HNew(g_MatrixHeap) Shadow(g_MatrixHeap, core.m_Object);
            else
                shadow = HNew(g_MatrixHeap) Shadow(g_MatrixHeap);
        }
    }
    if (!shadow) return;
    CVectorObjectAnim *models[N];
    int frames[N];
    D3DXMATRIX local[N];
    for (int i = 0; i < count; ++i) {
        models[i] = units[i].m_Graph;
        ASSERT(models[i] && models[i]->VO());
        frames[i] = models[i]->GetVOFrame();
        local[i] = units[i].m_Matrix * core.m_IMatrix;
    }
    ShadowProjBuildUnits(*shadow, count, models, frames, local, core, request, textureSize, grouped);
    if (!shadow->IsProjected()) {
        HDelete(Shadow, shadow, g_MatrixHeap);
        shadow = nullptr;
    }
}
