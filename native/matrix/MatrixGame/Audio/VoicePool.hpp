#pragma once
#include "SoundBackend.hpp"
#include "SoundDefinitions.hpp"
#include <array>
#include <span>

namespace Matrix::Audio {
class VoicePool {
public:
    static constexpr std::size_t capacity = 16;
    struct Voice {
        SoundHandle handle = 0;
        std::uint32_t id = SOUND_ID_EMPTY;
        float volume = 0, pan = 0;
        ESoundLayer layer = SL_ALL;
    };
    explicit VoicePool(SoundBackend& backend) : backend_(backend) {}
    ~VoicePool() { clear(); }
    VoicePool(const VoicePool&) = delete;
    VoicePool& operator=(const VoicePool&) = delete;
    std::uint32_t play(std::wstring_view path, bool loop, float volume, float pan,
                       ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    bool playing(std::uint32_t id) noexcept;
    bool update(std::uint32_t id, float volume, float pan) noexcept;
    void stop(std::uint32_t id) noexcept;
    void stopLayer(ESoundLayer layer) noexcept;
    void collect() noexcept;
    void clear() noexcept;
    std::size_t activeCount() const noexcept;
    std::span<const Voice> voices() const noexcept { return voices_; }
private:
    SoundBackend& backend_;
    std::array<Voice, capacity> voices_{};
    std::uint32_t nextId_ = 0;
    int nextGroup_ = 0;
    Voice* find(std::uint32_t id) noexcept;
    void release(Voice& voice) noexcept;
    std::uint32_t allocateId() noexcept;
};
}
