#include "Pack.hpp"
#include "CStorage.hpp"
#include "MatrixRoadNetwork.hpp"
#include <iostream>

int main(int argc, char** argv) {
    try {
        if (argc != 2) { std::cerr << "Usage: MatrixInspectMaps PACKAGE\n"; return 2; }
        Matrix::Assets::Package package(Matrix::IO::pathFromUtf8(argv[1]));
        std::size_t maps = 0, zones = 0, places = 0, regions = 0;
        for (const auto& entry : package.entries()) {
            auto data = package.read(entry.path);
            if (data.size() < 4 || std::memcmp(data.data(), "STRG", 4)) continue;
            CBuf bytes; bytes.Add(data.data(), data.size());
            CStorage storage;
            if (!storage.Load(bytes)) throw std::runtime_error("Map storage decode failed: " + entry.path);
            auto* roads = storage.GetBuf(L"roads", L"Data", ST_BYTE);
            if (!roads || !roads->GetArraysCount() || !roads->GetArrayLength(0)) continue;
            CBuf payload; payload.Add(roads->GetFirst<std::uint8_t>(0), roads->GetArrayLength(0)); payload.Pointer(0);
            const auto version = payload.Get<std::uint32_t>();
            CMatrixRoadNetwork network(nullptr);
            try { network.Load(payload, version); }
            catch (...) { std::cerr << "Failed map: " << entry.path << '\n'; throw; }
            if (payload.Pointer() != payload.Len()) throw std::runtime_error("Unread map navigation bytes: " + entry.path);
            CBuf first; network.Save(first); first.Pointer(0);
            CMatrixRoadNetwork restored(nullptr); restored.Load(first, 27);
            CBuf second; restored.Save(second);
            if (first.Len() != second.Len() || std::memcmp(first.Get(), second.Get(), first.Len()))
                throw std::runtime_error("Navigation round trip failed: " + entry.path);
            ++maps; zones += network.m_ZoneCnt; places += network.m_PlaceCnt; regions += network.m_RegionCnt;
        }
        if (!maps) throw std::runtime_error("No maps with navigation data found");
        std::cout << maps << " maps loaded and round-tripped; " << zones << " zones, " << places << " places, " << regions << " regions\n";
    } catch (const Base::CException& e) {
        std::cerr << Matrix::Text::toUtf8(e.Info()) << '\n'; return 1;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n'; return 1;
    }
}
