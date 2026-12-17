// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include <bit>
#include <cstdint>
#include <cstring>
#include <span>
#include <stdexcept>
#include <type_traits>

// Within a map byte column, a strip of 16-bit indices can be followed by
// unaligned 32-bit values. Read those as values, never as references into it.
class MapReader {
    std::span<const std::uint8_t> data_;

public:
    explicit MapReader(std::span<const std::uint8_t> bytes) : data_(bytes) {}

    std::size_t remaining() const { return data_.size(); }

    const std::uint8_t *take(std::size_t count) {
        if (count > remaining())
            throw std::runtime_error("Truncated map geometry");
        const auto *p = data_.data();
        data_ = data_.subspan(count);
        return p;
    }

    template<class T>
    T read() {
        static_assert(std::endian::native == std::endian::little);
        static_assert(std::is_trivially_copyable_v<T>);
        T value;
        std::memcpy(&value, take(sizeof(T)), sizeof(T));
        return value;
    }
};
