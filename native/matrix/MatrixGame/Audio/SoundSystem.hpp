#pragma once
#include "VoicePool.hpp"
#include "SpatialSound.hpp"
#include <map>
#include <optional>
#include <vector>

namespace Matrix::Audio {
// Game sound policy, independent of the map, graphics API, and audio device.
// Owns definitions, channels, ambient timing, and position buckets for one run.
class SoundSystem {
    struct Ambient {
        std::optional<ESound> kind;
        std::uint32_t id = SOUND_ID_EMPTY;
        SoundDefinition definition;
        float remaining, fadeRemaining;
    };
    SoundCatalog catalog_;
    VoicePool voices_;
    Listener listener_{};
    std::map<std::uint32_t, std::vector<Ambient>> ambient_;
    std::int64_t positionTime_ = 0, collectTime_ = 0;
    void add(const SoundDefinition& definition, std::optional<ESound> kind, Position position,
             ESoundLayer layer, ESoundInterruptFlag interrupt);
public:
    SoundSystem(SoundBackend& backend, const Base::CBlockPar& sounds) : catalog_(sounds), voices_(backend) {}
    SoundSystem(const SoundSystem&) = delete;
    SoundSystem& operator=(const SoundSystem&) = delete;
    const SoundCatalog& catalog() const noexcept { return catalog_; }
    void listener(Listener listener) noexcept { listener_ = listener; }
    std::uint32_t play(const SoundDefinition& definition, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t play(ESound sound, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t play(ESound sound, float volume, float pan, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t playAt(const SoundDefinition& definition, Position position, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t playAt(ESound sound, Position position, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t continueAt(std::uint32_t id, ESound sound, Position position, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    std::uint32_t changePosition(std::uint32_t id, ESound sound, Position position);
    void add(ESound sound, Position position, ESoundLayer layer = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    // Legacy raw/named positional one-shots follow the listener until finished;
    // they do not use the enum-based ambient TTL/renewal policy.
    void addOneShot(SoundDefinition definition, Position position);
    bool playing(std::uint32_t id) noexcept { return voices_.playing(id); }
    void stop(std::uint32_t id) noexcept { voices_.stop(id); }
    void stopLayer(ESoundLayer layer) noexcept { voices_.stopLayer(layer); }
    void clear() noexcept;
    // Game time, not wall clock. Returns true when the 1-second collection ran.
    bool advance(std::int64_t gameTimeMs);
    std::size_t activeCount() const noexcept { return voices_.activeCount(); }
    std::size_t positionCount() const noexcept { return ambient_.size(); }
    void saveLog() const;
};
}
