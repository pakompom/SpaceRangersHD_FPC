// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "ShadowStencil.hpp"
#include <algorithm>
#include <cmath>

static SVONormal quantizeLight(const D3DXVECTOR3 &light) {
    D3DXVECTOR3 n;
    D3DXVec3Normalize(&n, &light);
    SVONormal result;
    result.s = (std::signbit(n.x) ? 1 : 0) | (std::signbit(n.y) ? 2 : 0) | (std::signbit(n.z) ? 4 : 0);
    result.x = Float2Int(std::abs(n.x) * 255);
    result.y = Float2Int(std::abs(n.y) * 255);
    result.z = Float2Int(std::abs(n.z) * 255);
    return result;
}

bool CVOShadowStencil::Frame::UpdateFacing(const SVOShadowFrame &mesh, SVONormal light, bool invert) {
    // Translation or a different floor may change ray lengths alone.
    bool changed = m_invert != invert || m_facing.size() != mesh.normals.size();
    m_invert = invert;
    if (m_light.all == light.all && !changed) return false;
    m_light = light;
    m_facing.resize(mesh.normals.size());
    const SVOShadowFrame::Normal l(light);
    for (size_t i = 0; i < mesh.normals.size(); ++i) {
        const auto &n = mesh.normals[i];
        const BYTE back = n.x * l.x + n.y * l.y + n.z * l.z < 0;
        changed |= m_facing[i] != back;
        m_facing[i] = back;
    }
    return changed;
}

void CVOShadowStencil::Build(CVectorObjectAnim &model, const D3DXMATRIX &world, const D3DXMATRIX &inverse,
                             const D3DXVECTOR3 &light, float len, bool invert) {
    DTRACE();
    auto &obj = *model.VO();
    if (obj.m_ShadowFrames.empty()) {
        // A replacement model without shadow geometry must not draw the old mesh.
        m_Frames.clear();
        m_FrameFor = -1;
        m_vo = nullptr;
        return;
    }
    const int frame = model.GetVOFrame();
    if (frame < 0 || frame >= obj.GetFramesCnt()) ERROR_E;
    if (m_vo != &obj || m_Frames.size() != obj.m_ShadowFrames.size()) {
        m_Frames.clear();
        m_Frames.resize(obj.m_ShadowFrames.size());
        m_vo = &obj;
    }
#ifndef MATRIX_HOSTED
    if (m_FrameFor != frame) m_DirtyDX = true;
#endif
    m_FrameFor = frame;
    auto &fd = m_Frames[frame];
    const auto &mesh = obj.m_ShadowFrames[frame];
    const auto *k = obj.GetFrame(frame);
    D3DXVECTOR3 vLight;
    D3DXVec3TransformNormal(&vLight, &light, &inverse);
    const auto quantized = quantizeLight(vLight);
    len += k->m_Radius * 2 + k->m_GeoCenter.z;
    D3DXVECTOR4 extent(0, 0, 0, len);
    if (m_ClipLength && len > 0) {
        D3DXVECTOR3 lo, hi;
        obj.GetBound(frame, world, lo, hi);
        const float reach = m_ClipLength(lo, hi, len);
        const D3DXVECTOR3 axis(world._13, world._23, world._33);
        const float drop = -D3DXVec3Dot(&vLight, &axis);
        if (reach < len && drop > 0) {
            // End all rays on the same conservative world-space floor. The
            // local z axis is part of the cached shape when the caster tilts.
            extent = {axis.x / drop, axis.y / drop, axis.z / drop, reach - (hi.z - world._43) / drop};
        }
    }

    const auto &last = fd.m_extent;
    if (invert == fd.m_invert && quantized.all == fd.m_light.all) {
        const D3DXVECTOR3 delta(last.x - extent.x, last.y - extent.y, last.z - extent.z);
        const float shift = last.w - extent.w + D3DXVec3Dot(&delta, &k->m_GeoCenter);
        if (std::abs(shift) + k->m_Radius * D3DXVec3Length(&delta) < 1.0f)
            return;
    }

#ifndef MATRIX_HOSTED
    m_DirtyDX = true;
#endif
    fd.m_extent = extent;
    const bool changed = fd.UpdateFacing(mesh, quantized, invert);
    auto buildIndices = [&](auto vertex) {
        fd.m_preInds.clear();
        for (const auto &edge : mesh.edges) {
            const bool flip = fd.m_facing[edge.n0];
            if (flip == fd.m_facing[edge.n1]) continue;
            const int b = vertex(edge.v0) | int(flip != invert);
            const int a = vertex(edge.v1) | int(flip != invert);
            // Original and extruded vertices are adjacent, so bit zero chooses
            // which end of each silhouette edge starts the two triangles.
            const WORD quad[] = {WORD(a), WORD(b), WORD(a ^ 1), WORD(b), WORD(b ^ 1), WORD(a ^ 1)};
            fd.m_preInds.insert(fd.m_preInds.end(), quad, quad + 6);
        }
    };
#ifdef MATRIX_HOSTED
    // Each model stores both endpoints of every ray once. Changes to the
    // light and clipping plane only require a new set of uniforms. Even a
    // changed silhouette now uploads indices alone, without a vertex remap.
    if (mesh.CanUseShadowRays()) {
        fd.m_ray = {vLight.x, vLight.y, vLight.z, len};
        if (changed) buildIndices([&](int i) { return (i - mesh.firstVertex) * 2; });
        return;
    }
#endif
    // D3D9 and meshes beyond the 16-bit vertex span extrude on the CPU.
    auto extrude = [&](const D3DXVECTOR3 &p) {
        const float t = p.x * extent.x + p.y * extent.y + p.z * extent.z + extent.w;
        return p + vLight * std::min(len, std::max(t, 0.f));
    };
    // Same silhouette. Reproject only the far end of each shadow ray.
    if (!changed) {
        for (size_t i = 0; i < fd.m_preVerts.size(); i += 2)
            fd.m_preVerts[i + 1] = extrude(fd.m_preVerts[i]);
        return;
    }
    fd.m_preVerts.clear();
    static thread_local std::vector<int> verts;
    verts.assign(mesh.vertexCount, -1);
    auto vertex = [&](int index) {
        ASSERT(index >= mesh.firstVertex && index - mesh.firstVertex < mesh.vertexCount);
        int &id = verts[index - mesh.firstVertex];
        if (id < 0) {
            if (fd.m_preVerts.size() > 65534) ERROR_E;  // Two vertices per ray, WORD indices.
            id = int(fd.m_preVerts.size());
            const auto &p = obj.m_Geometry.m_Vertices.verts[index].v;
            fd.m_preVerts.push_back(p);
            fd.m_preVerts.push_back(extrude(p));
        }
        return id;
    };

    buildIndices(vertex);
}

#ifdef MATRIX_HOSTED
void CVectorObject::BindShadowRays() {
    if (!m_ShadowRays) {
        const auto &vertices = m_Geometry.m_Vertices;
        const unsigned n = unsigned(vertices.size / sizeof(SVOVertex));
        CREATE_VB(n * 2 * sizeof(D3DXVECTOR4), D3DFVF_XYZ, m_ShadowRays);
        D3DXVECTOR4 *rays;
        LOCK_VB(m_ShadowRays, &rays);
        for (unsigned i = 0; i < n; ++i) {
            const auto &v = vertices.verts[i].v;
            rays[2 * i] = {v.x, v.y, v.z, 0};
            rays[2 * i + 1] = {v.x, v.y, v.z, 1};
        }
        UNLOCK_VB(m_ShadowRays);
    }
    g_D3DD->SetStreamSource(0, GET_VB(m_ShadowRays), 0, sizeof(D3DXVECTOR4));
}
#else
CVOShadowStencil::CVOShadowStencil() {
    LIST_ADD(this, m_First, m_Last, m_Prev, m_Next);
}

CVOShadowStencil::~CVOShadowStencil() {
    DX_Free();
    LIST_DEL(this, m_First, m_Last, m_Prev, m_Next);
}

void CVOShadowStencil::MarkAllBuffersNoNeed() {
    for (auto *s = m_First; s; s = s->m_Next) s->DX_Free();
}

void CVOShadowStencil::DX_Free() {
    if (m_VB) DESTROY_VB(m_VB);
    if (m_IB) DESTROY_IB(m_IB);
    m_DirtyDX = true;
}

void CVOShadowStencil::BeforeRender() {
    if (!m_DirtyDX || m_FrameFor < 0) return;
    const auto &fd = m_Frames[m_FrameFor];
    if (fd.m_preInds.empty()) return;

    if (!m_VB || fd.m_preVerts.size() > m_VBSize) {
        if (m_VB) DESTROY_VB(m_VB);
        m_VBSize = fd.m_preVerts.size();
        CREATE_VB_DYNAMIC(m_VBSize * sizeof(D3DXVECTOR3), D3DFVF_XYZ, m_VB);
        if (!m_VB) return;
    }
    if (!m_IB || fd.m_preInds.size() > m_IBSize) {
        if (m_IB) DESTROY_IB(m_IB);
        m_IBSize = fd.m_preInds.size();
        CREATE_IBD16(m_IBSize * sizeof(WORD), m_IB);
        if (!m_IB) return;
    }

    D3DXVECTOR3 *vertices;
    const auto vertexBytes = fd.m_preVerts.size() * sizeof(*vertices);
    LOCKP_VB_DYNAMIC(m_VB, 0, vertexBytes, &vertices);
    memcpy(vertices, fd.m_preVerts.data(), vertexBytes);
    UNLOCK_VB(m_VB);

    WORD *indices;
    const auto indexBytes = fd.m_preInds.size() * sizeof(*indices);
    LOCKPD_IB(m_IB, 0, indexBytes, &indices);
    memcpy(indices, fd.m_preInds.data(), indexBytes);
    UNLOCK_IB(m_IB);
    m_DirtyDX = false;
}
#endif

void CVOShadowStencil::Render(const D3DXMATRIX &world) {
    DTRACE();
    if (m_FrameFor < 0) return;
    const auto &fd = m_Frames[m_FrameFor];
    if (fd.m_preInds.empty()) return;
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &world));
#ifdef MATRIX_HOSTED
    const auto &mesh = m_vo->m_ShadowFrames[m_FrameFor];
    if (mesh.CanUseShadowRays()) {
        m_vo->BindShadowRays();
        g_D3DD->DrawShadowRays(mesh.firstVertex * 2, UINT(fd.m_preInds.size()), fd.m_preInds.data(),
                               fd.m_ray, fd.m_extent);
        return;
    }
    ASSERT_DX(g_D3DD->DrawIndexedPrimitiveUP(D3DPT_TRIANGLELIST, 0, UINT(fd.m_preVerts.size()),
        UINT(fd.m_preInds.size() / 3), fd.m_preInds.data(), D3DFMT_INDEX16, fd.m_preVerts.data(), sizeof(D3DXVECTOR3)));
#else
    BeforeRender();
    if (m_DirtyDX) return;
    g_D3DD->SetStreamSource(0, GET_VB(m_VB), 0, sizeof(D3DXVECTOR3));
    g_D3DD->SetIndices(GET_IB(m_IB));
    g_D3DD->DrawIndexedPrimitive(D3DPT_TRIANGLELIST, 0, 0, fd.m_preVerts.size(), 0, fd.m_preInds.size() / 3);
#endif
}
