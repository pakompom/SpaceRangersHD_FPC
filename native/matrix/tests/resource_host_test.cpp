#include "Test.hpp"
#include "resource_fixture.hpp"
#include "CFile.hpp"
#include "CStorage.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <MatrixPlatform/SharedLibrary.hpp>
#include <array>
#include <chrono>
#include <iostream>

int main(int argc, char** argv) {
    CHECK(argc == 2 || argc == 3);
    namespace IO = Matrix::IO;
    namespace fs = std::filesystem;
    const auto module = fs::absolute(IO::pathFromUtf8(argv[1]));
    const auto root = fs::temp_directory_path() / ("matrix-resource-host-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    const auto host = root / "host";
    const auto output = root / IO::pathFromUtf8("Записи 🤖");
    const auto fixtureGame = root / "game";
    fs::create_directories(host); fs::create_directories(output);
    fs::create_directories(fixtureGame / "CFG" / "Rus");
    fs::create_directories(fixtureGame / "DATA");
    {
        Base::FileEnvironment files(fixtureGame, fixtureGame);
        CBlockPar data, interface;
        data.LoadFromText(L"Config {\n Volume=0.5\n}\nAIRobotType {\n}\n");
        interface.LoadFromText(L"Main {\n Caption=Привет\n}\n");
        CStorage compiled;
        compiled.StoreBlockPar(L"da", data); compiled.StoreBlockPar(L"if", interface);
        compiled.Save(L"CFG/Rus/robots.dat", true);
        // Empty, valid package: this test's config is deliberately a loose file.
        std::array<std::uint8_t, 16> bytes{};
        Matrix::Binary::putLittle(bytes, 0, std::uint32_t{4});
        Matrix::Binary::putLittle(bytes, 4, std::uint32_t{12});
        Matrix::Binary::putLittle(bytes, 12, std::uint32_t{158});
        IO::File package(fixtureGame / "DATA" / "robots.pkg", IO::OpenMode::Create);
        package.write(bytes);
    }
    const auto game = argc == 3 ? fs::absolute(IO::pathFromUtf8(argv[2])) : fixtureGame;
    const auto dataPath = IO::pathToUtf8(game), writePath = IO::pathToUtf8(output);
    const auto before = fs::current_path();
    struct RestoreDirectory { fs::path path; ~RestoreDirectory() { std::error_code error; fs::current_path(path, error); } } restore{before};
    fs::current_path(host); // The host deliberately starts outside the game tree.
    for (int load = 0; load < 2; ++load) {
        IO::SharedLibrary library(module);
        CHECK(fs::is_empty(host)); // No test.log or other load-time output.
        const auto start = library.function<StartResources>("MatrixTestStartResources");
        ResourceCounts counts{};
        CHECK(start(dataPath.c_str(), writePath.c_str(), u"Rus", 0, &counts) == 0);
        CHECK(counts.data > 0 && counts.interface > 0);
        std::cout << "Loaded dylib: " << counts.data << " data blocks, " << counts.interface << " interface blocks\n";
        for (int failure = 1; failure <= 2; ++failure) {
            CHECK(start(dataPath.c_str(), writePath.c_str(), u"Rus", failure, &counts) == 100);
            CHECK(start(dataPath.c_str(), writePath.c_str(), u"Rus", 0, &counts) == 0);
        }
        CHECK(start(nullptr, writePath.c_str(), u"Rus", 0, &counts) == 100);
        const auto missing = IO::pathToUtf8(root / "missing");
        CHECK(start(missing.c_str(), writePath.c_str(), u"Rus", 0, &counts) == 100);
        // A missing log directory must not prevent read-only resource startup.
        CHECK(start(dataPath.c_str(), missing.c_str(), u"Rus", 0, &counts) == 0);
        CHECK(!fs::exists(root / "missing"));
        CHECK(fs::equivalent(fs::current_path(), host) && fs::is_empty(host));
    }
    CHECK(fs::file_size(output / "MatrixGame.log") > 0);
    fs::current_path(before);
    fs::remove_all(root);
}
