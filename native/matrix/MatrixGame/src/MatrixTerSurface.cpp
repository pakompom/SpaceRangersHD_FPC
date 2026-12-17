// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <algorithm>
#include <type_traits>

#include "MatrixTerSurface.hpp"
#include "MatrixMap.hpp"
#include "MatrixRenderPipeline.hpp"

#include "CFile.hpp"

#include <input.hpp>

CBigIB *CTerSurface::m_BigIB;
CBigVB<CTerSurface::STerSurfVertex> *CTerSurface::m_BigVB;
CBigVB<CTerSurface::STerSurfVertexM> *CTerSurface::m_BigVBM;
std::unique_ptr<CTerSurface[]> CTerSurface::m_Surfaces;
std::vector<CTerSurface *> CTerSurface::m_SurfacesDraw;
unsigned CTerSurface::m_DrawMarker;

CTerSurface::~CTerSurface() {
    const auto release = []<class V>(CBigVB<V> *&buffer, SBigVBSource<V> &source) {
        if (!source.verts) return;
        if (buffer && buffer->DelSource(&source)) {
            CBigVB<V>::DestroyBigVB(buffer);
            buffer = nullptr;
        }
        HFree(source.verts, g_MatrixHeap);
    };
    release(m_BigVB, m_VertsSource);
    release(m_BigVBM, m_VertsSourceM);
#ifndef MATRIX_HOSTED
    if (m_BigIB && m_IdxsSource.inds) {
        if (m_BigIB->DelSource(&m_IdxsSource)) {
            CBigIB::DestroyBigIB(m_BigIB);
            m_BigIB = NULL;
        }
        HFree(m_IdxsSource.inds, g_MatrixHeap);
    }
#endif
}

void CTerSurface::AllocSurfaces(int n) {
    m_Surfaces = std::make_unique<CTerSurface[]>(n);
    m_SurfacesDraw.resize(n);
    for (int i = 0; i < n; ++i)
        m_SurfacesDraw[i] = &m_Surfaces[i];
}

void CTerSurface::SortSurfaces() {
    // Layer order is map data. Visible groups only mark membership each frame.
    std::stable_sort(m_SurfacesDraw.begin(), m_SurfacesDraw.end(),
                     [](const auto *a, const auto *b) { return a->m_Index < b->m_Index; });
}

void CTerSurface::ClearSurfaces(void) {
    m_SurfacesDraw.clear();
    m_Surfaces.reset();
}

void CTerSurface::Load(int i, MapReader raw, bool macro) {
    auto &surface = m_Surfaces[i];
    if (macro) {
        SETFLAG(surface.m_Flags, SURFF_MACRO);
        surface.LoadGeometry(raw, surface.m_VertsSourceM, m_BigVBM);
    } else {
        surface.LoadGeometry(raw, surface.m_VertsSource, m_BigVB);
    }
}

template<class Vertex>
void CTerSurface::LoadGeometry(MapReader &raw, SBigVBSource<Vertex> &source, CBigVB<Vertex> *&buffer) {
    constexpr bool macro = std::is_same_v<Vertex, STerSurfVertexM>;
    const auto texture = g_MatrixMap->IdsGet(raw.read<int>());
    m_Index = raw.read<int>();
    m_Color = raw.read<DWORD>();
    if (m_Color == 0xFFFFFFFF)
        SETFLAG(m_Flags, SURFF_WHITE);

    std::wstring name = texture.GetStrPar(0, L"?");
    m_Tex = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, name.c_str());
    const int params = texture.GetCountPar(L"?");
    for (int i = 1; i < params; ++i) {
        const auto param = texture.GetStrPar(i, L"?");
        const auto key = param.GetStrPar(0, L"=");
        const auto value = param.GetStrPar(1, L"=");
        if (g_Config.m_LandTexturesGloss && PAR_TOP_TEX_GLOSS == key && !value.empty()) {
            std::wstring gloss;
            CacheReplaceFileNameAndExt(gloss, name.c_str(), value.c_str());
            if (CFile::FileExist(name, gloss.c_str(), L"png~dds")) {
                m_TexGloss = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, gloss.c_str());
                SETFLAG(m_Flags, SURFF_GLOSS);
            }
        }
    }

    const auto count = raw.read<DWORD>();
    const auto indexBytes = raw.read<DWORD>();
    const auto groups = raw.read<DWORD>();
    const float dx = raw.read<float>(), dy = raw.read<float>();
#ifndef MATRIX_HOSTED
    m_DispX = dx;
    m_DispY = dy;
#endif
    // Normals are derived from terrain heights. Macro surfaces carry a second UV pair.
    constexpr auto vertexBytes = macro ? 32u : 24u;
    if (count > INT32_MAX / sizeof(Vertex) || indexBytes > INT32_MAX || indexBytes % sizeof(WORD) ||
        std::uint64_t(count) * vertexBytes + indexBytes + std::uint64_t(groups) * sizeof(DWORD) > raw.remaining())
        throw std::runtime_error("Invalid surface geometry");

    if (!buffer)
        buffer = CBigVB<Vertex>::NewBigVB(g_MatrixHeap);
    source.size = sizeof(Vertex) * count;
    source.verts = static_cast<Vertex *>(HAlloc(source.size, g_MatrixHeap));
    for (DWORD i = 0; i < count; ++i) {
        auto &v = source.verts[i];
        v.p = raw.read<D3DXVECTOR3>();
        const D3DXVECTOR3 world(v.p.x + dx, v.p.y + dy, v.p.z);
        if (i == 0) m_BoundsMin = m_BoundsMax = world;
        else AddSphereToBox(m_BoundsMin, m_BoundsMax, world, 0);
        g_MatrixMap->GetNormal(&v.n, v.p.x, v.p.y);
#ifdef MATRIX_HOSTED
        v.p = world;
#endif
        v.color = raw.read<DWORD>();
        v.tu = raw.read<float>();
        v.tv = raw.read<float>();
        if constexpr (macro) {
            v.tum = raw.read<float>();
            v.tvm = raw.read<float>();
        }
        if (v.tv < 0 || v.tv > 1)
            SETFLAG(m_Flags, SURFF_WRAPY);
    }
    buffer->AddSource(&source);

#ifdef MATRIX_HOSTED
    // Each source fits in 16 bits, but a page may not. Keep surfaces crossing
    // a window boundary self-contained and reserve 0xffff for primitive restart.
    m_Page = source.Page();
    int offset = source.Base() % UINT16_MAX;
    if (offset + count > UINT16_MAX) offset = 0;
    m_Base = source.Base() - offset;
    const auto length = indexBytes / sizeof(WORD);
    m_Triangles.reserve(length);
    WORD a = 0, b = 0;
    for (size_t i = 0; i < length; ++i) {
        const WORD index = raw.read<WORD>();
        if (index >= count)
            throw std::runtime_error("Invalid surface vertex index");
        const WORD c = WORD(index + offset);
        // Strips are joined by repeated indices. Drop those triangles but
        // still alternate winding for every step through the source strip.
        if (i >= 2 && a != b && b != c && c != a)
            m_Triangles.insert(m_Triangles.end(), {i & 1 ? b : a, i & 1 ? a : b, c});
        a = b;
        b = c;
    }
#else
    m_IdxsSource.size = indexBytes;
    m_IdxsSource.inds = static_cast<WORD *>(HAlloc(indexBytes, g_MatrixHeap));
    std::memcpy(m_IdxsSource.inds, raw.take(indexBytes), indexBytes);
    if (!m_BigIB)
        m_BigIB = CBigIB::NewBigIB(g_MatrixHeap);
    m_BigIB->AddSource(&m_IdxsSource);
#endif

    for (DWORD i = 0; i < groups; ++i)
        g_MatrixMap->RequireGroup(raw.read<int>())->AddSurface(this);
}

void CTerSurface::BeforeDraw(void) {
    if (m_DrawFrameMarker == m_DrawMarker)
        return;
    m_DrawFrameMarker = m_DrawMarker;
#ifndef MATRIX_HOSTED
    if (FLAG(m_Flags, SURFF_MACRO))
        m_VertsSourceM.Prepare(m_BigVBM);
    else
        m_VertsSource.Prepare(m_BigVB);
    m_IdxsSource.Prepare(m_BigIB);
#endif
    m_Tex->Preload();
    if (m_TexGloss)
        m_TexGloss->Preload();
}

#ifdef MATRIX_HOSTED
namespace {
// A cell stores the last batch which may have written any of its pixels.
// A decal can join an earlier batch only if all intervening draws miss it.
struct SurfaceGrid {
    static constexpr int Width = 64, Height = 32;
    int last[Height][Width]{};
    D3DXMATRIX projection;

    struct Rect { int left, top, right, bottom; };

    Rect project(const D3DXVECTOR3 &lo, const D3DXVECTOR3 &hi) const {
        const auto center = (hi + lo) * 0.5f;
        const auto extent = (hi - lo) * 0.5f;
        const auto &m = projection;
        const auto radius = [&](float x, float y, float z) {
            return std::abs(x) * extent.x + std::abs(y) * extent.y + std::abs(z) * extent.z;
        };
        const auto p = Matrix::Math::transform({center.x, center.y, center.z, 1}, m);
        const float rw = radius(m._14, m._24, m._34);
        if (!(p.w > rw) || !std::isfinite(p.x + p.y + p.w + rw))
            return {0, 0, Width - 1, Height - 1};
        const float nearScale = 1.f / (p.w - rw), farScale = 1.f / (p.w + rw);
        const float rx = radius(m._11, m._21, m._31), ry = radius(m._12, m._22, m._32);
        const auto cell = [&](float coordinate, bool upper, int size) {
            const float scale = (coordinate > 0) == upper ? nearScale : farScale;
            const float ndc = coordinate * scale + (upper ? 0.001f : -0.001f);
            return int(std::clamp((ndc + 1.f) * (size * 0.5f), 0.f, float(size - 1)));
        };
        return {cell(p.x - rx, false, Width), cell(p.y - ry, false, Height),
                cell(p.x + rx, true, Width), cell(p.y + ry, true, Height)};
    }
};
}
#endif

void CTerSurface::DrawAll(bool all) {
    g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE);
    g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE);

#ifdef MATRIX_HOSTED
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &g_MatrixMap->GetIdentityMatrix()));
    D3DXMATRIX view, proj;
    ASSERT_DX(g_D3DD->GetTransform(D3DTS_VIEW, &view));
    ASSERT_DX(g_D3DD->GetTransform(D3DTS_PROJECTION, &proj));
    SurfaceGrid grid;
    grid.projection = view * proj;
    struct Batch {
        CTerSurface *first, *last;
    };
    std::vector<Batch> batches;
#endif
    for (auto *s : m_SurfacesDraw) {
        if (s->m_DrawFrameMarker != m_DrawMarker)
            continue;
        if (!all && !g_MatrixMap->m_Camera.IsBoxVisible(s->m_BoundsMin, s->m_BoundsMax))
            continue;
#ifdef _DEBUG
        if (g_MatrixMap->m_VKeyDown == Input::Key::Digit0) continue;
#endif
#ifdef MATRIX_HOSTED
        if (s->m_Triangles.empty()) continue;
        const auto r = grid.project(s->m_BoundsMin, s->m_BoundsMax);
        int earliest = 0;
        for (int y = r.top; y <= r.bottom; ++y)
            for (int x = r.left; x <= r.right; ++x)
                earliest = std::max(earliest, grid.last[y][x]);
        int batch = int(batches.size());
        if (g_Render->m_TerSurfPass[s->m_Flags & SURF_FLAG_MASK] == 1) {
            // Choose the earliest safe match. A later one would push the
            // ordering constraint for every overlapping decal back with it.
            for (int j = earliest; j < batch; ++j) {
                const auto *a = batches[j].first;
                if (a->m_Tex == s->m_Tex && a->m_TexGloss == s->m_TexGloss && a->m_Flags == s->m_Flags &&
                    a->m_Color == s->m_Color && a->m_Page == s->m_Page && a->m_Base == s->m_Base) {
                    batch = j;
                    break;
                }
            }
        }
        s->m_Next = nullptr;
        if (batch == int(batches.size())) {
            batches.push_back({s, s});
        } else {
            batches[batch].last->m_Next = s;
            batches[batch].last = s;
        }
        for (int y = r.top; y <= r.bottom; ++y)
            std::fill(grid.last[y] + r.left, grid.last[y] + r.right + 1, batch);
#else
        s->Draw();
#endif
    }
#ifdef MATRIX_HOSTED
    std::vector<WORD> indices;
    for (const auto &batch : batches) {
        if (batch.first == batch.last) {
            batch.first->Draw(batch.first->m_Triangles);
            continue;
        }
        indices.clear();
        for (auto *s = batch.first; s; s = s->m_Next)
            indices.insert(indices.end(), s->m_Triangles.begin(), s->m_Triangles.end());
        batch.first->Draw(indices);
    }
#endif

    g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE);
    g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE);
    g_D3DD->SetRenderState(D3DRS_FILLMODE, D3DFILL_SOLID);
}

void CTerSurface::Draw([[maybe_unused]] std::span<const WORD> indices) {
    // Each page cache only knows about its own vertex format.
    const bool macro = FLAG(m_Flags, SURFF_MACRO);
    if (macro && m_BigVB) m_BigVB->BeforeDraw();
    if (!macro && m_BigVBM) m_BigVBM->BeforeDraw();
    const int vbase = macro ? m_VertsSourceM.Select(m_BigVBM) : m_VertsSource.Select(m_BigVB);
    if (vbase < 0) return;
    g_D3DD->SetFVF(macro ? STerSurfVertexM::FVF : STerSurfVertex::FVF);
#ifndef MATRIX_HOSTED
    const int vcnt = macro ? m_VertsSourceM.size / sizeof(STerSurfVertexM) : m_VertsSource.size / sizeof(STerSurfVertex);
    const int ibase = m_IdxsSource.Select(m_BigIB);
    if (ibase < 0) return;
    D3DMATRIX m = g_MatrixMap->GetIdentityMatrix();
    m._41 = m_DispX;
    m._42 = m_DispY;
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &m));
#endif
    g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, m_Color);
    const int type = m_Flags & SURF_FLAG_MASK;
    for (int pass = 0; pass < g_Render->m_TerSurfPass[type]; ++pass) {
        g_Render->m_TerSurfTex[type](m_Tex, m_TexGloss, pass);
        g_Render->m_TerSurf[type](pass, FLAG(m_Flags, SURFF_WRAPY));
#ifdef MATRIX_HOSTED
        ASSERT_DX(g_D3DD->DrawTransientIndices(D3DPT_TRIANGLELIST, m_Base, UINT(indices.size() / 3), indices.data()));
#else
        ASSERT_DX(g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLESTRIP, vbase, 0, vcnt, ibase,
                                               m_IdxsSource.size / sizeof(WORD) - 2));
#endif
    }
    g_Render->m_TerSurfClear[type]();
}
