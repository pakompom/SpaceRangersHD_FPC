#pragma once
#include <cstdint>
#include <span>
#include <stdexcept>
#include <type_traits>

namespace Matrix::Binary {
template <class T> T little(std::span<const std::uint8_t> data, std::size_t offset = 0) {
    static_assert(std::is_unsigned_v<T>);
    if (offset > data.size() || sizeof(T) > data.size() - offset)
        throw std::runtime_error("Truncated binary value");
    T value = 0;
    for (std::size_t i = 0; i < sizeof(T); ++i) value |= T(data[offset + i]) << (i * 8);
    return value;
}
template <class T> void putLittle(std::span<std::uint8_t> data, std::size_t offset, T value) {
    static_assert(std::is_unsigned_v<T>);
    if (offset > data.size() || sizeof(T) > data.size() - offset)
        throw std::runtime_error("Truncated binary destination");
    for (std::size_t i = 0; i < sizeof(T); ++i) data[offset + i] = std::uint8_t(value >> (i * 8));
}
}
