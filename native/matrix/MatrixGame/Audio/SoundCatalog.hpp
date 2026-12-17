#pragma once
#include "SoundDefinitions.hpp"
#include "CBlockPar.hpp"
#include <map>
#include <string_view>

namespace Matrix::Audio {
struct SoundDefinition {
    std::wstring path; // May be a host resource key such as Sound.ButtonClick.
    float volume0 = 1, volume1 = 1;
    float pan0 = 0, pan1 = 0;
    float attenuation = .002f;
    float ttl = 1E30f, fade = 1000;
    bool loop = false;
    float maxDistanceSquared() const noexcept;
};
// Owns a snapshot, independent of configuration object or package lifetimes.
class SoundCatalog {
    std::map<std::wstring, SoundDefinition, std::less<>> definitions_;
public:
    explicit SoundCatalog(const Base::CBlockPar& sounds);
    const SoundDefinition& get(ESound id) const;
    const SoundDefinition& get(std::wstring_view name) const;
    static std::wstring_view name(ESound id);
    std::size_t size() const noexcept { return definitions_.size(); }
};
}
