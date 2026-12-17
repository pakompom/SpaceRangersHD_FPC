#include "Test.hpp"
#include "CBuf.hpp"
#include "CBlockPar.hpp"
#include "CFile.hpp"
#include <chrono>

int main() {
    CBuf bytes;
    bytes.Add<std::uint8_t>(0x7f);
    bytes.Add<std::uint32_t>(0x12345678); // intentionally unaligned
    bytes.Add<double>(1.25);
    bytes.WStr(L"Карта \U0001f916");
    CHECK(bytes.Buff<std::uint8_t>()[1] == 0x78);
    bytes.Pointer(0);
    CHECK(bytes.Get<std::uint8_t>() == 0x7f);
    CHECK(bytes.Get<std::uint32_t>() == 0x12345678);
    CHECK(bytes.Get<double>() == 1.25);
    CHECK(bytes.WStr() == L"Карта \U0001f916");
    CHECK(bytes.Pointer() == bytes.Len());
    rejects<Base::CException>([&] { bytes.Get<std::uint8_t>(); });
    bytes.Clear(); bytes.Add<std::uint16_t>('x'); bytes.Pointer(0);
    rejects<Base::CException>([&] { bytes.WStr(); });
    bytes.Clear(); bytes.WStrText(L"one"); bytes.WStrText(L"два"); bytes.Pointer(0);
    CHECK(bytes.WStrText() == L"one" && bytes.WStrText() == L"два");
    bytes.Clear(); bytes.Add<std::uint8_t>(2); bytes.Pointer(0);
    rejects<Base::CException>([&] { bytes.Get<bool>(); });
    CHECK(ParamParser(L"-17").GetInt() == -17);
    CHECK(ParamParser(L"x19").GetDword() == 19);

    namespace IO = Matrix::IO;
    const auto root = IO::fs::temp_directory_path() / ("matrix-text-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    IO::fs::create_directories(root);
    CFile::SetDataRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    CFile::SetWriteRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    CBlockPar original;
    original.LoadFromText(L"Name=Карта\nCount=-17\n");
    original.SaveInTextFile(L"utf16.txt", false);
    CBlockPar restored;
    restored.LoadFromTextFile(L"utf16.txt");
    CHECK(restored.ParGet(L"Name") == L"Карта");
    CHECK(restored.ParGet(L"Count").GetInt() == -17);
    original.SaveInTextFile(L"utf8.txt", true);
    restored.LoadFromTextFile(L"utf8.txt");
    CHECK(restored.ParGet(L"Name") == L"Карта");
    IO::fs::remove_all(root);
}
