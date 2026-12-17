#include "Test.hpp"
#include "CBitmap.hpp"
#include "CFile.hpp"
#include "FilePNG.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <array>
#include <chrono>
#include <vector>
#include <zlib.h>

namespace {
using Bytes = std::vector<std::uint8_t>;
void big(Bytes& out, std::uint32_t value) {
    for (int shift = 24; shift >= 0; shift -= 8) out.push_back(value >> shift);
}
void chunk(Bytes& out, const char* type, const Bytes& payload) {
    big(out, static_cast<std::uint32_t>(payload.size()));
    const auto start = out.size();
    out.insert(out.end(), type, type + 4);
    out.insert(out.end(), payload.begin(), payload.end());
    big(out, static_cast<std::uint32_t>(crc32(0, out.data() + start, static_cast<uInt>(4 + payload.size()))));
}
Bytes paletteFixture() {
    Bytes out{137, 80, 78, 71, 13, 10, 26, 10};
    Bytes header; big(header, 2); big(header, 1);
    header.insert(header.end(), {1, 3, 0, 0, 0}); // two 1-bit palette pixels
    chunk(out, "IHDR", header);
    Bytes gamma; big(gamma, 100000); chunk(out, "gAMA", gamma);
    chunk(out, "PLTE", {40, 80, 120, 160, 200, 240});
    chunk(out, "tRNS", {0, 128});
    const std::array<std::uint8_t, 2> row{0, 0x40};
    Bytes compressed(compressBound(row.size())); uLongf length = compressed.size();
    CHECK(compress(compressed.data(), &length, row.data(), row.size()) == Z_OK);
    compressed.resize(length); chunk(out, "IDAT", compressed); chunk(out, "IEND", {});
    return out;
}
}
int main() {
    namespace IO = Matrix::IO;
    const auto root = IO::fs::temp_directory_path() / ("matrix-bitmap-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    IO::fs::create_directories(root);
    CFile::SetDataRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    CFile::SetWriteRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    std::array<std::uint8_t, 40> pixels{};
    for (unsigned y = 0; y < 2; ++y) {
        for (unsigned x = 0; x < 12; ++x) pixels[y * 20 + x] = y * 50 + x * 7;
        std::fill(pixels.begin() + y * 20 + 12, pixels.begin() + (y + 1) * 20, 0xed);
    }
    CBitmap bitmap; bitmap.CreateRGBA(3, 2, 20, pixels.data());
    CHECK(bitmap.SaveInPNG(L"текстура.png"));
    CBitmap restored; CHECK(restored.LoadFromPNG(L"текстура.png"));
    CHECK(restored.SizeX() == 3 && restored.SizeY() == 2 && restored.BytePP() == 4);
    for (unsigned y = 0; y < 2; ++y)
        CHECK(std::memcmp(restored.Data() + y * restored.Pitch(), pixels.data() + y * 20, 12) == 0);

    // Odd RGB offsets occur when terrain borders copy their immediate neighbors.
    CBitmap terrain;
    terrain.CreateRGB(3, 2);
    terrain.Fill({0, 0}, {3, 2}, 0x332211);
    terrain.Copy({1, 0}, {2, 1}, bitmap, {0, 0});
    CHECK(std::memcmp(terrain.Data() + 3, pixels.data(), 3) == 0);
    CHECK(std::memcmp(terrain.Data() + 6, pixels.data() + 4, 3) == 0);
    terrain.Copy({1, 0}, {2, 1}, terrain, {0, 0});
    CHECK(terrain.Data()[3] == 0x11 && terrain.Data()[4] == 0x22 && terrain.Data()[5] == 0x33);
    CHECK(std::memcmp(terrain.Data() + 6, pixels.data(), 3) == 0);
    terrain.MergeWithAlpha({1, 1}, {1, 1}, bitmap, {0, 0});
    const auto* mixed = terrain.Data() + terrain.Pitch() + 3;
    CHECK(mixed[0] == 15 && mixed[1] == 31 && mixed[2] == 47);
    CBitmap expanded;
    expanded.CreateRGBA(1, 1);
    expanded.Copy({0, 0}, {1, 1}, terrain, {1, 1});
    CHECK(std::memcmp(expanded.Data(), mixed, 3) == 0 && expanded.Data()[3] == 255);

    CBuf dds; bitmap.SaveInDDSUncompressed(dds);
    auto data = std::span(dds.Buff<std::uint8_t>(), dds.Len());
    CHECK(data.size() == 128 + 24 && std::memcmp(data.data(), "DDS ", 4) == 0);
    CHECK(Matrix::Binary::little<std::uint32_t>(data, 4) == 124);
    CHECK(Matrix::Binary::little<std::uint32_t>(data, 20) == 12);
    CHECK(Matrix::Binary::little<std::uint32_t>(data, 104) == 0xff000000);
    for (unsigned i = 28; i < 76; ++i) CHECK(data[i] == 0);
    for (unsigned y = 0; y < 2; ++y) for (unsigned x = 0; x < 3; ++x) {
        const auto* source = pixels.data() + y * 20 + x * 4;
        const auto* output = data.data() + 128 + y * 12 + x * 4;
        CHECK(output[0] == source[2] && output[1] == source[1] && output[2] == source[0] && output[3] == source[3]);
    }
    bitmap.SaveInBMP(L"image.bmp"); CBuf bmp; bmp.LoadFromFile(L"image.bmp");
    auto bmpData = std::span(bmp.Buff<std::uint8_t>(), bmp.Len());
    CHECK(bmp.Len() == 54 + 24 && bmpData[0] == 'B' && bmpData[1] == 'M');
    CHECK(Matrix::Binary::little<std::uint32_t>(bmpData, 10) == 54);
    CHECK(bmpData[54] == pixels[22]); // bottom-up BGR

    std::array<std::uint8_t, 4> grayAlpha{63, 127, 192, 255};
    const int needed = FilePNG::Write(nullptr, 0, grayAlpha.data(), 4, 2, 1, 2, 0);
    CHECK(needed > 0);
    std::uint8_t tiny{};
    CHECK(FilePNG::Write(&tiny, 1, grayAlpha.data(), 4, 2, 1, 2, 0) == needed);
    Bytes encoded(needed);
    CHECK(FilePNG::Write(encoded.data(), needed, grayAlpha.data(), 4, 2, 1, 2, 0) == needed);
    CHECK(restored.LoadFromPNG(encoded.data(), needed));
    const std::array<std::uint8_t, 8> expected{63, 63, 63, 127, 192, 192, 192, 255};
    CHECK(restored.BytePP() == 4 && std::memcmp(restored.Data(), expected.data(), 8) == 0);
    CHECK(!restored.LoadFromPNG(encoded.data(), needed - 8));
    CHECK(!restored.LoadFromPNG(encoded.data(), -1));
    auto indexed = paletteFixture(); CHECK(restored.LoadFromPNG(indexed.data(), static_cast<int>(indexed.size())));
    const std::array<std::uint8_t, 8> paletteExpected{40, 80, 120, 0, 160, 200, 240, 128};
    CHECK(restored.BytePP() == 4 && std::memcmp(restored.Data(), paletteExpected.data(), 8) == 0);
    IO::fs::remove_all(root);
}
