// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixMap.hpp"

#include <algorithm>
#include <vector>

struct STempPoints {
    DWORD invisible;     // 0 - visible // 1 - invisible
    DWORD invisibleNow;  // 0 - visible // 1 - invisible
    D3DXVECTOR3 p;
};
struct STempCalcs {
    SPlane plane1;
    SPlane plane2;
    D3DXVECTOR3 p[4];
};

struct SPotEdge {
    D3DXVECTOR3 p1, p2;
    SPlane plane1;
    SPlane plane2;
};

struct SVisGroup {
    int x, y;  // group coord
    DWORD id;

    DWORD* invisible[(MAP_GROUP_SIZE + 1) * (MAP_GROUP_SIZE + 1)];
    int invisibleCount;

    D3DXVECTOR3 sourcePoints[(MAP_GROUP_SIZE + 1) * 4];
    int sourcePointsCount;

    float minz;

    D3DXVECTOR2 myPosition;

    void BuildPoints(STempPoints *points) {
        minz = 0;
        id = x + y * 65536;
        invisibleCount = 0;
        CMatrixMapGroup *group = g_MatrixMap->GetGroupByIndex(x, y);
        int xp = (x * MAP_GROUP_SIZE);
        int yp = (y * MAP_GROUP_SIZE);

        myPosition = D3DXVECTOR2(float(xp * GLOBAL_SCALE), float(yp * GLOBAL_SCALE));

        if (group != NULL) {
            minz = 100000;
            // build dest pts

            int width = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.x - xp));
            int heigth = std::min(MAP_GROUP_SIZE, (g_MatrixMap->m_Size.y - yp));

            ASSERT(width != 0 && heigth != 0);

            for (int yy = 0; yy <= heigth; ++yy) {
                for (int xx = 0; xx <= width; ++xx) {
                    int ccx = xx + xp;
                    int ccy = yy + yp;
                    STempPoints *zzp = points + ccx + ccy * (g_MatrixMap->m_Size.x + 1);
                    invisible[invisibleCount++] = &zzp->invisible;

                    SMatrixMapPoint *mapPoint = g_MatrixMap->PointGet(xx + xp, yy + yp);
                    float zz = mapPoint->z;
                    if (zz < 0)
                        zz = 0;
                    if (minz > zz)
                        minz = zz;
                }
            }
        }

        sourcePointsCount = 0;

        SMatrixMapPoint *mapPoint;
        for (int yy = 0; yy <= MAP_GROUP_SIZE; ++yy) {
            // left
            sourcePoints[sourcePointsCount].x = xp * GLOBAL_SCALE;
            sourcePoints[sourcePointsCount].y = (yy + yp) * GLOBAL_SCALE;

            mapPoint = g_MatrixMap->PointGetTest(xp, yy + yp);
            if (mapPoint) {
                sourcePoints[sourcePointsCount].z = mapPoint->z >= 0 ? mapPoint->z : 0;
            }
            else
                sourcePoints[sourcePointsCount].z = 0;
            ++sourcePointsCount;

            // right
            sourcePoints[sourcePointsCount].x = (xp + MAP_GROUP_SIZE) * GLOBAL_SCALE;
            sourcePoints[sourcePointsCount].y = (yy + yp) * GLOBAL_SCALE;

            mapPoint = g_MatrixMap->PointGetTest((xp + MAP_GROUP_SIZE), yy + yp);
            if (mapPoint) {
                sourcePoints[sourcePointsCount].z = mapPoint->z >= 0 ? mapPoint->z : 0;
            }
            else
                sourcePoints[sourcePointsCount].z = 0;
            ++sourcePointsCount;
        }
        for (int xx = 1; xx < MAP_GROUP_SIZE; ++xx) {
            // up
            sourcePoints[sourcePointsCount].x = (xx + xp) * GLOBAL_SCALE;
            sourcePoints[sourcePointsCount].y = yp * GLOBAL_SCALE;
            mapPoint = g_MatrixMap->PointGetTest((xx + xp), yp);
            if (mapPoint) {
                sourcePoints[sourcePointsCount].z = mapPoint->z >= 0 ? mapPoint->z : 0;
            }
            else
                sourcePoints[sourcePointsCount].z = 0;
            ++sourcePointsCount;

            // down
            sourcePoints[sourcePointsCount].x = (xx + xp) * GLOBAL_SCALE;
            sourcePoints[sourcePointsCount].y = (yp + MAP_GROUP_SIZE) * GLOBAL_SCALE;
            mapPoint = g_MatrixMap->PointGetTest((xx + xp), (yp + MAP_GROUP_SIZE));
            if (mapPoint) {
                sourcePoints[sourcePointsCount].z = mapPoint->z >= 0 ? mapPoint->z : 0;
            }
            else
                sourcePoints[sourcePointsCount].z = 0;
            ++sourcePointsCount;
        }
    }

    void BuildShadowFor(const D3DXVECTOR3 &pointsFrom, int pointsCount, STempPoints *points, const std::vector<SPotEdge>& pe)
    {
        for (int i = 0; i < pointsCount; ++i)
            points[i].invisibleNow = 0;

        SPlane vPlane;

        for (auto& edge : pe)
        {
            bool os1 = edge.plane1.IsOnSide(pointsFrom);
            bool os2 = edge.plane2.IsOnSide(pointsFrom);
            if (!(os1 ^ os2))
                continue;

#ifdef _DEBUG
            CHelper::Create(10000, 888)->Cone(edge.p1, edge.p2, 2, 2, 0xFF00FF00, 0xFF00FF00, 3);
#endif

            D3DXVECTOR2 p20(edge.p1.x, edge.p1.y);
            D3DXVECTOR2 p21(edge.p2.x, edge.p2.y);
            bool ppcam = PointLineCatch(p20, p21, D3DXVECTOR2(pointsFrom.x, pointsFrom.y));

            if (ppcam) {
                SPlane::BuildFromPoints(vPlane, pointsFrom, edge.p1, edge.p2);
            }
            else {
                SPlane::BuildFromPoints(vPlane, pointsFrom, edge.p2, edge.p1);
            }

            STempPoints *tempPoints = points;

            for (int i = 0; i < pointsCount; ++i, ++tempPoints) {
                if (!tempPoints->invisible)
                    continue;  // не нужно проверять видимые части
                if (tempPoints->invisibleNow)
                    continue;  // уже пометили как невидимую

                bool vv = PointLineCatch(p20, p21, D3DXVECTOR2(tempPoints->p.x, tempPoints->p.y));
                if (vv == ppcam)
                    continue;

                if (!(((!ppcam) ^ PointLineCatch(D3DXVECTOR2(pointsFrom.x, pointsFrom.y), p20,
                                                 D3DXVECTOR2(tempPoints->p.x, tempPoints->p.y))) &&
                      ((!ppcam) ^ PointLineCatch(p21, D3DXVECTOR2(pointsFrom.x, pointsFrom.y),
                                                 D3DXVECTOR2(tempPoints->p.x, tempPoints->p.y)))))
                    continue;

                if (!vPlane.IsOnSide(tempPoints->p)) {
                    tempPoints->invisibleNow = 1;
                }
            }
        }

        STempPoints *tempPoints = points;

        // реально не видно, бля
        for (int i = 0; i < pointsCount; ++i, ++tempPoints) {
            tempPoints->invisible = tempPoints->invisible & tempPoints->invisibleNow;
        }
    }

    void CalcVis(
        [[maybe_unused]] SVisGroup *visibilityGroup,
        [[maybe_unused]] int groupCount,
        int pointsCount,
        STempPoints *points,
        [[maybe_unused]] STempCalcs *calcs,
        const std::vector<SPotEdge>& pe)
    {
        float z0 = minz + GLOBAL_SCALE + 1;

        // TEMP:
        z0 = g_MatrixMap->m_Camera.GetFrustumCenter().z;

        // building shadow...
        // set full shadow
        for (int i = 0; i < pointsCount; ++i)
            points[i].invisible = 1;

        for (int i = 0; i < sourcePointsCount; ++i) {
            if (z0 >= sourcePoints[i].z) {
                BuildShadowFor(D3DXVECTOR3(sourcePoints[i].x, sourcePoints[i].y, z0), pointsCount, points, pe);
            }
        }

#ifdef _DEBUG
        for (int i = 0; i < pointsCount; ++i) {
            if (points[i].invisible) {
                CHelper::Create(1000, 888)->Sphere(points[i].p, 2, 3, 0xFF00FF00);
            }
        }
#endif
    }
};

void CMatrixMap::CalcVis(void) {
    DTRACE();

#ifdef _DEBUG
    CHelper::DestroyByGroup(888);
#endif

    std::vector<SPotEdge> pe;

    int pointsCount = (g_MatrixMap->m_Size.y + 1) * (g_MatrixMap->m_Size.x + 1);

    STempPoints *aps = (STempPoints *)HAlloc(pointsCount * sizeof(STempPoints), g_MatrixHeap);
    STempCalcs *bla =
            (STempCalcs *)HAlloc(g_MatrixMap->m_Size.y * g_MatrixMap->m_Size.x * sizeof(STempCalcs), g_MatrixHeap);

    STempCalcs *calcs = bla;
    STempPoints *points = aps;

    for (int j = 0; j <= g_MatrixMap->m_Size.y; ++j) {
        for (int i = 0; i <= g_MatrixMap->m_Size.x; ++i, ++points) {
            points->p.x = i * GLOBAL_SCALE;
            points->p.y = j * GLOBAL_SCALE;
            points->p.z = g_MatrixMap->PointGet(i, j)->z_land;
        }
    }

    for (int j = 0; j < g_MatrixMap->m_Size.y; ++j) {
        for (int i = 0; i < g_MatrixMap->m_Size.x; ++i, ++calcs) {
            SMatrixMapUnit *unit = g_MatrixMap->UnitGet(i, j);
            if (!unit->IsLand())
                continue;
            SMatrixMapPoint *point = g_MatrixMap->PointGet(i, j);

            D3DXVECTOR3 p[4];

            p[0].x = i * GLOBAL_SCALE;
            p[0].y = (j + 1) * GLOBAL_SCALE;
            p[0].z = (point + g_MatrixMap->m_Size.x + 1)->z_land;
            if (p[0].z < 0)
                p[0].z = 0;

            p[1].x = i * GLOBAL_SCALE;
            p[1].y = j * GLOBAL_SCALE;
            p[1].z = point->z_land;
            if (p[1].z < 0)
                p[1].z = 0;

            p[2].x = (i + 1) * GLOBAL_SCALE;
            p[2].y = (j + 1) * GLOBAL_SCALE;
            p[2].z = (point + g_MatrixMap->m_Size.x + 2)->z_land;
            if (p[2].z < 0)
                p[2].z = 0;

            p[3].x = (i + 1) * GLOBAL_SCALE;
            p[3].y = j * GLOBAL_SCALE;
            p[3].z = (point + 1)->z_land;
            if (p[3].z < 0)
                p[3].z = 0;

            memcpy(calcs->p, p, sizeof(p));

            SPlane::BuildFromPoints(calcs->plane1, p[0], p[1], p[2]);  // 012
            SPlane::BuildFromPoints(calcs->plane2, p[1], p[3], p[2]);  // 132
        }
    }

    // calc potential edges
    {
        calcs = bla;

        SPotEdge edge;

        for (int j = 0; j < g_MatrixMap->m_Size.y; ++j) {
            for (int i = 0; i < g_MatrixMap->m_Size.x; ++i, ++calcs) {
                if (!calcs->plane1.IsOnSide(calcs->p[3])) {
                    edge.p1 = calcs->p[1];
                    edge.p2 = calcs->p[2];
                    edge.plane1 = calcs->plane1;
                    edge.plane2 = calcs->plane2;

                    if (edge.plane1.norm != edge.plane2.norm) {
                        pe.push_back(edge);
                    }
                }

                if (j < (g_MatrixMap->m_Size.y - 1)) {
                    if (!calcs->plane1.IsOnSide((calcs + g_MatrixMap->m_Size.x)->p[2])) {
                        edge.p1 = calcs->p[0];
                        edge.p2 = calcs->p[2];

                        edge.plane1 = calcs->plane1;
                        edge.plane2 = (calcs + g_MatrixMap->m_Size.x)->plane2;

                        if (edge.plane1.norm != edge.plane2.norm) {
                            pe.push_back(edge);
                        }
                    }
                }

                if (i < (g_MatrixMap->m_Size.x - 1)) {
                    if (!calcs->plane2.IsOnSide((calcs + 1)->p[2])) {
                        edge.p1 = calcs->p[2];
                        edge.p2 = calcs->p[3];

                        edge.plane1 = calcs->plane2;
                        edge.plane2 = (calcs + 1)->plane1;

                        if (edge.plane1.norm != edge.plane2.norm) {
                            pe.push_back(edge);
                        }
                    }
                }
            }
        }
    }

    int groupCount = m_GroupSize.x * m_GroupSize.y;
    SVisGroup *visibilityGroup = (SVisGroup *)HAllocClear(sizeof(SVisGroup) * groupCount, g_MatrixHeap);

    ClearGroupVis();
    m_GroupVis = (SGroupVisibility *)HAllocClear(sizeof(SGroupVisibility) * groupCount, g_MatrixHeap);

    for (int i = 0; i < m_GroupSize.x; ++i) {
        for (int j = 0; j < m_GroupSize.y; ++j) {
            SVisGroup *cvg = visibilityGroup + i + j * m_GroupSize.x;
            cvg->x = i;
            cvg->y = j;
            cvg->BuildPoints(aps);
        }
    }

    g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE));

    g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, FALSE);
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZENABLE, D3DZB_FALSE));

    g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSU, D3DTADDRESS_CLAMP);
    g_D3DD->SetSamplerState(0, D3DSAMP_ADDRESSV, D3DTADDRESS_CLAMP);

    SetColorOpSelect(0, D3DTA_TFACTOR);
    SetAlphaOpDisable(0);
    SetColorOpDisable(1);

    g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR, 0xFF003000);

    SVert_V4 v[4];
    v[0].p = D3DXVECTOR4(0, float(g_ScreenY), 0, 1);
    v[1].p = D3DXVECTOR4(0, 0, 0, 1);
    v[2].p = D3DXVECTOR4(0, float(g_ScreenY), 0, 1);
    v[3].p = D3DXVECTOR4(0, 0, 0, 1);

    // TEMP:
    int gx = TruncFloat(g_MatrixMap->m_Camera.GetFrustumCenter().x / MAP_GROUP_SIZE / GLOBAL_SCALE);
    int gy = TruncFloat(g_MatrixMap->m_Camera.GetFrustumCenter().y / MAP_GROUP_SIZE / GLOBAL_SCALE);
    visibilityGroup[gx + gy * g_MatrixMap->m_GroupSize.x].CalcVis(visibilityGroup, groupCount, pointsCount, aps, bla, pe);

    HFree(visibilityGroup, g_MatrixHeap);

    CStorage stor(g_MatrixHeap);
    stor.Load(MapName().c_str());

    stor.DelRecord(DATA_GROUPS_VIS);

    CStorageRecord storageRecord(std::wstring{DATA_GROUPS_VIS}, g_MatrixHeap);
    storageRecord.AddItem(CStorageRecordItem(std::wstring{DATA_GROUPS_VIS_LEVELS}, ST_INT32));
    storageRecord.AddItem(CStorageRecordItem(std::wstring{DATA_GROUPS_VIS_GROUPS}, ST_INT32));
    storageRecord.AddItem(CStorageRecordItem(std::wstring{DATA_GROUPS_VIS_ZFROM}, ST_FLOAT));
    stor.AddRecord(storageRecord);

    CDataBuf *levelsDataBuffer = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_LEVELS, ST_INT32);
    CDataBuf *groupsDataBuffer = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_GROUPS, ST_INT32);
    CDataBuf *zfromDataBuffer = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_ZFROM, ST_FLOAT);

    zfromDataBuffer->AddArray();

    for (int i = 0; i < groupCount; ++i) {
        int levelsArray = levelsDataBuffer->AddArray();
        int groupsArray = groupsDataBuffer->AddArray();

        SGroupVisibility *visibilityGroup = m_GroupVis + i;

        zfromDataBuffer->AddToArray<float>(0, visibilityGroup->z_from);

        levelsDataBuffer->AddToArray<int>(levelsArray, visibilityGroup->levels, visibilityGroup->levels_cnt);
        for (int vIndex = 0; vIndex < visibilityGroup->vis_cnt; ++vIndex) {
            for (int gIndex = 0; gIndex < groupCount; ++gIndex) {
                if (m_Group[gIndex] == visibilityGroup->vis[vIndex]) {
                    groupsDataBuffer->AddToArray<int>(groupsArray, gIndex);
                    break;
                }
            }
        }
    }

    HFree(bla, g_MatrixHeap);
    HFree(aps, g_MatrixHeap);
}

// runtime

namespace {
constexpr float GroupWidth = MAP_GROUP_SIZE * GLOBAL_SCALE;

struct ViewFootprint {
    D3DXVECTOR2 pos[4];

    bool overlaps(const D3DXVECTOR2 &lo, const D3DXVECTOR2 &hi) const {
        // The signed edge test is linear in x and y. Only the corner
        // maximizing its cross product can rescue a tile from rejection.
        for (int k = 0, prev = 3; k < 4; prev = k++) {
            const auto &a = pos[prev], &b = pos[k];
            const D3DXVECTOR2 corner(b.y > a.y ? lo.x : hi.x, b.x > a.x ? hi.y : lo.y);
            if (!PointLineCatch(a, b, corner)) return false;
        }
        return true;
    }

    bool visible(CMatrixMapGroup &group) const {
        for (const auto &p : pos)
            if (group.IsPointIn(p)) return true;
        return overlaps(group.GetPos0(), group.GetPos1()) && group.IsInFrustum();
    }
};

// DrawWater scales the animated grid in all three axes. Testing a flat
// plane drops edge tiles whose crests still cover pixels or MSAA samples.
bool waterVisible(const CMatrixCamera &camera, const D3DXVECTOR2 &lo) {
    constexpr float height = CMatrixWater::WaveAmplitude * (GroupWidth / WATER_SIZE);
    return camera.IsInFrustum({lo.x, lo.y, WATER_LEVEL - height},
                              {lo.x + GroupWidth, lo.y + GroupWidth, WATER_LEVEL + height});
}
}

void CMatrixMap::CalcMapGroupVisibility(void) {
    DTRACE();

    const auto &eye = m_Camera.GetFrustumCenter();
    const auto top = m_Camera.GetFrustumLT() + m_Camera.GetFrustumRT();
    const D3DXVECTOR2 horizontal(top.x, top.y);
    const float slope = std::abs(top.z) / D3DXVec2Length(&horizontal);
    const bool sky = top.z > 0 || slope < eye.z * INVERT(MAX_VIEW_DISTANCE);
    INITFLAG(m_Flags, MMFLAG_SKY_ON, sky);
    INITFLAG(m_Flags, MMFLAG_FOG_ON, top.z > 0 || slope < eye.z * INVERT(MAX_VIEW_DISTANCE * FOG_NEAR_K));

    // Project the four view rays onto the lowest terrain plane. Only the
    // top edge needs a distance cap when the horizon is in view.
    const auto project = [&](const D3DXVECTOR3 &ray, bool capped) {
        float distance = capped && ray.z >= -0.001 ? MAX_VIEW_DISTANCE : (m_minz - eye.z) / ray.z;
        if (capped) distance = std::min(distance, MAX_VIEW_DISTANCE);
        return D3DXVECTOR2(eye.x + ray.x * distance, eye.y + ray.y * distance);
    };
    ViewFootprint view{{project(m_Camera.GetFrustumLT(), sky), project(m_Camera.GetFrustumRT(), sky),
                        project(m_Camera.GetFrustumRB(), false), project(m_Camera.GetFrustumLB(), false)}};
    if (sky) {
        D3DXVECTOR2 extra;
        const auto edge = view.pos[1] - view.pos[0];
        D3DXVec2Normalize(&extra, &edge);
        extra *= GroupWidth;
        view.pos[0] -= extra;
        view.pos[1] += extra;

        auto projection = m_Camera.GetDir();
        projection.z = 0;
        const float length = D3DXVec3Length(&projection);
        if (length < 0.0001) {
            m_SkyHeight = -100;
        } else {
            projection *= 1.0f / length;
            projection = eye + projection * MAX_VIEW_DISTANCE;
            projection.z -= eye.z * 1.5f;
            m_SkyHeight = m_Camera.Project(projection, GetIdentityMatrix()).y;
        }
    }
    if (sky || m_Camera.GetFrustPlaneB().norm.z > 0) {
        const auto shift = D3DXVECTOR2(eye.x, eye.y) - (view.pos[2] + view.pos[3]) * 0.5f;
        view.pos[2] += shift;
        view.pos[3] += shift;
    }

    m_VisibleGroupsCount = 0;
    m_VisWater.clear();
    bool precomputed = false;
    if (m_GroupVis) {
        const int gx = TruncDouble(eye.x * (1.0 / GroupWidth));
        const int gy = TruncDouble(eye.y * (1.0 / GroupWidth));
        if (gx >= 0 && gx < m_GroupSize.x && gy >= 0 && gy < m_GroupSize.y) {
            const auto &table = m_GroupVis[gx + gy * m_GroupSize.x];
            const int level = TruncFloat((eye.z - table.z_from) / GLOBAL_SCALE);
            if (level >= 0 && level < table.levels_cnt) {
                for (int i = 0; i < table.levels[level]; ++i) {
                    auto *group = table.vis[i];
                    if (view.visible(*group)) m_VisibleGroups[m_VisibleGroupsCount++] = group;
                }
                precomputed = true;
            }
        }
    }

    auto lo = view.pos[0], hi = view.pos[0];
    for (const auto &p : view.pos) {
        lo.x = std::min(lo.x, p.x);
        lo.y = std::min(lo.y, p.y);
        hi.x = std::max(hi.x, p.x);
        hi.y = std::max(hi.y, p.y);
    }
    const int left = int(std::floor(lo.x * (1.0 / GroupWidth))) - 1;
    const int right = int(hi.x * (1.0 / GroupWidth)) + 1;
    const int bottom = int(std::floor(lo.y * (1.0 / GroupWidth))) - 1;
    const int topRow = int(hi.y * (1.0 / GroupWidth)) + 1;
    for (int y = bottom; y <= topRow; ++y) {
        for (int x = left; x <= right; ++x) {
            const bool inside = x >= 0 && x < m_GroupSize.x && y >= 0 && y < m_GroupSize.y;
            auto *group = inside ? m_Group[y * m_GroupSize.x + x] : nullptr;
            if (group) {
                if (precomputed) continue;
                if (view.visible(*group)) {
                    m_VisibleGroups[m_VisibleGroupsCount++] = group;
                } else if (x == m_GroupSize.x - 1 || y == m_GroupSize.y - 1) {
                    // Water may extend past a partial last row or column of terrain.
                    if (waterVisible(m_Camera, group->GetPos0())) m_VisWater.push_back(group->GetPos0());
                }
            } else {
                const D3DXVECTOR2 pos(x * GroupWidth, y * GroupWidth);
                if (view.overlaps(pos, {pos.x + GroupWidth, pos.y + GroupWidth}) && waterVisible(m_Camera, pos))
                    m_VisWater.push_back(pos);
            }
        }
    }
}
