#include "Test.hpp"
#include "MatrixRoadNetwork.hpp"

int main() {
    CMatrixRoadNetwork original(nullptr);
    original.SetZoneCntMax(1); original.m_ZoneCnt = 1;
    auto& zone = original.m_Zone[0];
    zone.m_Center = CPoint(10, 20); zone.m_Rect = CRect(8, 18, 12, 22);
    zone.m_Region = 0; zone.m_PlaceCnt = 1; zone.m_Place[0] = 0;
    original.SetPlaceCnt(1); original.m_Place[0].m_Pos = CPoint(8, 18);
    original.AddRegion(); original.m_Region[0].m_Center = CPoint(10, 20);
    original.m_Region[0].m_PlaceCnt = 1; original.m_Region[0].m_Place[0] = 0;
    auto* start = original.AddCrotch(); start->m_Zone = 0;
    auto* end = original.AddCrotch(); end->m_Zone = 0;
    auto* road = original.AddRoad(); road->m_Start = start; road->m_End = end;
    const int zones[] = {0, 0}; road->LoadZone(2, zones); road->m_Dist = 10;
    start->AddRoad(road); end->AddRoad(road);
    CBuf bytes; original.Save(bytes); bytes.Pointer(0);
    CMatrixRoadNetwork loaded(nullptr); loaded.Load(bytes, 27);
    CHECK(bytes.Pointer() == bytes.Len());
    CHECK(loaded.m_ZoneCnt == 1 && loaded.m_RoadCnt == 1 && loaded.m_CrotchCnt == 2);
    CHECK(loaded.m_RoadFirst->m_Start == loaded.m_CrotchFirst && loaded.m_RoadFirst->m_End == loaded.m_CrotchLast);
    CHECK(loaded.m_Zone[0].m_Center == CPoint(10, 20) && loaded.m_Place[0].m_Region == 0);
    CBuf saved; loaded.Save(saved);
    CHECK(saved.Len() == bytes.Len() && std::memcmp(saved.Get(), bytes.Get(), bytes.Len()) == 0);

    bytes.Len(bytes.Len() - 1); bytes.Pointer(0);
    rejects<Base::CException>([&] { loaded.Load(bytes, 27); });
    CHECK(loaded.m_ZoneCnt == 0 && loaded.m_RoadCnt == 0 && loaded.m_CrotchCnt == 0);
    CBuf bad; bad.Add<int>(-1); bad.Pointer(0);
    rejects<Base::CException>([&] { loaded.Load(bad, 27); });
    bytes = saved; bytes.Buff<std::uint8_t>()[39] = 255; bytes.Pointer(0); // neighbor count exceeds 64
    rejects<Base::CException>([&] { loaded.Load(bytes, 27); });
    CHECK(loaded.m_ZoneCnt == 0);
    bytes = saved; bytes.Pointer(0);
    loaded.Load(bytes, 27); // failed loads leave the object reusable
    CHECK(loaded.m_RegionCnt == 1);
}
