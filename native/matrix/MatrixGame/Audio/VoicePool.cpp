#include "VoicePool.hpp"
#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>

namespace Matrix::Audio {
namespace {
bool validLevels(float volume, float pan) noexcept { return std::isfinite(volume) && std::isfinite(pan); }
}
VoicePool::Voice* VoicePool::find(std::uint32_t id) noexcept {
    if (id != SOUND_ID_EMPTY) for (auto& voice : voices_) if (voice.id == id && voice.handle) return &voice;
    return nullptr;
}
void VoicePool::release(Voice& voice) noexcept {
    const auto handle = voice.handle;
    voice = {}; // Detach ownership before entering the host callback.
    if (handle) backend_.destroy(handle);
}
std::uint32_t VoicePool::allocateId() noexcept {
    for (;;) {
        const auto id = nextId_++;
        if (id != SOUND_ID_EMPTY && !find(id)) return id;
    }
}
std::uint32_t VoicePool::play(std::wstring_view path, bool loop, float volume, float pan,
                              ESoundLayer layer, ESoundInterruptFlag interrupt) {
    if (path.empty() || !validLevels(volume, pan) || volume < 0.00001f ||
        layer < SL_ALL || layer >= SL_COUNT || (interrupt != SEF_INTERRUPT && interrupt != SEF_SKIP)) return SOUND_ID_EMPTY;
    collect();
    Voice* target = nullptr;
    if (layer != SL_ALL) for (auto& voice : voices_) if (voice.handle && voice.layer == layer) {
        if (interrupt == SEF_SKIP) return SOUND_ID_EMPTY;
        target = &voice;
        break;
    }
    if (!target) for (auto& voice : voices_) if (!voice.handle) { target = &voice; break; }
    if (!target) target = &*std::min_element(voices_.begin(), voices_.end(),
        [](const Voice& a, const Voice& b) { return a.volume < b.volume; });

    const int group = nextGroup_;
    nextGroup_ = nextGroup_ == std::numeric_limits<int>::max() ? 0 : nextGroup_ + 1;
    const auto handle = backend_.create(path, group, loop);
    if (!handle) return SOUND_ID_EMPTY;
    volume = std::clamp(volume, 0.0f, 1.0f);
    pan = std::clamp(pan, -1.0f, 1.0f);
    backend_.pan(handle, pan);
    backend_.volume(handle, volume);
    if (!backend_.play(handle)) { backend_.destroy(handle); return SOUND_ID_EMPTY; }
    const auto id = allocateId();
    release(*target);
    *target = {handle, id, volume, pan, layer};
    return id;
}
bool VoicePool::playing(std::uint32_t id) noexcept {
    if (auto* voice = find(id)) {
        if (backend_.playing(voice->handle)) return true;
        release(*voice);
    }
    return false;
}
bool VoicePool::update(std::uint32_t id, float volume, float pan) noexcept {
    if (!validLevels(volume, pan)) return false;
    if (!playing(id)) return false;
    auto& voice = *find(id);
    voice.volume = std::clamp(volume, 0.0f, 1.0f);
    voice.pan = std::clamp(pan, -1.0f, 1.0f);
    backend_.pan(voice.handle, voice.pan);
    backend_.volume(voice.handle, voice.volume);
    return true;
}
void VoicePool::stop(std::uint32_t id) noexcept { if (auto* voice = find(id)) release(*voice); }
void VoicePool::stopLayer(ESoundLayer layer) noexcept {
    if (layer <= SL_ALL || layer >= SL_COUNT) return;
    for (auto& voice : voices_) if (voice.layer == layer) release(voice);
}
void VoicePool::collect() noexcept {
    for (auto& voice : voices_) if (voice.handle && !backend_.playing(voice.handle)) release(voice);
}
void VoicePool::clear() noexcept { for (auto& voice : voices_) release(voice); }
std::size_t VoicePool::activeCount() const noexcept {
    return std::count_if(voices_.begin(), voices_.end(), [](const Voice& voice) { return voice.handle != 0; });
}
}
