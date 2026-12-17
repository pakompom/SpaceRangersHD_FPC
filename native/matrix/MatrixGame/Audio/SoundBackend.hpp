#pragma once
#include <cstdint>
#include <string_view>

namespace Matrix::Audio {
using SoundHandle = std::uintptr_t;
// Internal C++ interface; never passed across the game's host ABI. Backend and
// voices belong to the game thread. A backend must outlive all its voice pools.
class SoundBackend {
public:
    virtual ~SoundBackend() = default;
    virtual SoundHandle create(std::wstring_view path, int group, bool loop) = 0;
    virtual void destroy(SoundHandle sound) noexcept = 0;
    virtual bool play(SoundHandle sound) noexcept = 0;
    virtual bool playing(SoundHandle sound) noexcept = 0;
    virtual void volume(SoundHandle sound, float value) noexcept = 0;
    virtual void pan(SoundHandle sound, float value) noexcept = 0;
};
}
