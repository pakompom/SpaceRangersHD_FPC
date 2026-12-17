#include <MatrixPlatform/Text.hpp>

#include <stdexcept>

namespace Matrix::Text {
namespace {
[[noreturn]] void invalid() { throw std::invalid_argument("Invalid Unicode text"); }
void scalar(std::uint32_t c) {
    if (c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) invalid();
}
template <class String> void append(String& out, std::uint32_t c) {
    scalar(c);
    using Char = typename String::value_type;
    if constexpr (sizeof(Char) == 2) {
        if (c > 0xffff) {
            c -= 0x10000;
            out.push_back(static_cast<Char>(0xd800 + (c >> 10)));
            out.push_back(static_cast<Char>(0xdc00 + (c & 1023)));
            return;
        }
    }
    out.push_back(static_cast<Char>(c));
}
template <class View, class F> void each(View text, F emit) {
    for (std::size_t i = 0; i < text.size(); ++i) {
        auto c = static_cast<std::uint32_t>(text[i]);
        if constexpr (sizeof(typename View::value_type) == 2) {
            if (c >= 0xd800 && c <= 0xdbff) {
                if (++i == text.size()) invalid();
                auto low = static_cast<std::uint32_t>(text[i]);
                if (low < 0xdc00 || low > 0xdfff) invalid();
                c = 0x10000 + ((c - 0xd800) << 10) + low - 0xdc00;
            }
        }
        scalar(c);
        emit(c);
    }
}
}

std::wstring fromUtf8(std::string_view text) {
    std::wstring out;
    for (std::size_t i = 0; i < text.size();) {
        auto c = static_cast<std::uint8_t>(text[i++]);
        if (c < 0x80) { append(out, c); continue; }
        unsigned count;
        std::uint32_t value, minimum;
        if (c >= 0xc2 && c <= 0xdf) { count = 1; value = c & 31; minimum = 0x80; }
        else if (c >= 0xe0 && c <= 0xef) { count = 2; value = c & 15; minimum = 0x800; }
        else if (c >= 0xf0 && c <= 0xf4) { count = 3; value = c & 7; minimum = 0x10000; }
        else invalid();
        if (count > text.size() - i) invalid();
        while (count--) {
            auto next = static_cast<std::uint8_t>(text[i++]);
            if ((next & 0xc0) != 0x80) invalid();
            value = (value << 6) | (next & 63);
        }
        if (value < minimum) invalid();
        append(out, value);
    }
    return out;
}

std::string toUtf8(std::wstring_view text) {
    std::string out;
    each(text, [&](std::uint32_t c) {
        if (c < 0x80) out.push_back(static_cast<char>(c));
        else {
            if (c < 0x800) out.push_back(static_cast<char>(0xc0 | (c >> 6)));
            else {
                if (c < 0x10000) out.push_back(static_cast<char>(0xe0 | (c >> 12)));
                else {
                    out.push_back(static_cast<char>(0xf0 | (c >> 18)));
                    out.push_back(static_cast<char>(0x80 | ((c >> 12) & 63)));
                }
                out.push_back(static_cast<char>(0x80 | ((c >> 6) & 63)));
            }
            out.push_back(static_cast<char>(0x80 | (c & 63)));
        }
    });
    return out;
}

std::wstring fromUtf16(std::u16string_view text) {
    std::wstring out;
    each(text, [&](std::uint32_t c) { append(out, c); });
    return out;
}
std::u16string toUtf16(std::wstring_view text) {
    std::u16string out;
    each(text, [&](std::uint32_t c) { append(out, c); });
    return out;
}
std::wstring fromUtf16Le(std::span<const std::uint8_t> bytes) {
    if (bytes.size() % 2) invalid();
    std::u16string units;
    units.reserve(bytes.size() / 2);
    for (std::size_t i = 0; i < bytes.size(); i += 2)
        units.push_back(static_cast<char16_t>(bytes[i] | (std::uint16_t(bytes[i + 1]) << 8)));
    return fromUtf16(units);
}
std::wstring fromWindows1251(std::string_view text) {
    static constexpr char16_t high[] = {
        0x0402, 0x0403, 0x201a, 0x0453, 0x201e, 0x2026, 0x2020, 0x2021, 0x20ac, 0x2030, 0x0409, 0x2039, 0x040a, 0x040c, 0x040b, 0x040f,
        0x0452, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, 0xfffd, 0x2122, 0x0459, 0x203a, 0x045a, 0x045c, 0x045b, 0x045f,
        0x00a0, 0x040e, 0x045e, 0x0408, 0x00a4, 0x0490, 0x00a6, 0x00a7, 0x0401, 0x00a9, 0x0404, 0x00ab, 0x00ac, 0x00ad, 0x00ae, 0x0407,
        0x00b0, 0x00b1, 0x0406, 0x0456, 0x0491, 0x00b5, 0x00b6, 0x00b7, 0x0451, 0x2116, 0x0454, 0x00bb, 0x0458, 0x0405, 0x0455, 0x0457,
        0x0410, 0x0411, 0x0412, 0x0413, 0x0414, 0x0415, 0x0416, 0x0417, 0x0418, 0x0419, 0x041a, 0x041b, 0x041c, 0x041d, 0x041e, 0x041f,
        0x0420, 0x0421, 0x0422, 0x0423, 0x0424, 0x0425, 0x0426, 0x0427, 0x0428, 0x0429, 0x042a, 0x042b, 0x042c, 0x042d, 0x042e, 0x042f,
        0x0430, 0x0431, 0x0432, 0x0433, 0x0434, 0x0435, 0x0436, 0x0437, 0x0438, 0x0439, 0x043a, 0x043b, 0x043c, 0x043d, 0x043e, 0x043f,
        0x0440, 0x0441, 0x0442, 0x0443, 0x0444, 0x0445, 0x0446, 0x0447, 0x0448, 0x0449, 0x044a, 0x044b, 0x044c, 0x044d, 0x044e, 0x044f,
    };
    std::wstring out;
    for (unsigned char c : text) append(out, c < 128 ? c : high[c - 128]);
    return out;
}
std::string asciiLower(std::string_view text) {
    std::string out(text);
    for (char& c : out) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    return out;
}
}
