#include "Test.hpp"
#include <MatrixPlatform/File.hpp>
#include <MatrixPlatform/Paths.hpp>
#include <array>
#include <chrono>
#include <fstream>

int main() {
    using namespace Matrix::IO;
    const auto locations = userDirectories("SpaceRangersHD");
    CHECK(locations.data.is_absolute() && locations.cache.is_absolute());
    CHECK(locations.data.filename() == "SpaceRangersHD");
#ifdef __APPLE__
    CHECK(locations.data.parent_path().filename() == "Application Support");
    CHECK(locations.cache.parent_path().filename() == "Caches");
#endif
    rejects<std::invalid_argument>([] { userDirectories("../escape"); });
    const auto root = fs::temp_directory_path() / ("matrix-io-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root / "DATA");
    const auto path = root / "DATA" / pathFromUtf8("Карта-\xf0\x9f\xa4\x96.dat");
    const std::array<std::uint8_t, 4> content{1, 2, 3, 4};
    {
        File file(path, OpenMode::Create);
        file.write(content);
        CHECK(file.size() == 4 && file.tell() == 4);
        file.seek(-2, SeekOrigin::End);
        std::array<std::uint8_t, 2> tail{};
        file.read(tail);
        CHECK(tail[0] == 3 && tail[1] == 4);
        file.readAt(0, tail);
        CHECK(tail[0] == 1 && file.tell() == 4);
        rejects<std::runtime_error>([&] { file.read(tail); });
        rejects<std::out_of_range>([&] { file.seek(-1); });
        constexpr std::int64_t large = (std::int64_t{1} << 32) + 9;
        file.seek(large);
        CHECK(file.tell() == std::uint64_t(large));
#ifndef _WIN32
        // POSIX holes are sparse; Windows needs explicit filesystem support.
        file.write(content);
        CHECK(file.size() == std::uint64_t(large + 4));
        file.seek(large);
        std::array<std::uint8_t, 4> read{};
        file.read(read);
        CHECK(read == content);
#endif
        File moved(std::move(file));
        CHECK(!file.isOpen() && moved.isOpen());
    }
    CHECK(fs::equivalent(resolveExisting(root / "data" / path.filename()), path));
    CHECK(fs::equivalent(resolveExisting(pathFromUtf8(pathToUtf8(root) + "\\data\\" + pathToUtf8(path.filename()))), path));
    CHECK(resolveExisting(root / "missing").empty());
    {
        File file(path, OpenMode::Read);
        rejects<std::logic_error>([&] { file.write(content); });
    }
    rejects<std::invalid_argument>([] { pathFromUtf8(std::string("a\0b", 3)); });
    // Remove only the temporary fixtures created by this test.
    fs::remove_all(root);
}
