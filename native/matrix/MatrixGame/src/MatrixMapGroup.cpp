// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <memory>
#include <tuple>
#include <type_traits>
#include <vector>

#include "MatrixMap.hpp"
#include "MapReader.hpp"
#include "MatrixMapGroup.hpp"
#include "MatrixObject.hpp"
#include "MatrixRobot.hpp"
#include "MatrixRenderPipeline.hpp"
#include "MatrixTerSurface.hpp"
#include "MatrixShadowManager.hpp"

//#define DRAW_GROUP_BBOX

CBigVB<SMatrixMapVertexBottom> *CMatrixMapGroup::m_BigVB_bottom;
CBigIB *CMatrixMapGroup::m_BigIB_bottom;

#ifdef _DEBUG
int CMatrixMapGroup::m_DPCalls = 0;
#endif

#ifdef MATRIX_HOSTED
namespace {
// One visible set for the shared terrain pages. Draw commands retain the
// previous GPU buffer if the camera changes before submission.
struct TerrainBatch {
    struct Range {
        CMatrixMapGroup *group;
        SBottomGeometry patch;
    };
    std::vector<CMatrixMapGroup *> groups;
    std::vector<Range> ranges;
    D3D_IB indices{};
    ~TerrainBatch() {
        if (IS_IB(indices)) DESTROY_IB(indices);
    }
};
std::unique_ptr<TerrainBatch> terrain;
}
#endif

static bool FreeResources(uintptr_t user) {
    DTRACE();

    CMatrixMapGroup* g = reinterpret_cast<CMatrixMapGroup*>(user);
    g->DX_Free();
    return false;
}

void CMatrixMapGroup::MarkAllBuffersNoNeed(void) {
    m_BigVB_bottom->ReleaseBuffers();
    m_BigIB_bottom->ReleaseBuffers();
}

#pragma warning(disable : 4355)
CMatrixMapGroup::CMatrixMapGroup(void) : CMain(), m_RemindCore(FreeResources, reinterpret_cast<uintptr_t>(this)) {
    if (m_BigVB_bottom == NULL) {
        m_BigVB_bottom = CBigVB<SMatrixMapVertexBottom>::NewBigVB(g_MatrixHeap);
    }

    if (m_BigIB_bottom == NULL) {
        m_BigIB_bottom = CBigIB::NewBigIB(g_MatrixHeap);
    }
}
#pragma warning(default : 4355)

CMatrixMapGroup::~CMatrixMapGroup() {
    DTRACE();
#ifdef MATRIX_HOSTED
    // Removing a source can shift the base vertex of its page neighbors.
    terrain.reset();
#endif

    if (m_BigVB_bottom && m_VertsSource_bottom.size > 0) {
        if (m_BigVB_bottom->DelSource(&m_VertsSource_bottom)) {
            CBigVB<SMatrixMapVertexBottom>::DestroyBigVB(m_BigVB_bottom);
            m_BigVB_bottom = NULL;
        }
        HFree(m_VertsSource_bottom.verts, g_MatrixHeap);
    }
    if (m_BigIB_bottom && m_IdxsSource_bottom.size > 0) {
        if (m_BigIB_bottom->DelSource(&m_IdxsSource_bottom)) {
            CBigIB::DestroyBigIB(m_BigIB_bottom);
            m_BigIB_bottom = NULL;
        }
        HFree(m_IdxsSource_bottom.inds, g_MatrixHeap);
    }

    if (m_WaterAlpha) CCache::Destroy(m_WaterAlpha);
    for (auto &wave : m_Inshorewaves) wave.Release();
    if (m_RenderShadowObject) m_RenderShadowObject->Release();
}

void CMatrixMapGroup::AddShadow(CMatrixShadowProj *shadow) {
    if (std::find(m_Shadows.begin(), m_Shadows.end(), shadow) == m_Shadows.end())
        m_Shadows.push_back(shadow);
}

void CMatrixMapGroup::RemoveShadow(const CMatrixShadowProj *shadow) {
    auto it = std::find(m_Shadows.begin(), m_Shadows.end(), shadow);
    if (it == m_Shadows.end()) return;
    *it = m_Shadows.back();
    m_Shadows.pop_back();
}

void CMatrixMapGroup::DrawShadowProj([[maybe_unused]] std::vector<CMatrixShadowProj *> *stencil) {
    DTRACE();

    if (m_CamDistSq > DRAW_SHADOWS_DISTANCE_SQ)
        return;
    D3DXMATRIX m = g_MatrixMap->GetIdentityMatrix();

    for (auto *shadow : m_Shadows) {
        if (!shadow->ShouldDraw()) continue;
        if (!shadow->GetTexture()) {
            if (!m_RenderShadowObject)
                m_RenderShadowObject = shadow->GetOwner()->GetCore(DEBUG_CALL_INFO);
            continue;
        }
#ifdef MATRIX_HOSTED
        if (stencil && shadow->HasStaticGeometry()) {
            stencil->push_back(shadow);
            continue;
        }
#endif
        m._41 = shadow->GetDX();
        m._42 = shadow->GetDY();
        ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));
        shadow->Render();
    }
}

bool CMatrixMapGroup::IsInFrustum(void) const {
    D3DXVECTOR3 mins(p0.x, p0.y, m_minz);
    D3DXVECTOR3 maxs(p1.x, p1.y, m_maxz_obj_robots);
    return g_MatrixMap->m_Camera.IsInFrustum(mins, maxs);
    // return g_MatrixMap->IsInFrustum((mins+maxs) * 0.5f);
}

void CMatrixMapGroup::BuildBottom(int x, int y, MapReader &rawbottom) {
    DTRACE();

    m_Matrix = g_MatrixMap->GetIdentityMatrix();

    int w = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.x - x));
    int h = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.y - y));

    m_Matrix._41 = ((w >> 1) + x) * GLOBAL_SCALE;
    m_Matrix._42 = ((h >> 1) + y) * GLOBAL_SCALE;

    p0.x = x * GLOBAL_SCALE;
    p0.y = y * GLOBAL_SCALE;

    p1.x = (x + w) * GLOBAL_SCALE;
    p1.y = (y + h) * GLOBAL_SCALE;

    m_maxz = -10000.0;
    m_minz = 10000.0;

    const float macrotexturestep = 1.0f / g_MatrixMap->m_MacrotextureSize;

    const int patchCount = rawbottom.read<int>();
    if (patchCount < 0 || size_t(patchCount) > rawbottom.remaining() / 8)
        throw std::runtime_error("Invalid map group size");
    m_BottomGeometry.resize(patchCount);

    auto &source = m_IdxsSource_bottom;
    for (auto &patch : m_BottomGeometry) {
        patch.texture = rawbottom.read<int>();
        const auto bytes = rawbottom.read<DWORD>();
        if (bytes % sizeof(WORD) || bytes > static_cast<DWORD>(INT32_MAX - source.size))
            throw std::runtime_error("Invalid map group indices");
        if (!bytes) continue;

        const auto *indices = rawbottom.take(bytes);
        patch.idxbase = source.size / sizeof(WORD);
        patch.tricnt = bytes / (3 * sizeof(WORD));
        source.size += bytes;
        source.inds = static_cast<WORD *>(HAllocEx(source.inds, source.size, g_MatrixHeap));
        auto *first = source.inds + patch.idxbase;
        std::memcpy(first, indices, bytes);
        const auto [low, high] = std::minmax_element(first, first + bytes / sizeof(WORD));
        patch.minvidx = *low;
        patch.vertcnt = *high - *low + 1;
    }

    const auto vsz = rawbottom.read<DWORD>();
    if (vsz % sizeof(SCompileBottomVert) || vsz > rawbottom.remaining() ||
        vsz / sizeof(SCompileBottomVert) > INT32_MAX / sizeof(SMatrixMapVertexBottom))
        throw std::runtime_error("Invalid map group vertices");
    int vertcnt = vsz / sizeof(SCompileBottomVert);
    for (const auto &p : m_BottomGeometry) {
        if (p.tricnt && p.minvidx + p.vertcnt > vertcnt)
            throw std::runtime_error("Invalid map group vertex index");
    }

    m_VertsSource_bottom.size = vertcnt * sizeof(SMatrixMapVertexBottom);
    m_VertsSource_bottom.verts = (SMatrixMapVertexBottom *)HAlloc(m_VertsSource_bottom.size, g_MatrixHeap);

    const double ts_inv = 1.0 / double(TEX_BOTTOM_SIZE * g_MatrixMap->m_TexUnionDim);

    for (int i = 0; i < vertcnt; ++i) {
        const auto v = rawbottom.read<SCompileBottomVert>();
        auto *mp = g_MatrixMap->PointGetTest(v.x, v.y);
        if (!mp)
            throw std::runtime_error("Invalid map group vertex");

        bool down = (mp->color & 0x80000000) != 0;

        while (!down && v.x >= 1 && v.y >= 1 && v.x < g_MatrixMap->m_Size.x && v.y < g_MatrixMap->m_Size.y) {
            SMatrixMapUnit *mu = g_MatrixMap->UnitGet(v.x, v.y);
            if (!mu->IsDown())
                break;
            if (!(mu - 1)->IsDown())
                break;
            if (!(mu - 1 - g_MatrixMap->m_Size.x)->IsDown())
                break;
            if (!(mu - g_MatrixMap->m_Size.x)->IsDown())
                break;
            down = true;
            mp->color |= 0x80000000;
            break;
        }

        m_VertsSource_bottom.verts[i].ivd.v.x = (v.x - x - (w >> 1)) * GLOBAL_SCALE;
        m_VertsSource_bottom.verts[i].ivd.v.y = (v.y - y - (h >> 1)) * GLOBAL_SCALE;
        m_VertsSource_bottom.verts[i].ivd.v.z = mp->z;  // + downz;

        if (down) {
            m_VertsSource_bottom.verts[i].ivd.v -= mp->n * 0.5f;
        }

#ifdef MATRIX_HOSTED
        // Adjacent terrain patches share one transform when drawn in world space.
        m_VertsSource_bottom.verts[i].ivd.v.x += m_Matrix._41;
        m_VertsSource_bottom.verts[i].ivd.v.y += m_Matrix._42;
#endif
        m_VertsSource_bottom.verts[i].ivd.defcol = mp->color;
#ifdef LANDSCAPE_BOTTOM_USE_NORMALES
        m_VertsSource_bottom.verts[i].ivd.n = mp->n;
#endif
        m_VertsSource_bottom.verts[i].tc[0].u = float(ts_inv * v.tx);
        m_VertsSource_bottom.verts[i].tc[0].v = float(ts_inv * v.ty);
        m_VertsSource_bottom.verts[i].tc[1].u = macrotexturestep * v.x;
        m_VertsSource_bottom.verts[i].tc[1].v = macrotexturestep * v.y;

        if (mp->z < m_minz)
            m_minz = mp->z;
        if (mp->z > m_maxz)
            m_maxz = mp->z;
    }

    m_maxz_obj = m_maxz;
    m_maxz_obj_robots = m_maxz;

    m_BigIB_bottom->AddSource(&m_IdxsSource_bottom);
    m_BigVB_bottom->AddSource(&m_VertsSource_bottom);

    if (m_minz < 0) {
        SETFLAG(m_Flags, GRPFLAG_HASWATER);
    }
}

void CMatrixMapGroup::BuildWater(int x, int y) {
    if (HasWater()) {
        x *= MAP_GROUP_SIZE;
        y *= MAP_GROUP_SIZE;

        int w = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.x - x));
        int h = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.y - y));

        // const int shadesize = alphasize*alphasize;

        D3DLOCKED_RECT lr;

        m_WaterAlpha = CACHE_CREATE_TEXTUREMANAGED();
        // m_WaterAlpha->SetSMTexture(tex);

        if (D3D_OK != m_WaterAlpha->CreateLock(D3DFMT_A8, WATER_ALPHA_SIZE, WATER_ALPHA_SIZE, 1, lr))
            if (D3D_OK != m_WaterAlpha->CreateLock(D3DFMT_A8L8, WATER_ALPHA_SIZE, WATER_ALPHA_SIZE, 1, lr))
                if (D3D_OK != m_WaterAlpha->CreateLock(D3DFMT_A8R3G3B2, WATER_ALPHA_SIZE, WATER_ALPHA_SIZE, 1, lr))
                    m_WaterAlpha->CreateLock(D3DFMT_A8R8G8B8, WATER_ALPHA_SIZE, WATER_ALPHA_SIZE, 1, lr);

        // dword *shade = (dword *)lr.pBits;
        byte *shade = (byte *)lr.pBits;

        const int pxsz = lr.Pitch / WATER_ALPHA_SIZE;

        const float up_level = -1.0f;
        const float down_level = -20.1f;
#ifdef MATRIX_HOSTED
        CMatrixWater::Cells wet{};
        constexpr int step = WATER_ALPHA_SIZE / WATER_SIZE;
        static_assert(WATER_ALPHA_SIZE == step * WATER_SIZE);
#endif

        for (int j = 0; j < WATER_ALPHA_SIZE; ++j) {
            for (int i = 0; i < WATER_ALPHA_SIZE; ++i) {
                float wx = (float(i) + 0.5f) * ((float)MAP_GROUP_SIZE * GLOBAL_SCALE / (WATER_ALPHA_SIZE)) + p0.x;
                float wy = (float(j) + 0.5f) * ((float)MAP_GROUP_SIZE * GLOBAL_SCALE / (WATER_ALPHA_SIZE)) + p0.y;

                float wz;

                float scaledx = wx / GLOBAL_SCALE;
                float scaledy = wy / GLOBAL_SCALE;

                int ix = TruncFloat(scaledx);
                int iy = TruncFloat(scaledy);

                SMatrixMapUnit *un = g_MatrixMap->UnitGetTest(ix, iy);
                if (un != NULL && un->IsBridge()) {
                    float kx = scaledx - float(ix);
                    float ky = scaledy - float(iy);

                    SMatrixMapPoint *mp = g_MatrixMap->PointGet(ix, iy);

                    float z0 = mp->z;
                    float z1 = (mp + 1)->z;
                    float z2 = (mp + g_MatrixMap->m_Size.x + 1)->z;
                    float z3 = (mp + g_MatrixMap->m_Size.x + 2)->z;

                    wz = LERPFLOAT(ky, LERPFLOAT(kx, z0, z1), LERPFLOAT(kx, z2, z3));
                }
                else {
                    wz = g_MatrixMap->GetZ(wx, wy);
                }

                byte zz;
                if (wz < down_level)
                    zz = 255;
                else if (wz > up_level)
                    zz = 0;
                else
                    zz = BYTE(255 - int(((wz - down_level) / (up_level - down_level) * 255.0f)));

                *(shade + (j * lr.Pitch) + (i * pxsz) + (pxsz - 1)) = zz;
#ifdef MATRIX_HOSTED
                if (zz) wet[j / step] |= WORD(1u << (i / step));
#endif
            }
        }

        m_WaterAlpha->UnlockRect();
#ifdef MATRIX_HOSTED
        // A bilinear tap can reach over a cell edge. Retain the entire
        // neighboring ring around nonzero texels of this single-level mask.
        for (int j = 0; j < WATER_SIZE; ++j) {
            unsigned row = wet[j];
            if (j) row |= wet[j - 1];
            if (j + 1 < WATER_SIZE) row |= wet[j + 1];
            m_WaterCells[j] = WORD(row | (row << 1) | (row >> 1));
        }
#endif

        if (m_PreInshorewaves.empty() && !FLAG(g_MatrixMap->m_Flags, MMFLAG_DISABLEINSHORE_BUILD)) {
            CPoint posc[MAP_GROUP_SIZE * MAP_GROUP_SIZE];
            int posc_cnt = 0;

            for (int yy = 0; yy < h; ++yy) {
                for (int xx = 0; xx < w; ++xx) {
                    SMatrixMapUnit *mu = g_MatrixMap->UnitGet(x + xx, y + yy);
                    if (mu->IsInshore()) {
                        posc[posc_cnt++] = CPoint(xx, yy);
                    }
                    mu->ResetInshore();
                }
            }

            while (posc_cnt > INSHORE_PRE_COUNT) {
                posc[IRND(posc_cnt)] = posc[posc_cnt - 1];
                --posc_cnt;
            }

            m_PreInshorewaves.reserve(posc_cnt);
            while (posc_cnt-- > 0) {
                D3DXVECTOR2 pos((posc[posc_cnt].x + x) * GLOBAL_SCALE + FRND(GLOBAL_SCALE),
                                (posc[posc_cnt].y + y) * GLOBAL_SCALE + FRND(GLOBAL_SCALE));
                D3DXVECTOR2 dir;
                g_MatrixMap->CalcVectorToLandscape(pos, dir);
                m_PreInshorewaves.push_back({pos - dir * 20, dir, false});
            }
        }
        if (!m_PreInshorewaves.empty()) m_Inshorewaves.reserve(INSHOREWAVES_CNT);
    }
}

void CMatrixMapGroup::InitInshoreWaves(int n, const float *xx, const float *yy, const float *nxx, const float *nyy) {
    DTRACE();

    m_PreInshorewaves.reserve(n);
    for (int i = 0; i < n; ++i)
        m_PreInshorewaves.push_back({{xx[i], yy[i]}, {nxx[i], nyy[i]}, false});
}

void CMatrixMapGroup::BeforeDraw(void)
{
    m_RemindCore.Use(FREE_TIME_PERIOD);
    DX_Prepare();

    for (const auto &patch : m_BottomGeometry) {
        if (patch.texture >= 0)
            CBottomTextureUnion::Get(patch.texture).Prepare();
    }

    if (HasWater())
        GetWaterAlpha()->Preload();

    if (m_RenderShadowObject) {
        if (m_RenderShadowObject->m_Object) {
            m_RenderShadowObject->m_Object->RNeed(MR_ShadowProjTex | MR_Matrix | MR_Graph);
        }

        m_RenderShadowObject->Release();
        m_RenderShadowObject = NULL;
    }
}

static void DrawPatch(const SBottomGeometry &patch, int vbase, int ibase) {
    const auto draw = [&] {
        ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, vbase, patch.minvidx, patch.vertcnt,
                                               ibase + patch.idxbase, patch.tricnt));
#ifdef _DEBUG
        ++CMatrixMapGroup::m_DPCalls;
#endif
    };
    if (patch.texture < 0) {
        SetAlphaOpDisable(0);
        SetColorOpDisable(0);
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_COLORWRITEENABLE, 0));
        ASSERT_DX(g_D3DD->SetTexture(0, NULL));
        draw();
        ASSERT_DX(g_D3DD->SetRenderState(D3DRS_COLORWRITEENABLE, 0xF));
    } else {
        const int type = g_MatrixMap->m_Macrotexture != nullptr;
        for (int pass = 0; pass < g_Render->m_TerBotPass[type]; ++pass) {
            g_Render->m_TerBotTex[type](patch.texture, pass);
            g_Render->m_TerBot[type](pass);
            draw();
        }
        g_Render->m_TerBotClear[type]();
    }
}

#ifdef MATRIX_HOSTED
void CMatrixMapGroup::DrawVisible(std::span<CMatrixMapGroup *const> groups) {
    if (groups.empty()) return;
    if (!terrain || !std::equal(terrain->groups.begin(), terrain->groups.end(), groups.begin(), groups.end())) {
        // Terrain patches are opaque and share a world transform. Reuse the
        // vertex pages and rebuild only the indices when visibility changes.
        auto next = std::make_unique<TerrainBatch>();
        next->groups.assign(groups.begin(), groups.end());
        struct Part {
            CMatrixMapGroup *group;
            const SBottomGeometry *patch;
            int page, base;
        };
        std::vector<Part> parts;
        size_t indexCount = 0;
        for (auto *group : next->groups) {
            const auto &source = group->m_VertsSource_bottom;
            for (const auto &patch : group->m_BottomGeometry) {
                if (!patch.tricnt) continue;
                parts.push_back({group, &patch, source.Page(), source.Base()});
                indexCount += size_t(patch.tricnt) * 3;
            }
        }
        if (!indexCount) return;
        if (indexCount > INT32_MAX / sizeof(DWORD))
            throw std::runtime_error("Terrain index range too large");
        std::stable_sort(parts.begin(), parts.end(), [](const Part &a, const Part &b) {
            return std::tie(a.page, a.patch->texture) < std::tie(b.page, b.patch->texture);
        });
        // Pages can exceed 65535 vertices even though each source uses WORDs.
        CREATE_IB32(int(indexCount), next->indices);
        if (!IS_IB(next->indices)) {
            for (auto *group : next->groups) group->Draw();
            return;
        }
        DWORD *out;
        LOCK_IB(next->indices, &out);
        int start = 0, page = -1;
        for (const auto &part : parts) {
            const auto &p = *part.patch;
            if (next->ranges.empty() || page != part.page || next->ranges.back().patch.texture != p.texture) {
                next->ranges.push_back({part.group, {start, 0, 0, 0, p.texture}});
                page = part.page;
            }
            const auto *first = part.group->m_IdxsSource_bottom.inds + p.idxbase;
            std::transform(first, first + p.tricnt * 3, out + start,
                           [&](WORD index) { return DWORD(part.base + index); });
            next->ranges.back().patch.tricnt += p.tricnt;
            start += p.tricnt * 3;
        }
        UNLOCK_IB(next->indices);
        terrain = std::move(next);
    }
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
    ASSERT_DX(g_D3DD->SetIndices(GET_IB(terrain->indices)));
    for (const auto &range : terrain->ranges) {
        if (range.group->m_VertsSource_bottom.Select(m_BigVB_bottom) >= 0)
            DrawPatch(range.patch, 0, 0);
    }
}
#endif

void CMatrixMapGroup::Draw(void) {
    DTRACE();

    int vbase = m_VertsSource_bottom.Select(m_BigVB_bottom);
    if (vbase < 0)
        return;
    int ibase = m_IdxsSource_bottom.Select(m_BigIB_bottom);
    if (ibase < 0)
        return;

#ifdef MATRIX_HOSTED
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
#else
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m_Matrix));
#endif

    for (const auto &patch : m_BottomGeometry)
        if (patch.tricnt) DrawPatch(patch, vbase, ibase);
}

#if (defined _DEBUG) && !(defined _RELDEBUG)
void CMatrixMapGroup::DrawBBox(void) {
    CHelper::Create(1, 0)->BoundBox(D3DXVECTOR3(p0.x, p0.y, m_minz), D3DXVECTOR3(p1.x, p1.y, m_maxz_obj_robots));
}

#endif
//////// objects

template<class Position>
static CMatrixMapStatic *FindInRange(const CMatrixMapGroup &group, DWORD mask, const Position &pos, float maxdist,
                                     float scale_radius, int &i) {
    const bool scenery = (mask & TRACE_OBJECT) != 0;
    for (int j = group.NextObjectSlot(i, scenery); j < group.ObjectsCnt(); j = group.NextObjectSlot(j + 1, scenery)) {
        auto *object = group.GetObject(j);
        if (!object->FitToMask(mask)) continue;
        const auto &p = object->GetGeoCenter();
        float length;
        if constexpr (std::is_same_v<Position, D3DXVECTOR2>) {
            const auto delta = D3DXVECTOR2(p.x, p.y) - pos;
            length = D3DXVec2Length(&delta);
        } else {
            const auto delta = p - pos;
            length = D3DXVec3Length(&delta);
        }
        // Keep the original rounding at the collision boundary.
        if (length - object->GetRadius() * scale_radius < maxdist) {
            i = j + 1;
            return object;
        }
    }
    return nullptr;
}

CMatrixMapStatic *CMatrixMapGroup::FindObjectAny(DWORD mask, const D3DXVECTOR2 &pos, float maxdist, float scale_radius,
                                                 int &i) {
    return FindInRange(*this, mask, pos, maxdist, scale_radius, i);
}

CMatrixMapStatic *CMatrixMapGroup::FindObjectAny(DWORD mask, const D3DXVECTOR3 &pos, float maxdist, float scale_radius,
                                                 int &i) {
    return FindInRange(*this, mask, pos, maxdist, scale_radius, i);
}

void CMatrixMapGroup::SortObjects(const D3DXMATRIX &sort) {
    DTRACE();
    for (auto *object : m_Objects) object->Sort(sort);
}

void CMatrixMapGroup::PauseTakt([[maybe_unused]] int step)
{
    auto tmp = g_MatrixMap->m_Camera.GetFrustumCenter() -
                               D3DXVECTOR3(0.5f * (p0.x + p1.x), 0.5f * (p0.y + p1.y), 0.5f * (m_minz + m_maxz));
    m_CamDistSq = D3DXVec3LengthSq(&tmp);
}

void CMatrixMapGroup::GraphicTakt(int step) {
    PauseTakt(step);
    if (!HasWater() || m_PreInshorewaves.empty()) return;

    const float time = std::min(INSHORE_SPEED * float(step), 0.5f);
    for (size_t i = 0; i < m_Inshorewaves.size();) {
        auto &wave = m_Inshorewaves[i];
        wave.t += time * wave.speed;
        wave.scale = 13 + KSCALE(wave.t, 0, 0.7f) * 7;
        if (wave.t > 1.0f) {
            m_PreInshorewaves[wave.m_Index].used = false;
            wave.Release();
            wave = m_Inshorewaves.back();
            m_Inshorewaves.pop_back();
        } else {
            ++i;
        }
    }

    if (m_Inshorewaves.size() >= INSHOREWAVES_CNT) return;
    const int idx = IRND(int(m_PreInshorewaves.size()));
    auto &source = m_PreInshorewaves[idx];
    if (!source.used) {
        m_Inshorewaves.push_back(SInshorewave::Create(idx, source.pos, source.dir));
        source.used = true;
    }
}

void CMatrixMapGroup::DrawInshorewaves(void) {
    for (const auto &wave : m_Inshorewaves) wave.Draw();
}

void CMatrixMapGroup::RecalcMaxZ(void) {
    m_maxz_obj = m_maxz;
    m_maxz_obj_robots = m_maxz;
    for (int i = ObjectsCnt() - 1; i >= 0; --i) {
        auto *ms = m_Objects[i];
        if (ms->GetObjectType() == OBJECT_TYPE_FLYER)
            continue;

        D3DXVECTOR3 mins, maxs;
        ms->CalcBounds(mins, maxs);

        if (ms->IsLiveRobot()) {
            if (maxs.z > m_maxz_obj_robots)
                m_maxz_obj_robots = maxs.z;
        }
        else {
            if (maxs.z > m_maxz_obj)
                m_maxz_obj = maxs.z;
        }
    }
    if (m_maxz_obj_robots < m_maxz_obj)
        m_maxz_obj_robots = m_maxz_obj;
}

void CMatrixMapGroup::BeforeDrawSurfaces(void) {
    for (auto *surface : m_Surfaces) surface->BeforeDraw();
}

void CMatrixMapGroup::UpdateObjectSlot(int i) {
    if (i >= 64) return;
    const auto bit = std::uint64_t{1} << i;
    if (i < ObjectsCnt() && m_Objects[i]->GetObjectType() != OBJECT_TYPE_MAPOBJECT)
        m_NonScenerySlots |= bit;
    else
        m_NonScenerySlots &= ~bit;
}

void CMatrixMapGroup::AddObject(CMatrixMapStatic *obj) {
    DTRACE();
    m_Objects.push_back(obj);
    UpdateObjectSlot(ObjectsCnt() - 1);
    if (obj->IsBase()) SETFLAG(m_Flags, GRPFLAG_HASBASE);
}

void CMatrixMapGroup::SubObject(CMatrixMapStatic *obj) {
    DTRACE();
    auto it = std::find(m_Objects.begin(), m_Objects.end(), obj);
    if (it == m_Objects.end()) ERROR_S(L"Object not found in the group");
#ifdef _DEBUG
    if (std::find(it + 1, m_Objects.end(), obj) != m_Objects.end())
        ERROR_S(L"Object belongs to the group more than once");
#endif
    const int slot = int(it - m_Objects.begin());
    *it = m_Objects.back();
    m_Objects.pop_back();
    UpdateObjectSlot(slot);
    if (slot != ObjectsCnt()) UpdateObjectSlot(ObjectsCnt());
    if (obj->IsBase()) RESETFLAG(m_Flags, GRPFLAG_HASBASE);
}
