// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include <utils.hpp>
#include "MatrixMap.hpp"
#include "MapReader.hpp"
#include "MatrixLoadProgress.hpp"
#include "Common.hpp"
#include "MatrixObjectBuilding.hpp"
#include "MatrixTerSurface.hpp"
#include "MatrixObjectCannon.hpp"
#include "MatrixObject.hpp"
#include "MatrixRobot.hpp"
#include "MatrixFlyer.hpp"
#include "MatrixShadowManager.hpp"
#include "ShadowStencil.hpp"
#include "Interface/CConstructor.h"

#include <memory>
#include <span>
#include <algorithm>
#include <vector>
#include <set>

void CMatrixMap::PointCalcNormals(int x, int y) {
    DTRACE();

    SMatrixMapPoint *p0;  // cur
    SMatrixMapPoint *p1;  // up
    SMatrixMapPoint *p2;  // right
    SMatrixMapPoint *p3;  // down
    SMatrixMapPoint *p4;  // left

    D3DXVECTOR3 pv0(0,0,0);
    D3DXVECTOR3 pv1(0,0,0);
    D3DXVECTOR3 pv2(0,0,0);
    D3DXVECTOR3 pv3(0,0,0);
    D3DXVECTOR3 pv4(0,0,0);

    p0 = PointGetTest(x, y);
    if (p0 == NULL)
        return;

    SMatrixMapUnit *mu;

    mu = UnitGetTest(x, y - 1);
    if (mu == NULL || !mu->IsLand())
        p1 = NULL;
    else
        p1 = PointGetTest(x, y - 1);
    mu = UnitGetTest(x - 1, y);
    if (mu == NULL || !mu->IsLand())
        p4 = NULL;
    else
        p4 = PointGetTest(x - 1, y);

    mu = UnitGetTest(x, y);
    if (mu == NULL || !mu->IsLand()) {
        p2 = NULL;
        p3 = NULL;
    }
    else {
        p2 = PointGetTest(x + 1, y);
        p3 = PointGetTest(x, y + 1);
    }

    // calculate 3D vectors of landscape cells (center point is pv0)

    pv0 = D3DXVECTOR3(GLOBAL_SCALE * (x), GLOBAL_SCALE * (y), float(p0->z));
    if (p1 != NULL)
        pv1 = D3DXVECTOR3(GLOBAL_SCALE * (x)-pv0.x, GLOBAL_SCALE * (y - 1) - pv0.y, float(p1->z) - pv0.z);
    if (p2 != NULL)
        pv2 = D3DXVECTOR3(GLOBAL_SCALE * (x + 1) - pv0.x, GLOBAL_SCALE * (y)-pv0.y, float(p2->z) - pv0.z);
    if (p3 != NULL)
        pv3 = D3DXVECTOR3(GLOBAL_SCALE * (x)-pv0.x, GLOBAL_SCALE * (y + 1) - pv0.y, float(p3->z) - pv0.z);
    if (p4 != NULL)
        pv4 = D3DXVECTOR3(GLOBAL_SCALE * (x - 1) - pv0.x, GLOBAL_SCALE * (y)-pv0.y, float(p4->z) - pv0.z);

    int cnt = 0;
    D3DXVECTOR3 n(0, 0, 0), nc;
    if (p1 != NULL && p2 != NULL) {
        D3DXVec3Cross(&nc, &pv1, &pv2);
        D3DXVec3Normalize(&nc, &nc);
        n += nc;
        cnt++;
    }
    if (p2 != NULL && p3 != NULL) {
        D3DXVec3Cross(&nc, &pv2, &pv3);
        D3DXVec3Normalize(&nc, &nc);
        n += nc;
        cnt++;
    }
    if (p3 != NULL && p4 != NULL) {
        D3DXVec3Cross(&nc, &pv3, &pv4);
        D3DXVec3Normalize(&nc, &nc);
        n += nc;
        cnt++;
    }
    if (p4 != NULL && p1 != NULL) {
        D3DXVec3Cross(&nc, &pv4, &pv1);
        D3DXVec3Normalize(&nc, &nc);
        n += nc;
        cnt++;
    }

    if (cnt == 0) {
        if (p1 != NULL)
            p0->n = p1->n;
        else if (p4 != NULL)
            p0->n = p4->n;
        else
            p0->n = D3DXVECTOR3(0, 0, 1);
    }
    else {
        // p0->n=n/float(cnt);
        D3DXVec3Normalize(&p0->n, &n);
    }
}

CMatrixMapGroup *CMatrixMap::RequireGroup(int index) const {
    if (index < 0 || index >= m_GroupSize.x * m_GroupSize.y || !m_Group[index])
        throw std::runtime_error("Invalid map group reference");
    return m_Group[index];
}

static MapReader geometry(CDataBuf *column, int index) {
    return MapReader({column->GetFirst<BYTE>(index), column->GetArrayLength(index)});
}

// Map records are packed into byte columns. CDataBuf owns aligned array starts,
// but the element count of these columns is in bytes, unlike ST_INT32 etc.
template<class T>
static std::span<const T> mapRecords(CDataBuf *column, int index, size_t offset = 0) {
    static_assert(std::is_trivially_copyable_v<T> && alignof(T) <= alignof(std::max_align_t));
    if (!column || !column->GetArraysCount())
        throw std::runtime_error("Missing map records");
    const auto bytes = column->GetArrayLength(index);
    if (offset > bytes || offset % alignof(T) || (bytes - offset) % sizeof(T))
        throw std::runtime_error("Invalid map record size");
    if (bytes == offset)
        return {};
    return {reinterpret_cast<const T *>(column->GetFirst<BYTE>(index) + offset), (bytes - offset) / sizeof(T)};
}

static_assert(sizeof(SCompilePoint) == 12 && sizeof(SCompileMoveCell) == 64);
static_assert(sizeof(SCompileBottomVert) == 8 && sizeof(CRect) == 16);

static int BuildTexUnions(CStorage &stor, int lp1, int lp2) {
    CDataBuf *tuc = stor.GetBuf(DATA_TEXUINIONS, DATA_TEXUINIONS_DATA, ST_BYTE);
    if (tuc == NULL)
        return -1;
    int cnt = tuc->GetArraysCount();
    if (cnt <= 0)
        return -1;

    CDataBuf *botc = stor.GetBuf(DATA_BOTTOM, DATA_BOTTOM_DATA, ST_INT32);
    if (botc == NULL)
        return -1;
    CDataBuf *bmpc = stor.GetBuf(DATA_BITMAPS, DATA_BITMAPS_BITMAP, ST_BYTE);
    if (bmpc == NULL)
        return -1;

    CBottomTextureUnion::Init(cnt);

    CBitmap bmp;
    bmp.CreateRGB((TEX_BOTTOM_SIZE * g_MatrixMap->m_TexUnionDim), (TEX_BOTTOM_SIZE * g_MatrixMap->m_TexUnionDim));

    std::vector<std::unique_ptr<CBitmap>> srcb(g_MatrixMap->IdsGetCount());
    std::vector<std::unique_ptr<CBitmap>> inmapb(bmpc->GetArraysCount());

    int lpc = cnt * g_MatrixMap->m_TexUnionSize;
    float deltalp = float(lp2 - lp1) / float(lpc);
    float clp = float(lp1);

    for (int i = 0; i < cnt; ++i) {
        if (i == (cnt - 1)) {
            bmp.Fill(CPoint(0, 0), bmp.Size(), 0x00);
        }

        auto un = mapRecords<int>(tuc, i);
        if (un.size() != static_cast<size_t>(g_MatrixMap->m_TexUnionSize))
            throw std::runtime_error("Invalid texture union dimensions");

        int xx = 0;
        int yy = 0;
        int tsz = (TEX_BOTTOM_SIZE * g_MatrixMap->m_TexUnionDim);

        for (int k = 0; k < g_MatrixMap->m_TexUnionSize; ++k) {
            g_LoadProgress->SetCurLPPos(Float2Int(clp));
            clp += deltalp;

            if (un[k] >= 0) {
                int bc = botc->GetArrayLength(un[k]);
                int *bot = botc->GetFirst<int>(un[k]);  // get bottom texture info

                if (bc <= 0 || !(bc & 1) || *bot < 0 || *bot >= static_cast<int>(srcb.size()))
                    throw std::runtime_error("Invalid terrain texture");
                if (!srcb[*bot]) {
                    // source bitmap not yet loaded
                    srcb[*bot] = std::make_unique<CBitmap>();
                    srcb[*bot]->LoadFromPNG(g_MatrixMap->IdsGet(*bot).c_str());
                }
                bmp.Copy(CPoint(xx, yy), CPoint(TEX_BOTTOM_SIZE, TEX_BOTTOM_SIZE), *srcb[*bot], CPoint(0, 0));
                --bc;
                ++bot;
                while (bc > 0) {
                    int ids = *bot++;
                    int ibm = *bot++;
                    bc -= 2;

                    if (ibm < 0 || ibm >= static_cast<int>(inmapb.size()) || ids >= static_cast<int>(srcb.size()))
                        throw std::runtime_error("Invalid terrain mask");
                    if (!inmapb[ibm]) {
                        // source bitmap not yet loaded
                        inmapb[ibm] = std::make_unique<CBitmap>();
                        inmapb[ibm]->LoadFromPNG(bmpc->GetFirst<BYTE>(ibm), bmpc->GetArrayLength(ibm));
                    }

                    if (ids >= 0) {
                        // load source and mix with mask
                        if (srcb[ids] == NULL) {
                            // source bitmap not yet loaded
                            srcb[ids] = std::make_unique<CBitmap>();
                            srcb[ids]->LoadFromPNG(g_MatrixMap->IdsGet(ids).c_str());
                        }

                        bmp.MergeByMask(CPoint(xx, yy), CPoint(TEX_BOTTOM_SIZE, TEX_BOTTOM_SIZE), bmp, CPoint(xx, yy),
                                        *srcb[ids], CPoint(0, 0), *inmapb[ibm], CPoint(0, 0));
                    }
                    else {
                        // mix with bitmap as is
                        bmp.MergeWithAlpha(CPoint(xx, yy), CPoint(TEX_BOTTOM_SIZE, TEX_BOTTOM_SIZE), *inmapb[ibm],
                                           CPoint(0, 0));
                    }
                }
            }

            xx += TEX_BOTTOM_SIZE;
            if (xx >= tsz) {
                yy += TEX_BOTTOM_SIZE;
                xx = 0;
            }
        }
        xx = 0;
        yy = 0;
        for (int k = 0; k < g_MatrixMap->m_TexUnionSize; ++k) {
            if (un[k] < 0) {
                bool lp = (xx > 0) && un[k - 1] >= 0;
                bool tp = (yy > 0) && un[k - g_MatrixMap->m_TexUnionDim] >= 0;
                bool rp = (xx < (tsz - TEX_BOTTOM_SIZE)) && un[k + 1] >= 0;
                bool bp = (yy < (tsz - TEX_BOTTOM_SIZE)) && un[k + g_MatrixMap->m_TexUnionDim] >= 0;

                if (lp) {
                    int up = 0;
                    int down = TEX_BOTTOM_SIZE;
                    for (int u = 0; u < (TEX_BOTTOM_SIZE / 2 - 2); ++u) {
                        bmp.Copy(CPoint(xx + u, yy + up), CPoint(1, down - up), bmp, CPoint(xx - 1, yy + up));
                        if (tp)
                            ++up;
                        if (bp)
                            --down;
                    }
                }
                if (tp) {
                    int left = 0;
                    int rite = TEX_BOTTOM_SIZE;
                    for (int u = 0; u < (TEX_BOTTOM_SIZE / 2 - 2); ++u) {
                        bmp.Copy(CPoint(xx + left, yy + u), CPoint(rite - left, 1), bmp, CPoint(xx + left, yy - 1));
                        if (lp)
                            ++left;
                        if (rp)
                            --rite;
                    }
                }
                if (rp) {
                    int up = 0;
                    int down = TEX_BOTTOM_SIZE;
                    for (int u = 1; u <= (TEX_BOTTOM_SIZE / 2 - 2); ++u) {
                        bmp.Copy(CPoint(xx + TEX_BOTTOM_SIZE - u, yy + up), CPoint(1, down - up), bmp,
                                 CPoint(xx + TEX_BOTTOM_SIZE, yy + up));
                        if (tp)
                            ++up;
                        if (bp)
                            --down;
                    }
                }
                if (bp) {
                    int left = 0;
                    int rite = TEX_BOTTOM_SIZE;
                    for (int u = 1; u <= (TEX_BOTTOM_SIZE / 2 - 2); ++u) {
                        bmp.Copy(CPoint(xx + left, yy + TEX_BOTTOM_SIZE - u), CPoint(rite - left, 1), bmp,
                                 CPoint(xx + left, yy + TEX_BOTTOM_SIZE));
                        if (lp)
                            ++left;
                        if (rp)
                            --rite;
                    }
                }
            }
            xx += TEX_BOTTOM_SIZE;
            if (xx >= tsz) {
                yy += TEX_BOTTOM_SIZE;
                xx = 0;
            }
        }

        // bmp.SaveInPNG((std::wstring(L"bla_") + i + L".png").c_str());
        CBottomTextureUnion::Get(i).MakeFromBitmap(bmp);
    }

    return 0;
}

void SGroupVisibility::Release(void) {
    if (vis) {
        HFree(vis, g_MatrixHeap);
        vis = NULL;
        vis_cnt = 0;
    }
    if (levels) {
        HFree(levels, g_MatrixHeap);
        levels = NULL;
        levels_cnt = 0;
    }
}

void CMatrixMap::ClearGroupVis(void) {
    if (m_GroupVis != NULL) {
        int cnt = m_GroupSize.x * m_GroupSize.y;
        SGroupVisibility *md = m_GroupVis;
        while (cnt > 0) {
            md->Release();
            md++;
            cnt--;
        }
        HFree(m_GroupVis, g_MatrixHeap);
        m_GroupVis = NULL;
    }
}

void CMatrixMap::GroupClear(void) {
    DTRACE();

    ClearGroupVis();

    if (m_Group != NULL) {
        int cnt = m_GroupSize.x * m_GroupSize.y;
        CMatrixMapGroup **md = m_Group;
        while (cnt > 0) {
            if (*md) {
                HDelete(CMatrixMapGroup, *md, g_MatrixHeap);
            }
            md++;
            cnt--;
        }
        HFree(m_Group, g_MatrixHeap);
        HFree(m_VisibleGroups, g_MatrixHeap);

        m_Group = NULL;
    }
    m_GroupSize.x = 0;
    m_GroupSize.y = 0;
}

void CMatrixMap::GroupBuild(CStorage &stor) {
    DTRACE();
    GroupClear();

    m_GroupSize.x = TruncFloat((m_Size.x + MAP_GROUP_SIZE - 1) * INVERT(MAP_GROUP_SIZE));
    m_GroupSize.y = TruncFloat((m_Size.y + MAP_GROUP_SIZE - 1) * INVERT(MAP_GROUP_SIZE));

    int cnt = m_GroupSize.x * m_GroupSize.y;

    m_Group = (CMatrixMapGroup **)HAllocClear(cnt * sizeof(CMatrixMapGroup **), g_MatrixHeap);
    m_VisibleGroups = (CMatrixMapGroup **)HAlloc(cnt * sizeof(CMatrixMapGroup **), g_MatrixHeap);
    CMatrixMapGroup **md = m_Group;

    CDataBuf *grpc = stor.GetBuf(DATA_GROUPS, DATA_GROUPS_DATA, ST_BYTE);
    for (DWORD i = 0; grpc && i < grpc->GetArraysCount(); ++i) {
        auto group = geometry(grpc, i);
        const int x = group.read<WORD>();
        const int y = group.read<WORD>();

        int disp = (x / MAP_GROUP_SIZE) + (y / MAP_GROUP_SIZE) * m_GroupSize.x;
        if (x >= m_Size.x || y >= m_Size.y || md[disp])
            throw std::runtime_error("Invalid map group coordinates");
        md[disp] = HNew(g_MatrixHeap) CMatrixMapGroup();
        md[disp]->BuildBottom(x, y, group);
    }
}

struct SPreRobot {
    SSpecialBot sb;
    D3DXVECTOR3 pos;
    int side;
    int group;  // группа 0,1,2,3 (0-без группы)
    float angle;
};

int CMatrixMap::ReloadDynamics(CStorage &stor, CMatrixMap::EReloadStep step, void* robots)
{
    CDataBuf *propkey = stor.GetBuf(DATA_PROPERTIES, DATA_PROPERTIES_NAME, ST_WCHAR);
    CDataBuf *propval = stor.GetBuf(DATA_PROPERTIES, DATA_PROPERTIES_VALUE, ST_WCHAR);

    int ic;

    CMatrixMapStatic *ms;

    if (step == RS_SIDEAI) {
        m_MaintenancePRC = 100;
        ic = propkey->FindAsWStr(DATA_MAINTENANCETIME);
        if (ic >= 0) {
            m_MaintenancePRC = propval->GetAsParamParser(ic).GetInt();
        }
        InitMaintenanceTime();

        ic = propkey->FindAsWStr(DATA_SIDEAIINFO);
        if (ic >= 0) {
            auto sideaiinfo(propval->GetAsParamParser(ic));

            CBlockPar *bps = g_MatrixData->BlockGet(L"Side");
            int sc = bps->ParCount();

            int cnt = sideaiinfo.GetCountPar(L"|");
            for (int i = 0; i < cnt; ++i) {
                auto inf = sideaiinfo.GetStrPar(i, L"|");
                auto na = inf.GetStrPar(0, L":");
                auto da = inf.GetStrPar(1, L":");
                for (int s = 0; s < sc; ++s) {
                    if (bps->ParGet(s).GetStrPar(0, L",") == na) {
                        CMatrixSideUnit *su = g_MatrixMap->GetSideById(bps->ParGetName(s).GetInt());

                        int cd = da.GetCountPar(L"/");
                        auto data = da;
                        for (int d = 0; d < cd; d += 2) {
                            na = data.GetStrPar(d, L"/");
                            da = data.GetStrPar(d + 1, L"/");

                            if (na == L"TBB")
                                su->m_TimeNextBomb = g_MatrixMap->GetTime() + da.GetInt();
                            else if (na == L"SK")
                                su->m_StrengthMul = (float)da.GetDouble();
                            else if (na == L"DK")
                                su->m_DangerMul = (float)da.GetDouble();
                            else if (na == L"WRK")
                                su->m_WaitResMul = (float)da.GetDouble();
                            else if (na == L"BK")
                                su->m_BraveMul = (float)da.GetDouble();
                            else if (na == L"TC")
                                su->m_TeamCnt = da.GetInt();
                        }
                        break;
                    }
                }
            }
        }
        return 0;
    }

    if (step == RS_RESOURCES) {
        ic = propkey->FindAsWStr(DATA_SIDERESINFO);
        if (ic >= 0) {
            auto sideresinfo = propval->GetAsParamParser(ic);
            int cnt = sideresinfo.GetCountPar(L"|");
            for (int i = 0; i < cnt; ++i) {
                auto def = sideresinfo.GetStrPar(i, L"|");

                int id = def.GetStrPar(0, L",").GetInt();

                for (int j = 0; j < m_SideCnt; ++j) {
                    CMatrixSideUnit *su = m_Side + j;
                    if (su->m_Id == id) {
                        for (int k = 0; k < MAX_RESOURCES; ++k) {
                            su->SetResourceAmount((ERes)k, def.GetStrPar(1 + k, L",").GetInt());
                        }

                        if (def.GetCountPar(L",") > 5) {
                            su->SetResourceForceUp(def.GetStrPar(5, L",").GetInt());
                        }
                        else {
                            su->SetResourceForceUp(100);
                        }
                        break;
                    }
                }
            }
        }
        return 0;
    }

    // load mapobjects
    if (step == RS_MAPOBJECTS) {
        int ouid = 0;

        int n = 0;
        ic = propkey->FindAsWStr(DATA_SHADOWTAGCOUNT);
        if (ic >= 0)
            n = propval->GetAsParamParser(ic).GetInt();
        CMatrixMapObject::InitTextures(n);

        // load objects
        CDataBuf *c0 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_X, ST_FLOAT);
        CDataBuf *c1 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_Y, ST_FLOAT);
        CDataBuf *c2 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_ANGLE_Z, ST_FLOAT);
        CDataBuf *c2_x = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_ANGLE_X, ST_FLOAT);
        CDataBuf *c2_y = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_ANGLE_Y, ST_FLOAT);
        CDataBuf *c3 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_HEIGHT, ST_FLOAT);
        CDataBuf *c3_ = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_Z, ST_FLOAT);
        CDataBuf *c4 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_SCALE, ST_FLOAT);
        CDataBuf *c6 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_TYPE, ST_DWORD);
        CDataBuf *c7 = stor.GetBuf(DATA_OBJECTS, DATA_OBJECTS_SHADOW, ST_BYTE);

        float *xf = c0->GetFirst<float>(0);
        float *yf = c1->GetFirst<float>(0);
        float *ang = c2->GetFirst<float>(0);
        float *ang_x = c2_x ? c2_x->GetFirst<float>(0) : NULL;
        float *ang_y = c2_y ? c2_y->GetFirst<float>(0) : NULL;
        float *he = c3 ? c3->GetFirst<float>(0) : NULL;
        float *zf = c3_ ? c3_->GetFirst<float>(0) : NULL;
        float *scale = c4->GetFirst<float>(0);
        int *type = c6->GetFirst<int>(0);

        n = c0->GetArrayLength(0);
        for (int i = 0; i < n; ++i) {
            CMatrixMapObject *o;
            o = StaticAdd<CMatrixMapObject>(false);

            SObjectCore *co = o->GetCore(DEBUG_CALL_INFO);

            co->m_Matrix._41 = xf[i];
            co->m_Matrix._42 = yf[i];

            o->m_AngleZ = ang[i];
            if (ang_x) {
                o->m_AngleX = ang_x[i];
                o->m_AngleY = ang_y[i];
            }

            if (he) {
                int px = TruncFloat(xf[i] * INVERT(GLOBAL_SCALE));
                int py = TruncFloat(yf[i] * INVERT(GLOBAL_SCALE));

                int cnt = 0;
                float rv = 0;
                SMatrixMapPoint *mp = g_MatrixMap->PointGetTest(px, py);
                if (mp) {
                    cnt++;
                    rv += mp->z;
                }
                mp = g_MatrixMap->PointGetTest(px + 1, py);
                if (mp) {
                    cnt++;
                    rv += mp->z;
                }
                mp = g_MatrixMap->PointGetTest(px, py + 1);
                if (mp) {
                    cnt++;
                    rv += mp->z;
                }
                mp = g_MatrixMap->PointGetTest(px + 1, py + 1);
                if (mp) {
                    cnt++;
                    rv += mp->z;
                }

                co->m_Matrix._43 = he[i] + rv / cnt;
            }
            else {
                co->m_Matrix._43 = zf[i];
            }

            co->Release();

            o->m_Scale = scale[i];

            o->OnLoad();
            o->Init(type[i]);
            o->m_UID = ouid++;

            if (c7) {
                if (c7->GetArrayLength(i) > 0) {
                    auto shadow = geometry(c7, i);
                    auto *s = HNew(g_MatrixHeap) CMatrixShadowProj(g_MatrixHeap, o);
                    o->m_ShadowProj = s;
                    const auto groups = shadow.read<DWORD>();
                    for (DWORD g = 0; g < groups; ++g)
                        RequireGroup(shadow.read<int>())->AddShadow(s);

                    s->ReadGeometry(shadow);
                    o->m_ShCampos = shadow.read<D3DXVECTOR3>();
                    o->m_ShDim = shadow.read<D3DXVECTOR2>();
                    o->MarkSpecialShadow();
                    o->RNoNeed(MR_ShadowProjGeom);
                }
            }
        }

        return n;
    }

    if (step == RS_BUILDINGS) {
        m_GroundZBaseMiddle = 0;
        m_GroundZBaseMax = 0;

        // loading buildings
        CDataBuf *c0 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_X, ST_FLOAT);
        CDataBuf *c1 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_Y, ST_FLOAT);
        CDataBuf *c2 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_SIDE, ST_BYTE);
        CDataBuf *c3 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_KIND, ST_BYTE);
        CDataBuf *c4 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_SHADOW, ST_BYTE);
        CDataBuf *c5 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_SHADOWSIZE, ST_INT32);
        CDataBuf *c6 = stor.GetBuf(DATA_BUILDINGS, DATA_BUILDINGS_ANGLE, ST_BYTE);

        float *xf = c0->GetFirst<float>(0);
        float *yf = c1->GetFirst<float>(0);
        BYTE *side = c2->GetFirst<BYTE>(0);
        BYTE *kind = c3->GetFirst<BYTE>(0);
        BYTE *shadow = c4->GetFirst<BYTE>(0);
        int *shadowsz = c5->GetFirst<int>(0);
        BYTE *ang = c6->GetFirst<BYTE>(0);

        int n = c0->GetArrayLength(0);
        for (int i = 0; i < n; ++i) {
            if (side[i] == 255) {
                // replace geometry
                int n = (int)kind[i];

                std::wstring namet = utils::format(L"%lsb%d", OBJECT_PATH_BUILDINGS_RUINS, n);
                std::wstring namev = namet + L".vo";

                CMatrixMapObject *mo = g_MatrixMap->StaticAdd<CMatrixMapObject>(false);
                mo->InitAsBaseRuins(D3DXVECTOR2(xf[i], yf[i]), ang[i], namev, namet, true);

                if (n != 0) {
                    namev = namet + L"p.vo";
                    namet += L"?Trans";
                    CMatrixMapObject *momo = g_MatrixMap->StaticAdd<CMatrixMapObject>(false);
                    momo->InitAsBaseRuins(D3DXVECTOR2(xf[i], yf[i]), ang[i], namev, namet, false);
                }
            }
            else {
                CMatrixBuilding *b;
                b = StaticAdd<CMatrixBuilding>();

                b->m_Pos.x = xf[i];
                b->m_Pos.y = yf[i];
                b->m_Side = side[i];
                b->m_Kind = (EBuildingType)kind[i];
                b->m_ShadowType = (EShadowType)shadow[i];
                b->m_ShadowSize = shadowsz[i];
                b->m_Angle = ang[i];

                b->OnLoad();

                m_GroundZBaseMiddle += b->m_BuildZ;
                if (b->m_BuildZ > m_GroundZBaseMax)
                    m_GroundZBaseMax = b->m_BuildZ;
            }
        }

        m_GroundZBaseMiddle /= float(n);

        return n;
    }

    if (step == RS_ROBOTS) {
        // loading robots
        int n = 0;

        CDataBuf *c0 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_X, ST_FLOAT);
        if (c0) {
            CDataBuf *c1 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_Y, ST_FLOAT);
            CDataBuf *c2 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_SIDE, ST_BYTE);
            CDataBuf *c3 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_SHADOW, ST_BYTE);
            CDataBuf *c4 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_SHADOWSIZE, ST_INT32);
            CDataBuf *c5 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_GROUP, ST_INT32);
            CDataBuf *c6 = stor.GetBuf(DATA_ROBOTS, DATA_ROBOTS_UNITS, ST_WCHAR);

            float *xf = c0->GetFirst<float>(0);
            float *yf = c1->GetFirst<float>(0);
            BYTE *side = c2->GetFirst<BYTE>(0);
            BYTE *shadow = c3->GetFirst<BYTE>(0);
            int *shadowsz = c4->GetFirst<int>(0);
            int *grp = c5->GetFirst<int>(0);

            n = c0->GetArrayLength(0);

            for (int i = 0; i < n; ++i) {
                SPreRobot sb;
                memset(&sb, 0, sizeof(sb));

                auto units = c6->GetAsParamParser(i);

                int cc = units.GetCountPar(L"|");

                int wi = 0;
                for (int k = 0; k < cc; k++) {
                    auto unit(units.GetStrPar(k, L"|"));

                    ERobotUnitType type = (ERobotUnitType)unit.GetStrPar(0, L",").GetInt();
                    ERobotUnitKind kind = (ERobotUnitKind)unit.GetStrPar(1, L",").GetInt();
                    if (type == MRT_CHASSIS) {
                        sb.sb.m_Chassis.m_nKind = kind;
                        sb.sb.m_Chassis.m_nType = type;

                        sb.angle = (float)unit.GetStrPar(2, L",").GetDouble();
                    }
                    else if (type == MRT_ARMOR) {
                        sb.sb.m_Armor.m_Unit.m_nKind = kind;
                        sb.sb.m_Armor.m_Unit.m_nType = type;
                    }
                    else if (type == MRT_HEAD) {
                        sb.sb.m_Head.m_nKind = kind;
                        sb.sb.m_Head.m_nType = type;
                    }
                    else if (type == MRT_WEAPON) {
                        sb.sb.m_Weapon[wi].m_Unit.m_nType = type;
                        sb.sb.m_Weapon[wi].m_Unit.m_nKind = kind;
                        ++wi;
                    }
                }

                sb.pos = D3DXVECTOR3(xf[i], yf[i], GetZ(xf[i], yf[i]));
                sb.side = side[i];
                sb.group = grp[i];

                auto robots_vector = reinterpret_cast<std::vector<SPreRobot>*>(robots);
                robots_vector->push_back(sb);
            }
        }
        return n;
    }

    if (step == RS_CANNONS) {
        // loading cannons
        CDataBuf *c0 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_X, ST_FLOAT);
        CDataBuf *c1 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_Y, ST_FLOAT);
        CDataBuf *c2 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_SIDE, ST_BYTE);
        CDataBuf *c3 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_KIND, ST_BYTE);
        CDataBuf *c4 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_SHADOW, ST_BYTE);
        CDataBuf *c5 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_SHADOWSIZE, ST_INT32);
        CDataBuf *c6 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_ANGLE, ST_FLOAT);
        CDataBuf *c7 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_PROP, ST_INT32);
        CDataBuf *c8 = stor.GetBuf(DATA_CANNONS, DATA_CANNONS_ADDH, ST_FLOAT);

        float *xf = c0->GetFirst<float>(0);
        float *yf = c1->GetFirst<float>(0);
        BYTE *side = c2->GetFirst<BYTE>(0);
        BYTE *kind = c3->GetFirst<BYTE>(0);
        BYTE *shadow = c4->GetFirst<BYTE>(0);
        int *shadowsz = c5->GetFirst<int>(0);
        float *ang = c6->GetFirst<float>(0);
        int *pr = c7 ? c7->GetFirst<int>(0) : NULL;
        float *addh = c8 ? c8->GetFirst<float>(0) : NULL;

        int n = c0->GetArrayLength(0);
        for (int i = 0; i < n; ++i) {
            CMatrixCannon *c;
            c = StaticAdd<CMatrixCannon>();

        skip_this_cannon:

            c->m_ParentBuilding = NULL;

            c->m_Pos.x = xf[i];
            c->m_Pos.y = yf[i];
            c->SetSide(side[i]);
            c->m_Num = (EBuildingType)kind[i];
            c->m_ShadowType = (EShadowType)shadow[i];
            c->m_ShadowSize = shadowsz[i];
            c->m_Angle = ang[i];
            c->m_AddH = addh ? addh[i] : 0.0f;

            if (pr) {
                // Dab!!!
                int prop = pr[i];
                // 0 - single cannon
                // 1 - factory cannon. must present on map
                // 2 - just place for cannon

                // if(prop==0) c->SetSide(0);

                while (prop == 1 || prop == 2) {
                    // Ищем ближайший завод или базу
                    CMatrixBuilding *building = NULL;
                    CMatrixMapStatic *ms = CMatrixMapStatic::GetFirstLogic();
                    float mindist = 1e20f;
                    while (ms) {
                        if (ms->GetObjectType() == OBJECT_TYPE_BUILDING) {
                            CMatrixBuilding *cb = (CMatrixBuilding *)ms;
                            float cdist = POW2(c->m_Pos.x - cb->m_Pos.x) + POW2(c->m_Pos.y - cb->m_Pos.y);
                            if (cb->m_TurretsPlacesCnt < MAX_PLACES && cdist < mindist &&
                                cdist < POW2(MAX_DISTANCE_CANNON_BUILDING)) {
                                mindist = cdist;
                                building = cb;
                            }
                        }
                        ms = ms->GetNextLogic();
                    }
                    if (building == NULL) {
                        if (prop == 1)
                            prop = 2;
                        c->SetSide(0);
                        break;
                    }

                    c->m_ParentBuilding = building;
                    if (prop == 1)
                        building->m_TurretsHave++;
                    c->SetSide(building->m_Side);

                    building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_Coord.x =
                            Float2Int(c->m_Pos.x / GLOBAL_SCALE_MOVE);
                    building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_Coord.y =
                            Float2Int(c->m_Pos.y / GLOBAL_SCALE_MOVE);
                    building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_Angle = c->m_Angle;
                    building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_CannonType = -1;
                    if (prop == 1)
                        building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_CannonType = c->m_Num;
                    // building->m_TurretsPlaces[building->m_TurretsPlacesCnt].m_AddH=c->m_AddH;
                    building->m_TurretsPlacesCnt++;

                    break;
                }

                if (prop == 2) {
                    ++i;
                    if (i >= n) {
                        c->m_ParentBuilding = NULL;
                        StaticDelete(c);
                        break;
                    }
                    goto skip_this_cannon;
                }
            }
            else {
                int prop = 0;  // single cannon
            }

            c->OnLoad();
        }

        CMatrixMapStatic *ms = CMatrixMapStatic::GetFirstLogic();
        while (ms) {
            if (ms->GetObjectType() == OBJECT_TYPE_BUILDING) {
                CMatrixBuilding *cb = (CMatrixBuilding *)ms;
                cb->m_TurretsMax = EBuildingTurrets(std::min(static_cast<int>(cb->m_TurretsMax), cb->m_TurretsPlacesCnt));
                // if(cb->GetSide() == PLAYER_SIDE && g_MatrixMap->GetPlayerSide()->m_ActiveObject == cb){
                //    g_IFaceList->CreateDynamicTurrets(cb);
                //}
            }
            ms = ms->GetNextLogic();
        }

        return n;
    }

    if (step == RS_EFFECTS) {
        // loading effects

        CDataBuf *efx = stor.GetBuf(DATA_EFFECTS, DATA_EFFECTS_X, ST_FLOAT);
        if (efx != NULL) {
            CDataBuf *efy = stor.GetBuf(DATA_EFFECTS, DATA_EFFECTS_Y, ST_FLOAT);
            CDataBuf *efz = stor.GetBuf(DATA_EFFECTS, DATA_EFFECTS_Z, ST_FLOAT);
            CDataBuf *eft = stor.GetBuf(DATA_EFFECTS, DATA_EFFECTS_TYPE, ST_INT32);

            float *xf = efx->GetFirst<float>(0);
            float *yf = efy->GetFirst<float>(0);
            float *zf = efz->GetFirst<float>(0);
            int *ids = eft->GetFirst<int>(0);

            int cnt = efx->GetArrayLength(0);
            for (int i = 0; i < cnt; ++i) {
                AddEffectSpawner(xf[i], yf[i], zf[i], 0, g_MatrixMap->IdsGet(ids[i]));
            }
        }
        return 0;
    }

    if (step == RS_CAMPOS) {
        m_CameraAngle = 0;
        ic = propkey->FindAsWStr(DATA_CAMANGLE);
        if (ic >= 0)
            m_CameraAngle = (float)propval->GetAsParamParser(ic).GetDouble();

        m_Camera.InitStrategyAngle(m_CameraAngle);

        D3DXVECTOR2 cpp;

        ic = propkey->FindAsWStr(DATA_CAMPOSX);
        if (ic >= 0) {
            cpp.x = (float)propval->GetAsParamParser(ic).GetDouble();
            ic = propkey->FindAsWStr(DATA_CAMPOSY);
            cpp.y = (float)propval->GetAsParamParser(ic).GetDouble();

            g_MatrixMap->m_Camera.SetXYStrategy(cpp);
        }

        {
            // Camera & Select
            ms = CMatrixMapStatic::GetFirstLogic();
            for (; ms; ms = ms->GetNextLogic()) {
                if (ms->GetObjectType() == OBJECT_TYPE_BUILDING) {
                    CMatrixBuilding *bu = (CMatrixBuilding *)ms;
                    if (bu->m_Kind == BUILDING_BASE && bu->GetSide() == PLAYER_SIDE) {
                        float si = TableSin(m_CameraAngle);
                        float co = TableCos(m_CameraAngle);

                        D3DXVECTOR2 bup(bu->m_Pos.x - 100 * si, bu->m_Pos.y + 100 * co);

                        if (ic >= 0) {
                            auto tmp = bup - cpp;
                            if (D3DXVec2LengthSq(&tmp) < POW2(300)) {
                                g_MatrixMap->GetPlayerSide()->Select(BUILDING, ms);
                                break;
                            }

                            continue;
                        }

                        g_MatrixMap->GetPlayerSide()->Select(BUILDING, ms);
                        g_MatrixMap->m_Camera.SetXYStrategy(bup);

                        break;
                    }
                }
            }
        }
        g_MatrixMap->m_Camera.Takt(0);
        g_MatrixMap->m_Camera.BeforeDraw();
    }

    return 0;
}

DWORD uniq;
std::vector<SPreRobot> robots_buf;

// Terrain and bridge cells share the same diagonal and local coordinates.
static void SetCellPlanes(SMatrixMapUnit &cell, float z00, float z10, float z11, float z01) {
    if (cell.IsFlat()) {
        cell.a1 = z00;
        return;
    }
    const D3DXVECTOR3 p0(0, 0, z00), p1(GLOBAL_SCALE, 0, z10);
    const D3DXVECTOR3 p2(GLOBAL_SCALE, GLOBAL_SCALE, z11), p3(0, GLOBAL_SCALE, z01);
    const auto plane = [&](const D3DXVECTOR3 &p, const D3DXVECTOR3 &q, float &a, float &b, float &c) {
        D3DXPLANE pl;
        D3DXPlaneFromPoints(&pl, &p0, &p, &q);
        const float scale = -1.0f / pl.c;
        a = pl.a * scale;
        b = pl.b * scale;
        c = pl.d * scale;
    };
    plane(p1, p2, cell.a1, cell.b1, cell.c1);
    plane(p2, p3, cell.a2, cell.b2, cell.c2);
}

int CMatrixMap::PrepareMap(CStorage &stor, const std::wstring &mapname) {
    DTRACE();

    robots_buf.clear();

    D3DMATERIAL9 mtrl;
    ZeroMemory(&mtrl, sizeof(D3DMATERIAL9));
    mtrl.Diffuse.r = mtrl.Ambient.r = 1.0f;
    mtrl.Diffuse.g = mtrl.Ambient.g = 1.0f;
    mtrl.Diffuse.b = mtrl.Ambient.b = 1.0f;
    mtrl.Diffuse.a = mtrl.Ambient.a = 1.0f;
    mtrl.Specular.r = 0.5f;
    mtrl.Specular.g = 0.5f;
    mtrl.Specular.b = 0.5f;
    mtrl.Specular.a = 0.5f;
    g_D3DD->SetMaterial(&mtrl);
    g_D3DD->SetRenderState(D3DRS_SPECULARMATERIALSOURCE, D3DMCS_MATERIAL);

    g_LoadProgress->SetCurLP(LP_LOADINGMAP);
    g_LoadProgress->InitCurLP(100000);

    // clear section
    m_Ids.clear();

    // properties

    CDataBuf *propkey = stor.GetBuf(DATA_PROPERTIES, DATA_PROPERTIES_NAME, ST_WCHAR);
    CDataBuf *propval = stor.GetBuf(DATA_PROPERTIES, DATA_PROPERTIES_VALUE, ST_WCHAR);

    if (propkey == NULL)
        return -1;
    if (propval == NULL)
        return -1;

    int ic;

    ic = propkey->FindAsWStr(DATA_SIZEX);
    if (ic < 0)
        return -1;
    int sizex = propval->GetAsParamParser(ic).GetInt();

    ic = propkey->FindAsWStr(DATA_SIZEY);
    if (ic < 0)
        return -1;
    int sizey = propval->GetAsParamParser(ic).GetInt();

    ic = propkey->FindAsWStr(DATA_MACROTEXTURE);
    if (ic >= 0) {
        std::wstring mt;
        mt = propval->GetAsParamParser(ic);
        if (mt.empty()) {
            MacrotextureClear();
        }
        else {
            MacrotextureInit(mt);
        }
    }
    else {
        MacrotextureClear();
    }

    g_LoadProgress->SetCurLPPos(100);

    m_BiasCannons = -1.0f;
    m_BiasRobots = -1.0f;
    m_BiasBuildings = -1.0f;
    m_BiasTer = -1.0f;
    m_BiasWater = -1.0f;

    uniq = 0;
    ic = propkey->FindAsWStr(DATA_UNIQID);
    if (ic >= 0)
        uniq = propval->GetAsParamParser(ic).GetDword();

    m_TexUnionDim = 16;
    m_TexUnionSize = m_TexUnionDim * m_TexUnionDim;

    ic = propkey->FindAsWStr(std::wstring(DATA_TEXUNIONDIM));
    if (ic >= 0) {
        m_TexUnionDim = propval->GetAsParamParser(ic).GetInt();
        m_TexUnionSize = m_TexUnionDim * m_TexUnionDim;
    }

    m_WaterNormalLen = 1;
    ic = propkey->FindAsWStr(DATA_WATERNORMLEN);
    if (ic >= 0)
        m_WaterNormalLen = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_BIASTER);
    if (ic >= 0)
        m_BiasTer = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_BIASWATER);
    if (ic >= 0)
        m_BiasWater = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_BIASCANNONS);
    if (ic >= 0)
        m_BiasCannons = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_BIASROBOTS);
    if (ic >= 0)
        m_BiasRobots = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_BIASBUILDINGS);
    if (ic >= 0)
        m_BiasBuildings = (float)propval->GetAsParamParser(ic).GetDouble();

    m_Terrain2ObjectInfluence = 0;
    m_Terrain2ObjectTargetColor = 0;

    ic = propkey->FindAsWStr(DATA_INFLUENCE);
    if (ic >= 0) {
        m_Terrain2ObjectInfluence = (float)propval->GetAsParamParser(ic).GetDouble();
        if (m_Terrain2ObjectInfluence > 0) {
            m_Terrain2ObjectTargetColor = 0xFFFFFFFF;
        }
        else {
            MAKE_ABS_FLOAT(m_Terrain2ObjectInfluence);
            m_Terrain2ObjectTargetColor = 0;
        }
        if (m_Terrain2ObjectInfluence > 1.0)
            m_Terrain2ObjectInfluence = 1.0f;
    }

    ic = propkey->FindAsWStr(DATA_WATERCOLOR);
    if (ic >= 0)
        m_WaterColor = propval->GetAsParamParser(ic).GetDword();

    m_SkyColor = DEF_SKY_COLOR | 0xFF000000;
    ic = propkey->FindAsWStr(DATA_SKYCOLOR);
    if (ic >= 0)
        m_SkyColor = propval->GetAsParamParser(ic).GetDword() | 0xFF000000;

    ic = propkey->FindAsWStr(DATA_SKYNAME);
    if (ic >= 0) {
        std::wstring skyname;
        skyname = propval->GetAsWStr(ic);

        CBlockPar *skbp = g_MatrixData->BlockGet(L"Sky")->BlockGet(skyname);

        m_SkyAngle = GRAD2RAD((float)skbp->ParGet(L"Angle").GetDouble());
        m_SkyDeltaAngle = GRAD2RAD((float)skbp->ParGet(L"DeltaAngle").GetDouble());

        m_Reflection = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, skbp->ParGet(L"Reflection").c_str());

        if (g_Config.m_SkyBox != 0) {
            for (int idx = 0; idx < 4; ++idx) {
                if (idx == 0)
                    skyname = L"Fore";
                else if (idx == 1)
                    skyname = L"Back";
                else if (idx == 2)
                    skyname = L"Left";
                else if (idx == 3)
                    skyname = L"Right";
                // else if (idx == 4) skyname = L"Up";

                std::wstring texname(skbp->ParGet(skyname).GetStrPar(0, L","));

                if (g_Config.m_SkyBox == 2)
                    texname += L"_high";

                m_SkyTex[idx].tex = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, texname.c_str());
                CTextureManaged *tex = m_SkyTex[idx].tex;
                tex->MipmapOff();
                tex->Prepare();

                m_SkyTex[idx].u0 = float(skbp->ParGet(skyname).GetStrPar(1, L",").GetInt()) / float(tex->GetSizeX());
                m_SkyTex[idx].v0 = float(skbp->ParGet(skyname).GetStrPar(2, L",").GetInt()) / float(tex->GetSizeY());
                m_SkyTex[idx].u1 = float(skbp->ParGet(skyname).GetStrPar(3, L",").GetInt()) / float(tex->GetSizeX());
                m_SkyTex[idx].v1 = float(skbp->ParGet(skyname).GetStrPar(4, L",").GetInt()) / float(tex->GetSizeY());
            }
        }
    }

    ic = propkey->FindAsWStr(DATA_SKYANGLE);
    if (ic >= 0) {
        m_SkyAngle += (float)propval->GetAsParamParser(ic).GetDouble();
    }

    if (m_Reflection == NULL) {
        m_Reflection = (CTextureManaged *)g_Cache->Get(CacheClass::TextureManaged, TEXTURE_PATH_REFLECTION);
    }
    m_Reflection->Preload();

    ic = propkey->FindAsWStr(DATA_INSHOREWAVECOLOR);
    if (ic >= 0)
        m_InshorewaveColor = propval->GetAsParamParser(ic).GetDword();

    ic = propkey->FindAsWStr(DATA_AMBIENTCOLOROBJ);
    if (ic >= 0)
        m_AmbientColorObj = propval->GetAsParamParser(ic).GetDword();

    ic = propkey->FindAsWStr(DATA_AMBIENTCOLOR);
    if (ic >= 0)
        m_AmbientColor = propval->GetAsParamParser(ic).GetDword();

    ic = propkey->FindAsWStr(DATA_LIGHTMAINCOLOR);
    if (ic >= 0)
        m_LightMainColor = propval->GetAsParamParser(ic).GetDword();

    ic = propkey->FindAsWStr(DATA_LIGHTMAINCOLOROBJ);
    if (ic >= 0)
        m_LightMainColorObj = propval->GetAsParamParser(ic).GetDword();

    ic = propkey->FindAsWStr(DATA_LIGHTMAINANGLEX);
    if (ic >= 0)
        m_LightMainAngleX = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_LIGHTMAINANGLEZ);
    if (ic >= 0)
        m_LightMainAngleZ = (float)propval->GetAsParamParser(ic).GetDouble();

    ic = propkey->FindAsWStr(DATA_SHADOWCOLOR);
    if (ic >= 0)
        m_ShadowColor = propval->GetAsParamParser(ic).GetDword();

    m_WaterName = L"water_blue";
    ic = propkey->FindAsWStr(DATA_WATERNAME);
    if (ic >= 0) {
        m_WaterName = propval->GetAsParamParser(ic);
    }
    if (g_MatrixData->BlockCount(PAR_SOURCE_WATER) > 0) {
        if (g_MatrixData->BlockGet(PAR_SOURCE_WATER)->BlockCount(m_WaterName) == 0) {
            m_WaterName = g_MatrixData->BlockGet(PAR_SOURCE_WATER)->BlockGetName(0);
        }
    }

    ReloadDynamics(stor, RS_SIDEAI);
    ReloadDynamics(stor, RS_RESOURCES);

    g_LoadProgress->SetCurLPPos(200);

    D3DXMATRIX m1, m2, m3;
    D3DXMatrixRotationX(&m1, m_LightMainAngleX);
    D3DXMatrixRotationZ(&m2, m_LightMainAngleZ);
    m3 = m1 * m2;
    auto tmp = D3DXVECTOR3(0.0f, 0.0f, -1.0f);
    D3DXVec3TransformNormal(&m_LightMain, &tmp, &m3);

    const auto points = mapRecords<SCompilePoint>(stor.GetBuf(DATA_POINTS, DATA_POINTS_DATA, ST_BYTE), 0);
    const auto cells = mapRecords<SCompileMoveCell>(stor.GetBuf(DATA_MOVE, DATA_MOVE_DATA, ST_BYTE), 0);
    if (sizex <= 0 || sizey <= 0 || (std::uint64_t(sizex) + 1) * (std::uint64_t(sizey) + 1) != points.size())
        throw std::runtime_error("Invalid map dimensions");

    UnitInit(sizex, sizey);

    SMatrixMapUnit *mu = m_Unit;
    SMatrixMapPoint *mp = m_Point;
    const auto *cp = points.data();

    SMatrixMapMove *smm = m_Move;

    g_LoadProgress->SetCurLPPos(300);

    for (int y = 0; y < (m_Size.y + 1); ++y, smm += m_SizeMove.x) {
        for (int x = 0; x < (m_Size.x + 1); ++x, ++mp, ++cp) {
            mp->color = (cp->r << 16) | (cp->g << 8) | (cp->b << 0);
            mp->z = cp->z;
            mp->z_land = std::max(0.0f, cp->z);

            if (mp->z < m_minz)
                m_minz = mp->z;
            if (mp->z > m_maxz)
                m_maxz = mp->z;

            mp->lum_r = 0;
            mp->lum_g = 0;
            mp->lum_b = 0;
            if (x < m_Size.x && y < m_Size.y) {
                if (static_cast<size_t>(cp->move) >= cells.size())
                    throw std::runtime_error("Invalid map movement index");
                const auto *cur = &cells[cp->move];

                smm->m_Zone = cur->c[0].m_Zone;
                smm->m_Zubchik = cur->c[0].m_Zubchik;
                smm->m_Sphere = cur->c[0].m_Sphere;
                smm->m_Stop = cur->c[0].m_Move;

                (smm + 1)->m_Zone = cur->c[1].m_Zone;
                (smm + 1)->m_Zubchik = cur->c[1].m_Zubchik;
                (smm + 1)->m_Sphere = cur->c[1].m_Sphere;
                (smm + 1)->m_Stop = cur->c[1].m_Move;

                (smm + m_SizeMove.x)->m_Zone = cur->c[2].m_Zone;
                (smm + m_SizeMove.x)->m_Zubchik = cur->c[2].m_Zubchik;
                (smm + m_SizeMove.x)->m_Sphere = cur->c[2].m_Sphere;
                (smm + m_SizeMove.x)->m_Stop = cur->c[2].m_Move;

                (smm + m_SizeMove.x + 1)->m_Zone = cur->c[3].m_Zone;
                (smm + m_SizeMove.x + 1)->m_Zubchik = cur->c[3].m_Zubchik;
                (smm + m_SizeMove.x + 1)->m_Sphere = cur->c[3].m_Sphere;
                (smm + m_SizeMove.x + 1)->m_Stop = cur->c[3].m_Move;

                mu->SetType(cp->flags);
                ++mu;
                smm += MOVE_CNT;
            }
        }
    }

    g_LoadProgress->SetCurLPPos(1000);

    // calc normals
    for (int y = 0; y <= m_Size.y; y++) {
        for (int x = 0; x <= m_Size.x; x++) {
            PointCalcNormals(x, y);
        }
    }

    g_LoadProgress->SetCurLPPos(1500);

    // IDS Loading...

    {
        CDataBuf *strc = stor.GetBuf(DATA_STRINGS, DATA_STRINGS_STRING, ST_WCHAR);
        if (!strc)
            throw std::runtime_error("Missing map strings");
        m_Ids.reserve(strc->GetArraysCount() + 1);
        for (DWORD i = 0; i < strc->GetArraysCount(); ++i)
            m_Ids.emplace_back(strc->GetAsWStr(i));
        m_Ids.emplace_back(mapname);
    }

    g_LoadProgress->SetCurLPPos(2000);

    BuildTexUnions(stor, 2100, 50000);
    GroupBuild(stor);

    g_LoadProgress->SetCurLPPos(51000);

    // prepare units coefs

    mu = m_Unit;
    mp = m_Point;
    for (int y = 0; y < m_Size.y; ++y) {
        for (int x = 0; x < m_Size.x; ++x, ++mu, ++mp) {
            if (mu->IsWater())
                continue;

            SetCellPlanes(*mu, mp->z, mp[1].z, mp[m_Size.x + 2].z, mp[m_Size.x + 1].z);
        }
        ++mp;
    }

    g_LoadProgress->SetCurLPPos(52000);

    ic = propkey->FindAsWStr(DATA_DISABLEINSHORE);
    if (ic >= 0) {
        INITFLAG(m_Flags, MMFLAG_DISABLEINSHORE_BUILD, propval->GetAsParamParser(ic).GetInt() != 0);
    }

    // building water
    CDataBuf *inshore_x = stor.GetBuf(DATA_GROUPS_INSHORES, DATA_GROUPS_INSHORES_X, ST_FLOAT);
    if (inshore_x != NULL && !FLAG(m_Flags, MMFLAG_DISABLEINSHORE_BUILD)) {
        // loading inshores

        CDataBuf *inshore_y = stor.GetBuf(DATA_GROUPS_INSHORES, DATA_GROUPS_INSHORES_Y, ST_FLOAT);
        CDataBuf *inshore_nx = stor.GetBuf(DATA_GROUPS_INSHORES, DATA_GROUPS_INSHORES_NX, ST_FLOAT);
        CDataBuf *inshore_ny = stor.GetBuf(DATA_GROUPS_INSHORES, DATA_GROUPS_INSHORES_NY, ST_FLOAT);

        int index = 0;

        for (int j = 0; j < m_GroupSize.y; ++j) {
            for (int i = 0; i < m_GroupSize.x; ++i, ++index) {
                int n = inshore_x->GetArrayLength(index);
                if (n == 0)
                    continue;

                float *xx = inshore_x->GetFirst<float>(index);
                float *yy = inshore_y->GetFirst<float>(index);
                float *nxx = inshore_nx->GetFirst<float>(index);
                float *nyy = inshore_ny->GetFirst<float>(index);

                PCMatrixMapGroup g = GetGroupByIndex(i, j);
                if (g)
                    g->InitInshoreWaves(n, xx, yy, nxx, nyy);
            }
        }

        SETFLAG(m_Flags, MMFLAG_DISABLEINSHORE_BUILD);
    }

    {
        int x = 0;
        int y = 0;
        int cntg = m_GroupSize.x * m_GroupSize.y;

        WaterMasks masks(LandscapeGroups(true));
        float deltalp = 30000.0f / float(cntg);
        float clp = 52100.0f;

        for (int i = 0; i < cntg; ++i, ++x) {
            g_LoadProgress->SetCurLPPos(Float2Int(clp));
            clp += deltalp;

            if (x >= m_GroupSize.x) {
                x = 0;
                ++y;
            }
            if (m_Group[i])
                m_Group[i]->BuildWater(x, y, masks);
        }
    }

    // load bridges here, to set z of points

    {
        CDataBuf *br = stor.GetBuf(DATA_BRIDGES, DATA_BRIDGES_DATA, ST_BYTE);
        if (br) {
            for (DWORD i = 0; i < br->GetArraysCount(); ++i) {
                const auto heights = mapRecords<float>(br, i, sizeof(CRect));
                CRect rect;
                std::memcpy(&rect, br->GetFirst<BYTE>(i), sizeof(rect));
                // Some custom bridges extend past the map edge. Validate the full
                // source grid and keep its row stride when clipping destination points.
                const size_t dx = std::int64_t(rect.right) - rect.left;
                const size_t dy = std::int64_t(rect.bottom) - rect.top;
                const CRect clip(std::max(0, rect.left), std::max(0, rect.top),
                                 std::min(m_Size.x + 1, rect.right), std::min(m_Size.y + 1, rect.bottom));
                if (clip.IsEmpty() || dy > heights.size() / dx)
                    throw std::runtime_error("Invalid bridge dimensions");

                for (int y = clip.top; y < clip.bottom; ++y) {
                    const float *z = heights.data() + (y - rect.top) * dx + (clip.left - rect.left);
                    for (int x = clip.left; x < clip.right; ++x, ++z) {
                        PointGet(x, y)->z = *z;
                        if (x + 1 == clip.right || y + 1 == clip.bottom) continue;

                        auto &cell = *UnitGet(x, y);
                        cell.SetBridge();
                        if (*z == z[1] && *z == z[dx + 1] && *z == z[dx])
                            cell.SetFlat();
                        else
                            cell.ResetFlat();
                        SetCellPlanes(cell, *z, z[1], z[dx + 1], z[dx]);
                    }
                }
            }
        }
    }

    g_LoadProgress->SetCurLPPos(82000);

    // loading surfaces
    // if (0)
    {
        bool striped = false;
        ic = propkey->FindAsWStr(DATA_TOPTEXSTRIPED);
        if (ic >= 0)
            striped = propval->GetAsWStr(ic) == L"1";

        CDataBuf *srfc = stor.GetBuf(DATA_SURFACES, DATA_SURFACES_DATA, ST_BYTE);
        CDataBuf *srfcm = stor.GetBuf(DATA_SURFACES_M, DATA_SURFACES_DATA_M, ST_BYTE);

        const DWORD macroCount = srfcm ? srfcm->GetArraysCount() : 0;
        const DWORD count = srfc ? srfc->GetArraysCount() : 0;
        const DWORD whole = macroCount + count;
        if (whole && !striped)
            ERROR_S(L"Sorry, top textures are not stripified. Recompile map with last editor...");

        CTerSurface::AllocSurfaces(whole);
        for (DWORD i = 0; i < whole; ++i) {
            g_LoadProgress->SetCurLPPos(82100 + Float2Int(5000.0f * i / whole));
            const bool macro = i < macroCount;
            CTerSurface::Load(i, macro ? geometry(srfcm, i) : geometry(srfc, i - macroCount), macro);
        }
        CTerSurface::SortSurfaces();
    }

    g_LoadProgress->SetCurLPPos(88000);
    int allobj = ReloadDynamics(stor, RS_MAPOBJECTS);
    g_LoadProgress->SetCurLPPos(89000);
    allobj += ReloadDynamics(stor, RS_BUILDINGS);
    g_LoadProgress->SetCurLPPos(89500);

    ASSERT(robots_buf.empty());
    allobj += ReloadDynamics(stor, RS_ROBOTS, &robots_buf);
    g_LoadProgress->SetCurLPPos(90000);
    allobj += ReloadDynamics(stor, RS_CANNONS);
    g_LoadProgress->SetCurLPPos(91000);
    ReloadDynamics(stor, RS_EFFECTS);
    g_LoadProgress->SetCurLPPos(92000);

    CDataBuf *roads = stor.GetBuf(DATA_ROADS, DATA_ROADS_DATA, ST_BYTE);
    if (roads && roads->GetArrayLength(0) > 0) {
        CBuf rnb;
        rnb.Add(roads->GetFirst<BYTE>(0), roads->GetArrayLength(0));
        rnb.Pointer(0);
        DWORD ver = rnb.Get<DWORD>();
        if (ver != 27)
            ERROR_S(L"Please, recompile map with last editor...");

        m_RN.Load(rnb, ver);
        m_RN.InitPL(m_SizeMove.x, m_SizeMove.y);
    }

    // prepare vis
    CDataBuf *dbl = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_LEVELS, ST_INT32);

    if (dbl) {
        CDataBuf *dbg = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_GROUPS, ST_INT32);
        CDataBuf *dbz = stor.GetBuf(DATA_GROUPS_VIS, DATA_GROUPS_VIS_ZFROM, ST_FLOAT);

        float *z = dbz->GetFirst<float>(0);

        int gcnt = m_GroupSize.x * m_GroupSize.y;

        m_GroupVis = (SGroupVisibility *)HAllocClear(sizeof(SGroupVisibility) * gcnt, g_MatrixHeap);
        ASSERT(gcnt == dbl->GetArraysCount());

        for (int i = 0; i < gcnt; ++i) {
            SGroupVisibility *gv = m_GroupVis + i;

            gv->levels_cnt = dbl->GetArrayLength(i);
            gv->levels = (int *)HAlloc(gv->levels_cnt * sizeof(int), g_MatrixHeap);
            memcpy(gv->levels, dbl->GetFirst<int>(i), gv->levels_cnt * sizeof(int));

            gv->vis_cnt = dbg->GetArrayLength(i);
            gv->vis = (PCMatrixMapGroup *)HAlloc(gv->vis_cnt * sizeof(PCMatrixMapGroup), g_MatrixHeap);
            int *f = dbg->GetFirst<int>(i);
            for (int t = 0; t < gv->vis_cnt; ++t) {
                gv->vis[t] = g_MatrixMap->m_Group[f[t]];
            }
            gv->z_from = z[i];
        }
    }

    g_LoadProgress->SetCurLPPos(94000);

    StaticPrepare(allobj);
    m_Cursor.SetPos(100, 100);

    m_StartTime = utils::milliseconds();
    for (int i = 0; i < m_SideCnt; ++i) {
        // m_Side[i].SetStatus(SS_NONE);
        m_Side[i].ClearStatistics();
    }

    return ReloadDynamics(stor, RS_CAMPOS);
}

void CMatrixMap::StaticPrepare2(void* robots) {
#ifdef MATRIX_HOSTED
    CMatrixShadowProj::BakeMasks(m_AllObjects);
#endif
    // prepare shadows textures
    for (auto item : m_AllObjects)
    {
        if (item->GetObjectType() == OBJECT_TYPE_MAPOBJECT) {
            if (((CMatrixMapObject *)item)->m_ShadowType == SHADOW_PROJ_DYNAMIC &&
                ((CMatrixMapObject *)item)->m_Graph->VO()->GetFramesCnt() > 1) {}
            else {
                item->RNeed(MR_ShadowProjTex);
            }
        }
        else {
            item->RNeed(MR_ShadowProjTex);

            if (item->IsBase() && item->IsLiveBuilding()) {
                int side = item->GetSide();
                if (side != 0) {
                    g_MatrixMap->GetSideById(side)->SetStatus(SS_ACTIVE);
                }
            }
        }
    }

    if (robots) {
        auto robots_vector = reinterpret_cast<std::vector<SPreRobot>*>(robots);
        for (auto& item : *robots_vector)
        {
            CMatrixRobotAI *r = item.sb.GetRobot(item.pos, item.side);
            r->m_Forward.x = float(-sin(item.angle));
            r->m_Forward.y = float(cos(item.angle));
            g_MatrixMap->AddObject(r, true);
            r->JoinToGroup();
            r->CreateTextures();

            int side = r->GetSide();
            if (side != 0) {
                g_MatrixMap->GetSideById(side)->SetStatus(SS_ACTIVE);
            }

            r->MapPosCalc();

            // use a group: item.group
            if (side != PLAYER_SIDE) {
                if (item.group >= 1 && item.group <= 3)
                    r->SetTeam(item.group - 1);
                else
                    r->SetTeam(-1);
            }
            else {
                SETFLAG(m_Flags, MMFLAG_SOUND_ORDER_ATTACK_DISABLE);
                // g_MatrixMap->GetSideById(side)->PGOrderAttack(g_MatrixMap->GetSideById(side)->RobotToLogicGroup(r),CPoint(r->GetMapPosX(),r->GetMapPosY()),NULL);
                g_MatrixMap->GetSideById(side)->PGOrderStop(g_MatrixMap->GetSideById(side)->RobotToLogicGroup(r));
                RESETFLAG(m_Flags, MMFLAG_SOUND_ORDER_ATTACK_DISABLE);
            }
        }
        for (int i = 0; i < m_SideCnt; i++)
            m_Side[i].GroupNoTeamRobot();
    }
}

void CMatrixMap::StaticPrepare(int ocnt, bool skip_progress) {
    DTRACE();

    int n = 0;
    if (!skip_progress) {
        g_LoadProgress->SetCurLP(LP_PREPARINGOBJECTS);
        g_LoadProgress->InitCurLP(ocnt * 2);
    }

    for (auto item : m_AllObjects)
    {
        item->RNeed(MR_Matrix | MR_Graph);
        if (item->GetObjectType() != OBJECT_TYPE_MAPOBJECT) {
            item->JoinToGroup();
            // b0
            // x -8,896
            // y 68,774
            // z 55,495
            //
            // b1 titan
            // x 0,455
            // y 58,688
            // z 73,993
            //
            // b2 plasma
            // x -0,149
            // y 69,396
            // z 72,981
            //
            // b3 electro
            // x 0,124
            // y 64,68
            // z 75,081
            //
            // b4 energy
            // x 0,1
            // y 72,302
            // z 51,103

            if (item->IsBuilding()) {
                SObjectCore *core = item->GetCore(DEBUG_CALL_INFO);
                if (item->AsBuilding()->m_Kind == BUILDING_BASE) {
                    auto tmp = D3DXVECTOR3(-8.896f, -68.774f, 55.495f);
                    D3DXVec3TransformCoord(&item->AsBuilding()->m_TopPoint, &tmp,
                                           &core->m_Matrix);
                }
                else if (item->AsBuilding()->m_Kind == BUILDING_TITAN) {
                    auto tmp = D3DXVECTOR3(0.455f, 58.688f, 73.993f);
                    D3DXVec3TransformCoord(&item->AsBuilding()->m_TopPoint, &tmp,
                                           &core->m_Matrix);
                }
                else if (item->AsBuilding()->m_Kind == BUILDING_ELECTRONIC) {
                    auto tmp = D3DXVECTOR3(0.124f, 64.68f, 75.081f);
                    D3DXVec3TransformCoord(&item->AsBuilding()->m_TopPoint, &tmp,
                                           &core->m_Matrix);
                }
                else if (item->AsBuilding()->m_Kind == BUILDING_ENERGY) {
                    auto tmp = D3DXVECTOR3(0.1f, 110.0f, 51.103f);
                    D3DXVec3TransformCoord(&item->AsBuilding()->m_TopPoint, &tmp,
                                           &core->m_Matrix);
                }
                else if (item->AsBuilding()->m_Kind == BUILDING_PLASMA) {
                    auto tmp = D3DXVECTOR3(-0.149f, 105.0f, 72.981f);
                    D3DXVec3TransformCoord(&item->AsBuilding()->m_TopPoint, &tmp,
                                           &core->m_Matrix);
                }

                core->Release();
            }
        }
        ++n;
    }

    // prepare shadows geometry
    for (auto item : m_AllObjects)
    {
        item->RNeed(MR_ShadowProjGeom);
        // ms->FreeDynamicResources();
        if (!skip_progress) {
            g_LoadProgress->SetCurLPPos(n++);
        }
    }
}

void CMatrixMap::Restart(void) {
    m_Selection = {};
    m_BeforeWinCount = 0;
    m_BeforeWinLooseDialogCount = 0;
    if (SETFLAG(m_Flags, MMFLAG_WIN))
        RESETFLAG(m_Flags, MMFLAG_WIN);

    std::set<int> dm;

    for (auto item : m_AllObjects)
    {
        if (item->GetObjectType() == OBJECT_TYPE_MAPOBJECT) {
            if (item->IsNotOnMinimap()) {
                int uid = ((CMatrixMapObject *)item)->m_UID;
                if (uid >= 0)
                    dm.emplace(uid);
            }
        }
    }

    // removing all objects
    StaticClear();

    m_EffectSpawners.clear();

    // removing all effects
    while (m_EffectsFirst) {
#ifdef _DEBUG
        SubEffect(DEBUG_CALL_INFO, m_EffectsFirst);
#else
        SubEffect(m_EffectsFirst);
#endif
    }

    // CMatrixEffectPointLight::ClearAll();

    m_StartTime = utils::milliseconds();
    for (int i = 0; i < m_SideCnt; ++i) {
        m_Side[i].SetStatus(SS_NONE);
        m_Side[i].ClearStatistics();
    }

#ifdef _DEBUG
    CMatrixMapObject::ValidateAfterReset();
    CMatrixMapStatic::ValidateAfterReset();
#endif

    CStorage stor(g_CacheHeap);

    stor.Load(MapName().c_str());

    ReloadDynamics(stor, RS_SIDEAI);
    ReloadDynamics(stor, RS_RESOURCES);
    int allobj = ReloadDynamics(stor, RS_MAPOBJECTS);  // objects
    allobj += ReloadDynamics(stor, RS_BUILDINGS);      // buildings

    std::vector<SPreRobot> robots;
    allobj += ReloadDynamics(stor, RS_ROBOTS, &robots);
    allobj += ReloadDynamics(stor, RS_CANNONS);

    ReloadDynamics(stor, RS_EFFECTS);

    StaticPrepare(allobj, true);
    StaticPrepare2(&robots);

    ReloadDynamics(stor, RS_CAMPOS);

    // minimap rendering
    {
        DWORD flags = 0;

        if (g_Config.m_DrawAllObjectsToMinimap == 1)
            flags = MR_Matrix | MR_Graph | MR_MiniMap;
        else if (g_Config.m_DrawAllObjectsToMinimap == 2) {
            flags = MR_Matrix | MR_Graph | MR_MiniMap;
        }

        if (flags != 0) {
            for (auto item : m_AllObjects)
            {
                int uid = ((CMatrixMapObject *)item)->m_UID;
                if (dm.contains(uid))
                {
                    dm.erase(uid);
                    flags &= ~MR_MiniMap;
                    item->RNoNeed(MR_MiniMap);
                }

                item->RNeed(flags);
            }
        }
    }

    CMatrixMapStatic *ms = CMatrixMapStatic::GetFirstLogic();
    while (ms != NULL) {
        if (ms->IsLiveBuilding()) {
            ((CMatrixBuilding *)ms)->LogicTakt(100000);
            ms->RNeed(MR_Matrix | MR_Graph | MR_MiniMap);
            // RenderBuildingToMiniMapBackground((CMatrixBuilding *)ms);
        }
        ms = ms->GetNextLogic();
    }

    g_MatrixMap->CalcCannonPlace();

    RESETFLAG(g_MatrixMap->m_Flags, MMFLAG_SOUND_BASE_SEL_ENABLED);

    g_MatrixMap->EnterDialogMode(TEMPLATE_DIALOG_BEGIN);
}

void CMatrixMap::InitObjectsLights(void) {
    // init lights
    for (auto item : m_AllObjects)
    {
        if (item->GetObjectType() == OBJECT_TYPE_MAPOBJECT) {
            ((CMatrixMapObject *)item)->m_Graph->InitLights(CMatrixEffect::GetBBTexI(BBT_POINTLIGHT));
        }
    }
}

void CMatrixMap::CreatePoolDefaultResources(bool loading) {
    // side color textures
    DTRACE();

    for (int i = 0; i < m_SideCnt; ++i) {
        if (m_Side[i].m_ColorTexture == NULL) {
            m_Side[i].m_ColorTexture = CACHE_CREATE_TEXTURE();
            m_Side[i].m_ColorTexture->MakeSolidTexture(2, 2, m_Side[i].m_Color);
        }
    }
    if (m_NeutralSideColorTexture == NULL) {
        m_NeutralSideColorTexture = CACHE_CREATE_TEXTURE();
        m_NeutralSideColorTexture->MakeSolidTexture(2, 2, m_NeutralSideColor);
    }

    // init shadow vb

    CMatrixEffect::CreatePoolDefaultResources();

    WaterInit();  // water

    SShadowRectVertex *v;
    if (IS_VB(m_ShadowVB))
        DESTROY_VB(m_ShadowVB);
    CREATE_VB(sizeof(SShadowRectVertex) * 4, D3DFVF_XYZRHW | D3DFVF_DIFFUSE, m_ShadowVB);
    LOCK_VB(m_ShadowVB, &v);

    v[0].p = D3DXVECTOR4(0, float(g_ScreenY), 0.0f, 1.0f);
    v[0].color = m_ShadowColor;
    v[1].p = D3DXVECTOR4(0, 0, 0.0f, 1.0f);
    v[1].color = m_ShadowColor;
    v[2].p = D3DXVECTOR4(float(g_ScreenX), float(g_ScreenY), 0.0f, 1.0f);
    v[2].color = m_ShadowColor;
    v[3].p = D3DXVECTOR4(float(g_ScreenX), 0, 0.0f, 1.0f);
    v[3].color = m_ShadowColor;

    UNLOCK_VB(m_ShadowVB);

    if (loading) {
        StaticPrepare2(&robots_buf);
        robots_buf.clear();

        m_Minimap.Init();
        std::wstring nnn(MapName());
        size_t pos1 = nnn.rfind('\\');
        size_t pos2 = nnn.rfind('/');

        size_t iii{std::wstring::npos};
        if (pos1 != std::wstring::npos)
        {
            iii = pos1;
        }
        if (pos2 != std::wstring::npos && pos2 > iii)
        {
            iii = pos2;
        }
        if (iii != std::wstring::npos)
        {
            nnn.erase(0, iii + 1);
        }

        m_Minimap.RenderBackground(nnn, uniq);

        {
            DWORD flags = 0;

            if (g_Config.m_DrawAllObjectsToMinimap == 1)
                flags = MR_Matrix | MR_Graph | MR_MiniMap;
            else if (g_Config.m_DrawAllObjectsToMinimap == 2) {
                flags = MR_Matrix | MR_Graph | MR_MiniMap;
            }

            if (flags != 0)
            {
                for (auto item : m_AllObjects)
                {
                    item->RNeed(flags);
                }
            }
        }

        CMatrixMapStatic *ms = CMatrixMapStatic::GetFirstLogic();
        while (ms != NULL) {
            if (ms->IsLiveBuilding()) {
                ((CMatrixBuilding *)ms)->LogicTakt(100000);
                ms->RNeed(MR_Matrix | MR_Graph | MR_MiniMap);
                // RenderBuildingToMiniMapBackground((CMatrixBuilding *)ms);
            }
            ms = ms->GetNextLogic();
        }
    }
#ifndef MATRIX_HOSTED
    else {
        m_Minimap.RestoreTexture();
        m_DI.OnResetDevice();
        CBaseTexture::OnResetDevice();
    }

#endif
    SETFLAG(m_Flags, MMFLAG_VIDEO_RESOURCES_READY);

#ifndef MATRIX_HOSTED
    g_Config.ApplyGammaRamp();

    if (m_DeviceState) {
        m_DeviceState->RestoreState();
        HDelete(CDeviceState, m_DeviceState, g_MatrixHeap);
        m_DeviceState = NULL;
    }
#endif
}

#ifdef MATRIX_HOSTED
void CMatrixMap::RestoreGeneratedTextures() {
    // Drop non-owning aliases to the old device's static shadow maps.
    // Objects keep their own references until RNeed replaces them.
    for (int i = 0; i < CMatrixMapObject::m_ShadowTexturesCount; ++i)
        CMatrixMapObject::m_ShadowTextures[i] = {};

    for (auto* item : m_AllObjects) {
        item->RChange(MR_ShadowProjTex);
        if (item->IsRobot() && item->AsRobot()->GetBigTexture())
            item->AsRobot()->CreateTextures();
        if (item->IsLiveBuilding() && item->GetSide() == PLAYER_SIDE) {
            // Queued robots belong to the building until they spawn.
            for (auto* queued = item->AsBuilding()->m_BS.GetTopItem(); queued; queued = queued->m_NextStackItem)
                if (queued->IsRobot() && queued->AsRobot()->GetBigTexture())
                    queued->AsRobot()->CreateTextures();
        }
        if (item->GetObjectType() == OBJECT_TYPE_MAPOBJECT) {
            auto* object = static_cast<CMatrixMapObject*>(item);
            if (object->m_ShadowType == SHADOW_PROJ_STATIC && object->m_Graph)
                item->RNeed(MR_ShadowProjTex);
        }
    }

    CMatrixShadowProj::BakeMasks(m_AllObjects);

    // Only redraw the objects which were already on the minimap.
    if (m_Minimap.GetTexture()) {
        m_Minimap.RenderBackground({}, 0, true);
        for (auto* item : m_AllObjects) {
            if (!item->IsNotOnMinimap()) {
                item->RChange(MR_MiniMap);
                item->RNeed(MR_Matrix | MR_Graph | MR_MiniMap);
            }
        }
    }
}
#else
void CMatrixMap::ReleasePoolDefaultResources(void) {
    DTRACE();

    if (g_D3DD == NULL)
        return;

    if (m_DeviceState == NULL)
        m_DeviceState = HNew(g_MatrixHeap) CDeviceState(g_D3DD);

    m_DeviceState->StoreState();

    for (int i = 0; i < m_SideCnt; ++i) {
        if (m_Side[i].m_ColorTexture != NULL) {
            g_Cache->Destroy(m_Side[i].m_ColorTexture);
            m_Side[i].m_ColorTexture = NULL;
        }
    }

    if (m_NeutralSideColorTexture != NULL) {
        g_Cache->Destroy(m_NeutralSideColorTexture);
        m_NeutralSideColorTexture = NULL;
    }

    CMatrixEffect::ReleasePoolDefaultResources();

    WaterClear();
    if (IS_VB(m_ShadowVB))
        DESTROY_VB(m_ShadowVB);

    m_Minimap.StoreTexture();

    // clear vbs and ibs
    CMatrixFlyer::MarkAllBuffersNoNeed();
    CMatrixMapGroup::MarkAllBuffersNoNeed();
    CVectorObject::MarkAllBuffersNoNeed();
    CTerSurface::MarkAllBuffersNoNeed();
    CVOShadowProj::MarkAllBuffersNoNeed();
    CVOShadowStencil::MarkAllBuffersNoNeed();
    CInstDraw::MarkAllBuffersNoNeed();
    m_DI.OnLostDevice();
    CBaseTexture::OnLostDevice();

    RESETFLAG(m_Flags, MMFLAG_VIDEO_RESOURCES_READY);
}

bool CMatrixMap::CheckLostDevice(void) {
    DTRACE();

    HRESULT hr = g_D3DD->TestCooperativeLevel();
    switch (hr) {
        case D3D_OK:
            if (!FLAG(m_Flags, MMFLAG_VIDEO_RESOURCES_READY)) {
                CreatePoolDefaultResources(false);
            }
            break;
        case D3DERR_DEVICELOST:
            if (FLAG(m_Flags, MMFLAG_VIDEO_RESOURCES_READY)) {
                ReleasePoolDefaultResources();
            }
            return true;

        case D3DERR_DEVICENOTRESET:
            if (FLAG(m_Flags, MMFLAG_VIDEO_RESOURCES_READY)) {
                ReleasePoolDefaultResources();
            }

            //        D3DResource::Dump(D3DRESTYPE_VB);
            hr = g_D3DD->Reset(&g_D3Dpp);
            if (hr != D3D_OK) {
                return true;
            }
            else {
                CreatePoolDefaultResources(false);
                break;
            }

        default:
            break;
    }

    return false;
}
#endif
