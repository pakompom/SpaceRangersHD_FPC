#pragma once

#include <span>
#include <string>
#include <string_view>
#include <cstdint>

namespace Matrix::Text {
// Native wchar_t stays native (UTF-16 on Windows, UTF-32 on macOS/Linux).
// Persistent data and foreign interfaces must use explicit UTF-16 instead.
// All conversions reject malformed input with std::invalid_argument.
std::wstring fromUtf8(std::string_view text);
std::string toUtf8(std::wstring_view text);
std::wstring fromUtf16(std::u16string_view text);
std::u16string toUtf16(std::wstring_view text);
std::wstring fromUtf16Le(std::span<const std::uint8_t> bytes);
// Legacy Russian assets use Windows-1251; undefined byte 0x98 becomes U+FFFD.
std::wstring fromWindows1251(std::string_view text);
std::string asciiLower(std::string_view text);
}
