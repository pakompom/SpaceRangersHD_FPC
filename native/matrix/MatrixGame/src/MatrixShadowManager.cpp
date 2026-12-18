// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>

#include "MatrixMap.hpp"
#include "MapReader.hpp"
#include "MatrixShadowManager.hpp"
#include "TerrainStrip.hpp"
#include "MatrixObject.hpp"
#ifdef MATRIX_HOSTED
#include "Image.hpp"
#include "MatrixSampleStateManager.hpp"
#endif

CMatrixShadowProj::~CMatrixShadowProj() {
    int cnt = g_MatrixMap->m_GroupSize.x * g_MatrixMap->m_GroupSize.y;
    CMatrixMapGroup **mg = g_MatrixMap->m_Group;
    for (; cnt > 0; --cnt) {
        if (*mg) {
            (*mg)->RemoveShadow(this);
        }
        ++mg;
    }
}

bool CMatrixShadowProj::ShouldDraw() {
    const auto frame = g_MatrixMap->GetCurrentFrame();
    if (m_DrawFrame == frame) return false;
    m_DrawFrame = frame;
    // Keep an untextured receiver eligible so the group requests its texture.
    return !GetTexture() || (m_VertCnt && g_MatrixMap->m_Camera.IsBoxVisible(m_BoundsMin, m_BoundsMax));
}

void CMatrixShadowProj::UpdateBounds() {
    if (!m_VertCnt) return;
    m_BoundsMin = m_BoundsMax = m_preVB.verts[0].v;
    for (int i = 1; i < m_VertCnt; ++i)
        AddSphereToBox(m_BoundsMin, m_BoundsMax, m_preVB.verts[i].v, 0);
    const D3DXVECTOR3 offset(m_DX, m_DY, 0);
    m_BoundsMin += offset;
    m_BoundsMax += offset;
}

void CMatrixShadowProj::ReadGeometry(MapReader &raw) {
    const auto minp = raw.read<CPoint>();
    m_DX = minp.x * GLOBAL_SCALE;
    m_DY = minp.y * GLOBAL_SCALE;

#ifdef MATRIX_HOSTED
    // Immutable receivers share the identity transform when batched.
    const D3DXVECTOR3 offset(m_DX, m_DY, 0);
    m_DX = m_DY = 0;
#endif

    struct Point {
        WORD x, y;
        float tu, tv;
    };
    static_assert(sizeof(Point) == 12);
    m_VertCnt = raw.read<int>();
    m_preIB.size = raw.read<int>();
    if (m_VertCnt <= 0 || m_preIB.size < 4 || m_preIB.size % sizeof(WORD) ||
        std::uint64_t(m_VertCnt) * sizeof(Point) + m_preIB.size > raw.remaining() ||
        std::uint64_t(m_VertCnt) * sizeof(SVOShadowProjVertex) + m_preIB.size > INT32_MAX)
        throw std::runtime_error("Invalid projected shadow geometry");
    m_preVB.size = m_VertCnt * sizeof(SVOShadowProjVertex);
    m_preVB.verts = (SVOShadowProjVertex *)HAlloc(m_preVB.size + m_preIB.size, m_Heap);
    for (int i = 0; i < m_VertCnt; ++i) {
        const auto point = raw.read<Point>();
        auto *mp = g_MatrixMap->PointGetTest(point.x, point.y);
        if (!mp)
            throw std::runtime_error("Invalid shadow vertex");

        m_preVB.verts[i] = {};
        m_preVB.verts[i].v.x = (point.x - minp.x) * GLOBAL_SCALE;
        m_preVB.verts[i].v.y = (point.y - minp.y) * GLOBAL_SCALE;
        m_preVB.verts[i].v.z = mp->z;

        D3DXVECTOR3 N;
        g_MatrixMap->GetNormal(&N, (point.x) * GLOBAL_SCALE, (point.y) * GLOBAL_SCALE);
        m_preVB.verts[i].v += N * 0.1f;
#ifdef MATRIX_HOSTED
        m_preVB.verts[i].v += offset;
#endif
        m_preVB.verts[i].tu = point.tu;
        m_preVB.verts[i].tv = point.tv;
    }

    UpdateBounds();
    m_preIB.inds = (WORD *)(((BYTE *)m_preVB.verts) + m_preVB.size);
    std::memcpy(m_preIB.inds, raw.take(m_preIB.size), m_preIB.size);

    m_TriCnt = m_preIB.size / sizeof(WORD) - 2;
    for (int i = 0; i < m_TriCnt + 2; ++i)
        if (m_preIB.inds[i] >= m_VertCnt)
            throw std::runtime_error("Invalid shadow vertex index");

    RegisterGeometry();
}

#ifdef MATRIX_HOSTED
void CMatrixShadowProj::BakeMasks(const std::vector<CMatrixMapStatic *> &objects) {
    // The projected shader clamps bilinear samples to the tile. Additional
    // anisotropic taps can cross that edge and need independent textures.
    if (g_Sampler.m_AFDegree > 1) return;

    // These "dynamic" masks are unique to their terrain, but a single-frame
    // prop never changes pose. The SHADOW_PROJ_STATIC path already shares
    // masks by model and animated casters need their own writable target.
    constexpr DWORD extent = 1024, tile = 128, columns = extent / tile;
    constexpr size_t capacity = columns * columns;
    struct Mask {
        CMatrixMapObject *caster;
        D3DVIEWPORT9 rect;
    };
    std::vector<Mask> masks;
    CTextureManaged *page = nullptr;
    for (auto *item : objects) {
        if (item->GetObjectType() != OBJECT_TYPE_MAPOBJECT) continue;
        auto *o = static_cast<CMatrixMapObject *>(item);
        auto *shadow = o->m_ShadowProj;
        if (!shadow || !shadow->HasStaticGeometry() || o->m_ShadowType != SHADOW_PROJ_DYNAMIC ||
            !o->m_Graph || o->m_Graph->VO()->GetFramesCnt() != 1 || o->m_Type < 0) continue;
        DWORD size = g_MatrixMap->IdsGet(o->m_Type).GetStrPar(OTP_SHADOW, L"*").GetStrPar(1, L",").GetInt();
        if (!size || size > tile) continue;

        const DWORD slot = masks.size() % capacity;
        if (slot == 0) {
            LPDIRECT3DTEXTURE9 tex;
            if (D3DXCreateTexture(g_D3DD, extent, extent, 1, D3DUSAGE_RENDERTARGET, D3DFMT_A8,
                                  D3DPOOL_DEFAULT, &tex) != D3D_OK)
                throw std::runtime_error("Cannot create projected shadow atlas");
            page = CACHE_CREATE_TEXTUREMANAGED();
            page->Set(tex);
        }
        const DWORD x = (slot % columns) * tile, y = (slot / columns) * tile;
        shadow->DestroyTexture();
        page->RefInc();
        shadow->SetTexture(page, float(size) / extent, float(x) / extent, float(y) / extent);
        o->RNoNeed(MR_ShadowProjTex);
        masks.push_back({o, {x, y, size, size, 0, 1}});
    }
    if (masks.empty()) return;

    // Set every receiver's tile before the first clip uploads its BigVB.
    // Tile viewports give each caster independent depth in one pass per page.
    for (size_t first = 0; first < masks.size(); first += capacity) {
        auto *tex = masks[first].caster->m_ShadowProj->GetTexture();
        Matrix::Render::drawToTexture(*tex->DX(), [&] {
            // Device restore can start with the HUD sampler state.
            ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSU, D3DTADDRESS_WRAP));
            ASSERT_DX(g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSV, D3DTADDRESS_WRAP));
            ASSERT_DX(g_Sampler.SetState(0, D3DSAMP_MIPFILTER, D3DTEXF_LINEAR));
            ASSERT_DX(g_D3DD->Clear(0, nullptr, D3DCLEAR_TARGET | D3DCLEAR_ZBUFFER | D3DCLEAR_STENCIL, 0, 1, 0));

            const size_t end = std::min(first + capacity, masks.size());
            for (size_t i = first; i < end; ++i) {
                auto *o = masks[i].caster;
                ASSERT_DX(g_D3DD->SetViewport(&masks[i].rect));
                o->SetupMatricesForShadowTextureCalc();
                CMatrixShadowCliper clip(o->m_ShadowProj);
                auto *core = o->GetCore(DEBUG_CALL_INFO);
                *clip.WorldMatrix() = core->m_IMatrix;
                core->Release();
                const int frame = o->m_Graph->GetVOFrame();
                CVectorObject::DrawShadowMask(1, &o->m_Graph, &frame, nullptr, &clip);
            }
        });
    }
}

void CMatrixShadowProj::DrawStencil(std::vector<CMatrixShadowProj *> &shadows) {
    // All passing fragments replace the same stencil bit. There are no
    // color or depth writes, so masks can be grouped in any order.
    if (shadows.empty()) return;
    std::sort(shadows.begin(), shadows.end(), [](auto *a, auto *b) {
        if (a->GetTexture() != b->GetTexture())
            return std::less<CBaseTexture *>{}(a->GetTexture(), b->GetTexture());
        if (a->m_preVB.Page() != b->m_preVB.Page()) return a->m_preVB.Page() < b->m_preVB.Page();
        return a->m_preVB.Base() < b->m_preVB.Base();
    });
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
    std::vector<WORD> indices;
    for (size_t i = 0; i < shadows.size();) {
        auto *first = shadows[i];
        const int base = first->m_preVB.Base();
        size_t end = i + 1;
        while (end < shadows.size()) {
            auto *next = shadows[end];
            if (next->GetTexture() != first->GetTexture() || next->m_preVB.Page() != first->m_preVB.Page() ||
                next->m_preVB.Base() - base + next->m_VertCnt > UINT16_MAX)
                break;
            ++end;
        }
        if (end == i + 1) {
            first->Render();
            ++i;
            continue;
        }
        indices.clear();
        for (; i < end; ++i) {
            auto *s = shadows[i];
            if (s->m_preVB.Prepare(m_VB)) continue;
            const int offset = s->m_preVB.Base() - base;
            for (int j = 0; j < s->m_TriCnt; ++j) {
                const auto *v = s->m_preIB.inds + j;
                if (v[0] == v[1] || v[0] == v[2] || v[1] == v[2]) continue;
                indices.push_back(WORD(offset + v[j & 1]));
                indices.push_back(WORD(offset + v[1 - (j & 1)]));
                indices.push_back(WORD(offset + v[2]));
            }
        }
        if (indices.empty() || first->m_preVB.Select(m_VB) < 0) continue;
        first->BindTexture();
        ASSERT_DX(g_D3DD->DrawTransientIndices(D3DPT_TRIANGLELIST, base, UINT(indices.size() / 3), indices.data()));
    }
}
#endif

static void ShadowProjBuildGeomInt(CVOShadowProj &sp, const SProjData &pd, const D3DXMATRIX &objma, int mapradius,
                                   bool join_to_group) {
    DTRACE();

    int msx = Float2Int(objma._41 / GLOBAL_SCALE) - mapradius;
    int msy = Float2Int(objma._42 / GLOBAL_SCALE) - mapradius;
    int mex = std::min(g_MatrixMap->m_Size.x, msx + mapradius * 2);
    int mey = std::min(g_MatrixMap->m_Size.y, msy + mapradius * 2);
    msx = std::max(0, msx);
    msy = std::max(0, msy);
    if (msx >= mex || msy >= mey) {
        sp.Prepare(0, 0, nullptr, 0, nullptr, 0);
        return;
    }

    D3DXVECTOR3 vpos((pd.vx + pd.vy) * 0.5f + pd.vpos), vx, vy, vz;

    D3DXVec3TransformCoord(&vpos, &vpos, &objma);
    D3DXVec3TransformNormal(&vx, &pd.vx, &objma);
    D3DXVec3TransformNormal(&vy, &pd.vy, &objma);
    D3DXVec3TransformNormal(&vz, &pd.vz, &objma);

    float _sx = -1.0f / D3DXVec3Length(&vx);
    float _sy = -1.0f / D3DXVec3Length(&vy);

    D3DXMATRIX mView;
    auto tmp1 = vpos - vz;
    auto tmp2 = -vy;
    D3DXMatrixLookAtLH(&mView, &tmp1, &vpos, &tmp2);

    mView._11 *= _sx;
    mView._21 *= _sx;
    mView._31 *= _sx;
    mView._41 *= _sx;
    mView._12 *= _sy;
    mView._22 *= _sy;
    mView._32 *= _sy;
    mView._42 *= _sy;

    struct Sample : TerrainSample {
        SVOShadowProjVertex vertex;
    };
    const int width = mex - msx + 1;
    const float dx = GLOBAL_SCALE * msx, dy = GLOBAL_SCALE * msy;
    std::vector<Sample> grid(width * (mey - msy + 1));
    for (int y = msy; y <= mey; ++y) {
        for (int x = msx; x <= mex; ++x) {
            auto &sample = grid[(y - msy) * width + x - msx];
            auto &v = sample.vertex;
            v.v = {GLOBAL_SCALE * (x - msx), GLOBAL_SCALE * (y - msy), g_MatrixMap->PointGet(x, y)->z + SHADOW_ALTITUDE};
            const float tx = v.v.x + dx, ty = v.v.y + dy;
            v.tu = (mView._11 * tx + mView._21 * ty + mView._31 * v.v.z + mView._41) + 0.5f;
            v.tv = (mView._12 * tx + mView._22 * ty + mView._32 * v.v.z + mView._42) + 0.5f;
            sample.outside = v.tu < 0 || v.tu >= 1 || v.tv < 0 || v.tv >= 1;
        }
    }

    auto *receiver = join_to_group ? static_cast<CMatrixShadowProj *>(&sp) : nullptr;
    CMatrixMapGroup *previous = nullptr;
    auto include = [&](int x, int y) {
        x += msx;
        y += msy;
        if (!g_MatrixMap->UnitGet(x, y)->IsLand())
            return false;
        if (receiver) {
            auto *group = g_MatrixMap->GetGroupByIndexTest(x / MAP_GROUP_SIZE, y / MAP_GROUP_SIZE);
            if (group && group != previous)
                group->AddShadow(receiver);
            previous = group;
        }
        return true;
    };
    std::vector<SVOShadowProjVertex> vertices;
    vertices.reserve(grid.size());
    auto emit = [&](const Sample &sample) { vertices.push_back(sample.vertex); };
    auto indices = BuildTerrainStrip(grid, width, emit, include);
    sp.Prepare(dx, dy, vertices.data(), int(vertices.size()), indices.data(), int(indices.size()));
    if (receiver) receiver->UpdateBounds();
}

void ShadowProjBuildGeom(CVOShadowProj &sp, CVectorObjectAnim &obj, int noframe, const D3DXMATRIX &objma,
                         const D3DXMATRIX &iobjma, D3DXVECTOR3 &light, int mapradius, bool join_to_group) {
    DTRACE();

    SProjData pd;
    D3DXVECTOR3 lv;

    D3DXVec3TransformNormal(&lv, &light, &iobjma);

    obj.CalcShadowProjMatrix(noframe, pd, lv, 6.0f);

    ShadowProjBuildGeomInt(sp, pd, objma, mapradius, join_to_group);
}

void ShadowProjBuildUnits(CVOShadowProj &shadow, int count, CVectorObjectAnim **models, const int *frames,
                          const D3DXMATRIX *local, const SObjectCore &core, DWORD request, int textureSize, bool grouped) {
    D3DXVECTOR3 light;
    D3DXVec3TransformNormal(&light, &g_MatrixMap->m_LightMain, &core.m_IMatrix);
    SProjData pd;
    CVectorObject::CalcShadowProjMatrix(count, models, frames, local, pd, light, 6.0f);
    if (request & MR_ShadowProjGeom)
        ShadowProjBuildGeomInt(shadow, pd, core.m_Matrix, int(100 / GLOBAL_SCALE), grouped);
    if ((request & MR_ShadowProjTex) && shadow.IsProjected()) {
        shadow.DestroyTexture();
        CTexture *target = CACHE_CREATE_TEXTURE();
        CVectorObject::CalcShadowTexture(count, models, frames, local, pd, textureSize, nullptr, target);
        shadow.SetTexture(target);
    }
}

void ShadowProjBuildTexture(CVOShadowProj &sp, CVectorObjectAnim &obj, const D3DXMATRIX &inverse,
                            int texsize, bool doclip, CMatrixMapObject *special) {
    DTRACE();
    CMatrixShadowCliper clip(&sp);
    CVOShadowCliper *clipper = nullptr;
    if (doclip && sp.IsProjected()) {
        auto world = g_MatrixMap->GetIdentityMatrix();
        world._41 = sp.GetDX();
        world._42 = sp.GetDY();
        *clip.WorldMatrix() = world * inverse;
        clipper = &clip;
    }

    auto *model = &obj;
    const int frame = obj.GetVOFrame();
    const bool animated = obj.VO()->GetFramesCnt() > 1;
    // Animated casters keep a writable target. Static casters share the
    // managed texture returned by the renderer.
    if (!animated) sp.DestroyTexture();
    auto *target = sp.GetTexture();
    if (animated && !target) target = CACHE_CREATE_TEXTURE();

    CTextureManaged *result;
    if (special) {
        special->SetupMatricesForShadowTextureCalc();
        result = CVectorObject::CalcShadowTextureWOMat(1, &model, &frame, nullptr, texsize, clipper, target);
    } else {
        D3DXVECTOR3 light;
        D3DXVec3TransformNormal(&light, &g_MatrixMap->m_LightMain, &inverse);
        SProjData pd;
        obj.CalcShadowProjMatrix(frame, pd, light, 6.0f);
        result = CVectorObject::CalcShadowTexture(1, &model, &frame, nullptr, pd, texsize, clipper, target);
    }
    if (!sp.GetTexture()) {
        CBaseTexture *texture = animated ? target : result;
        if (texture) texture->RefInc();
        sp.SetTexture(texture);
    }
}

void CMatrixShadowCliper::BeforeRender(void) {
    DTRACE();

    m_Shadowproj->DX_Prepare();
    CVOShadowProj::BeforeRenderAll();
}

void CMatrixShadowCliper::Render(void) {
    DTRACE();

    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m_World));
    ASSERT_DX(g_D3DD->SetTexture(0, NULL));

    m_Shadowproj->RenderMin();
}
