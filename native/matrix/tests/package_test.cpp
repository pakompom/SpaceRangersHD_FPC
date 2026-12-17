#include "Test.hpp"
#include "CFile.hpp"
#include "CException.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <MatrixPlatform/Text.hpp>
#include <array>
#include <chrono>
#include <zlib.h>

namespace {
using Bytes = std::vector<std::uint8_t>;
using Matrix::Binary::putLittle;
void append32(Bytes& b, std::uint32_t v) { const auto end = b.size(); b.resize(end + 4); putLittle(b, end, v); }
Bytes fixture(const Bytes& payload) {
    // Independent fixture for the original 158-byte directory records.
    Bytes b(4 + 12 + 158);
    putLittle(b, 0, std::uint32_t{4});
    putLittle(b, 4, std::uint32_t{170});
    putLittle(b, 8, std::uint32_t{1});
    putLittle(b, 12, std::uint32_t{158});
    std::copy_n("DATA.BIN", 8, b.begin() + 16 + 8);
    std::copy_n("Data.bin", 8, b.begin() + 16 + 71);
    putLittle(b, 16 + 4, static_cast<std::uint32_t>(payload.size()));
    putLittle(b, 16 + 134, std::uint32_t{2});
    putLittle(b, 16 + 150, std::uint32_t{174});
    append32(b, 0);
    for (std::size_t offset = 0; offset < payload.size(); offset += 65536) {
        const auto count = std::min<std::size_t>(65536, payload.size() - offset);
        uLongf size = compressBound(count);
        Bytes encoded(size);
        CHECK(compress2(encoded.data(), &size, payload.data() + offset, count, Z_BEST_SPEED) == Z_OK);
        append32(b, static_cast<std::uint32_t>(size + 8));
        b.insert(b.end(), {'Z', 'L', '0', '2'});
        append32(b, static_cast<std::uint32_t>(count));
        b.insert(b.end(), encoded.begin(), encoded.begin() + size);
    }
    putLittle(b, 174, static_cast<std::uint32_t>(b.size() - 178));
    putLittle(b, 16, static_cast<std::uint32_t>(b.size() - 174));
    return b;
}
}

int main() {
    using namespace Matrix;
    const auto root = IO::fs::temp_directory_path() / ("matrix-pack-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    IO::fs::create_directories(root / "saves");
    const auto path = root / "Fixture.pkg";
    Bytes payload(65536 + 321);
    for (std::size_t i = 0; i < payload.size(); ++i) payload[i] = std::uint8_t(i * 31 + i / 100);
    auto bytes = fixture(payload);
    const auto write = [&](const Bytes& data) { IO::File file(path, IO::OpenMode::Create); file.write(data); };
    write(bytes);
    std::unique_ptr<Assets::Package::Stream> survivor;
    {
        IO::File host(path, IO::OpenMode::ReadWrite, IO::ShareRead | IO::ShareWrite);
        Assets::Package package(path);
        CHECK(package.entries().size() == 1);
        CHECK(package.contains(".\\DATA.BIN"));
        CHECK(package.read("data.bin") == payload);
        CHECK(!package.open("absent"));
        auto a = package.open("data.bin"), b = package.open("data.bin");
        a->seek(65530);
        std::array<std::uint8_t, 20> cross{};
        a->read(cross);
        CHECK(std::equal(cross.begin(), cross.end(), payload.begin() + 65530));
        CHECK(b->tell() == 0);
        a->seek(-20, IO::SeekOrigin::End);
        a->read(cross);
        CHECK(std::equal(cross.begin(), cross.end(), payload.end() - 20));
        rejects<std::runtime_error>([&] { a->read(cross); });
        rejects<std::out_of_range>([&] { a->seek(-1); });
        survivor = std::move(b);
    }
    std::array<std::uint8_t, 4> first{};
    survivor->read(first);
    CHECK(std::equal(first.begin(), first.end(), payload.begin()));
    survivor.reset();

    // Exercise the same adapter the game uses, including mount lifetime and overrides.
    CFile::SetDataRoot(Text::fromUtf8(IO::pathToUtf8(root)));
    CFile::SetWriteRoot(Text::fromUtf8(IO::pathToUtf8(root / "saves")));
    CFile::AddPackFile(L"fixture.pkg");
    CFile::OpenPackFiles();
    CFile asset(L"DATA.BIN?ignored=1");
    asset.OpenRead(); asset.OpenRead(); asset.Close();
    CHECK(asset.IsOpen() && asset.Size() == payload.size());
    CFile::ReleasePackFiles();
    asset.Read(first.data(), first.size());
    CHECK(first[1] == payload[1]);
    asset.Close(); CHECK(!asset.IsOpen());
    { IO::File loose(root / "Data.bin", IO::OpenMode::Create); loose.write(first); }
    std::wstring resolved;
    CHECK(CFile::FileExist(resolved, L"data?x", L"bad~bin", true));
    CHECK(resolved == L"data.bin?x");
    { CFile loose(resolved); loose.OpenRead(); CHECK(loose.Size() == 4); }
    { CFile save(L"save.dat"); save.Create(); save.Write(first.data(), first.size()); }
    CHECK(IO::fs::exists(root / "saves" / "save.dat"));
    CHECK(!IO::fs::exists(root / "save.dat"));
    CFile absent(L"absent"); CHECK(!absent.OpenReadNE());

    // A complete run owns roots/mounts together; a failed start cannot replace
    // the caller's environment. Open streams may outlive the owning run.
    const auto before = IO::fs::current_path();
    const auto other = root / "other";
    IO::fs::create_directories(other);
    const std::array<IO::fs::path, 1> packages{path};
    CFile retained(L"data.bin");
    {
        Base::FileEnvironment run(other, other / "output", packages);
        CHECK(CFile::DataRoot() == other && CFile::WriteRoot() == other / "output");
        CHECK(!IO::fs::exists(other / "output")); // Resolution alone creates nothing.
        retained.OpenRead();
        CHECK(retained.Size() == payload.size());
        const std::array<IO::fs::path, 2> broken{path, root / "missing.pkg"};
        rejects<CException>([&] { Base::FileEnvironment failed(root, root, broken); });
        CHECK(CFile::DataRoot() == other);
        { CFile stillMounted(L"data.bin"); stillMounted.OpenRead(); CHECK(stillMounted.Size() == payload.size()); }
        rejects<CException>([&] { Base::FileEnvironment failed(root / "absent", root); });
        rejects<CException>([&] { Base::FileEnvironment failed(root, {}); });
        try {
            Base::FileEnvironment nested(root, root);
            CHECK(CFile::DataRoot() == root);
            CFile::ReleasePackFiles();
            throw 7;
        } catch (int) {}
        CHECK(CFile::DataRoot() == other);
    }
    CHECK(CFile::DataRoot() == root && CFile::WriteRoot() == root / "saves");
    CHECK(IO::fs::current_path() == before);
    retained.Read(first.data(), first.size());
    CHECK(first[1] == payload[1]);
    retained.Close();
    {
        auto outer = std::make_unique<Base::FileEnvironment>(other, other);
        Base::FileEnvironment inner(root, root);
        outer.reset(); // Detaching an inactive owner must not leave a dangling link.
        CHECK(CFile::DataRoot() == root);
    }
    CHECK(CFile::WriteRoot() == root / "saves");

    auto malformed = bytes;
    putLittle(malformed, 12, std::uint32_t{166}); write(malformed);
    rejects<std::runtime_error>([&] { Assets::Package package(path); });
    malformed = bytes;
    putLittle(malformed, 16 + 134, std::uint32_t{3});
    putLittle(malformed, 16 + 150, std::uint32_t{4}); write(malformed);
    rejects<std::runtime_error>([&] { Assets::Package package(path); });
    malformed = bytes; malformed.back() ^= 127; write(malformed);
    rejects<std::runtime_error>([&] { Assets::Package package(path); package.read("data.bin"); });
    rejects<std::invalid_argument>([] { Assets::normalizePath("../data"); });
    IO::fs::remove_all(root);
}
