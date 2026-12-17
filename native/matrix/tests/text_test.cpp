#include "Test.hpp"
#include <MatrixPlatform/Text.hpp>
#include "BaseDef.hpp"

int main() {
    using namespace Matrix::Text;
    static_assert(sizeof(dword) == 4);
    const std::wstring wide = L"Map / Карта / \U0001f916";
    const std::u16string utf16 = u"Map / Карта / \U0001f916";
    CHECK(fromUtf8(toUtf8(wide)) == wide);
    CHECK(fromUtf16(utf16) == wide);
    CHECK(toUtf16(wide) == utf16);
    CHECK(fromUtf8(std::string("a\0b", 3)).size() == 3);
    CHECK(asciiLower("DATA/Robots.pkg") == "data/robots.pkg");
    for (const std::string bad : {"\xc0\x80", "\xed\xa0\x80", "\xf4\x90\x80\x80", "\xf0\x90", "\x80"})
        rejects<std::invalid_argument>([&] { fromUtf8(bad); });
    const char16_t bad[] = {0xd800, 'x'};
    rejects<std::invalid_argument>([&] { fromUtf16(std::u16string_view(bad, 2)); });
    const std::uint8_t bytes[] = {0x3d, 0xd8, 0x16, 0xdd};
    CHECK(fromUtf16Le(bytes) == L"\U0001f516");
    rejects<std::invalid_argument>([&] { fromUtf16Le(std::span(bytes, 3)); });
}
