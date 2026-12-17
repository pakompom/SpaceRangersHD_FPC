// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version; see LICENSE.
#include "SoundSystem.hpp"
#include "DiagnosticFile.hpp"
#include "random.hpp"
#include <algorithm>
#include <sstream>

namespace Matrix::Audio {
std::uint32_t SoundSystem::play(const SoundDefinition& definition, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    const float volume = definition.volume0 + static_cast<float>(RND(0, 1)) * (definition.volume1 - definition.volume0);
    const float pan = definition.pan0 + static_cast<float>(RND(0, 1)) * (definition.pan1 - definition.pan0);
    return voices_.play(definition.path, definition.loop, volume, pan, layer, interrupt);
}
std::uint32_t SoundSystem::play(ESound sound, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    return play(catalog_.get(sound), layer, interrupt);
}
std::uint32_t SoundSystem::play(ESound sound, float volume, float pan, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    const auto& definition = catalog_.get(sound);
    return voices_.play(definition.path, definition.loop, volume, pan, layer, interrupt);
}
std::uint32_t SoundSystem::playAt(const SoundDefinition& definition, Position position, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    const auto levels = spatialLevels(listener_, position, definition);
    return voices_.play(definition.path, definition.loop, levels.volume, levels.pan, layer, interrupt);
}
std::uint32_t SoundSystem::playAt(ESound sound, Position position, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    return playAt(catalog_.get(sound), position, layer, interrupt);
}
std::uint32_t SoundSystem::changePosition(std::uint32_t id, ESound sound, Position position) {
    const auto levels = spatialLevels(listener_, position, catalog_.get(sound));
    return voices_.update(id, levels.volume, levels.pan) ? id : SOUND_ID_EMPTY;
}
std::uint32_t SoundSystem::continueAt(std::uint32_t id, ESound sound, Position position, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    if (changePosition(id, sound, position) != SOUND_ID_EMPTY) return id;
    return playAt(sound, position, layer, interrupt);
}
void SoundSystem::add(ESound sound, Position position, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    add(catalog_.get(sound), sound, position, layer, interrupt);
}
void SoundSystem::addOneShot(SoundDefinition definition, Position position) {
    definition.loop = false;
    add(definition, std::nullopt, position, SL_ALL, SEF_INTERRUPT);
}
void SoundSystem::add(const SoundDefinition& definition, std::optional<ESound> kind, Position position,
                      ESoundLayer layer, ESoundInterruptFlag interrupt) {
    if (!finite(position)) return;
    const auto key = soundPositionKey(position);
    auto& bucket = ambient_[key];
    std::erase_if(bucket, [&](const Ambient& sound) { return !voices_.playing(sound.id); });
    auto previous = bucket.end();
    if (kind) previous = std::find_if(bucket.begin(), bucket.end(), [&](const Ambient& sound) { return sound.kind == kind; });
    if (previous != bucket.end() && interrupt == SEF_SKIP) {
        previous->remaining = definition.ttl;
        previous->fadeRemaining = definition.fade;
        return;
    }
    const auto oldId = previous != bucket.end() ? previous->id : SOUND_ID_EMPTY;
    // Prepare allocations before creating a voice, so an allocation failure
    // cannot leave an untracked looping ambient sound.
    Ambient entry{kind, SOUND_ID_EMPTY, definition, definition.ttl, definition.fade};
    bucket.reserve(bucket.size() + 1);
    entry.id = playAt(definition, position, layer, interrupt);
    if (entry.id == SOUND_ID_EMPTY) { if (bucket.empty()) ambient_.erase(key); return; }
    if (oldId != SOUND_ID_EMPTY) {
        voices_.stop(oldId);
        std::erase_if(bucket, [&](const Ambient& sound) { return sound.id == oldId; });
    }
    bucket.push_back(std::move(entry));
}
void SoundSystem::clear() noexcept {
    voices_.clear();
    ambient_.clear();
    // This may be called mid-battle. Preserve the clock so the next new sound
    // is not aged from time zero; a new SoundSystem owns a new run's clock.
}
bool SoundSystem::advance(std::int64_t now) {
    // A new map or explicit time reset must not age previous-frame timers.
    if (now < 0) return false;
    if (now < positionTime_ || now < collectTime_) { positionTime_ = collectTime_ = now; return false; }
    if (now - positionTime_ >= 100) {
        const float elapsed = static_cast<float>(std::min<std::int64_t>(now - positionTime_, 1000));
        positionTime_ = now;
        for (auto cell = ambient_.begin(); cell != ambient_.end();) {
            const auto position = soundCellPosition(cell->first);
            std::erase_if(cell->second, [&](Ambient& sound) {
                if (!voices_.playing(sound.id)) return true;
                float fade = 1;
                if (sound.kind) {
                    const float remainder = std::max(0.0f, elapsed - sound.remaining);
                    sound.remaining = std::max(0.0f, sound.remaining - elapsed);
                    if (sound.remaining == 0) {
                        sound.fadeRemaining = std::max(0.0f, sound.fadeRemaining - remainder);
                        if (sound.fadeRemaining == 0 || sound.definition.fade == 0) { voices_.stop(sound.id); return true; }
                        fade = sound.fadeRemaining / sound.definition.fade;
                    }
                }
                const auto levels = spatialLevels(listener_, position, sound.definition);
                const float volume = levels.volume * fade;
                if (volume < .00001f) { voices_.stop(sound.id); return true; }
                return !voices_.update(sound.id, volume, levels.pan);
            });
            if (cell->second.empty()) cell = ambient_.erase(cell); else ++cell;
        }
    }
    if (now - collectTime_ < 1000) return false;
    collectTime_ = now;
    voices_.collect();
    return true;
}
void SoundSystem::saveLog() const {
    std::ostringstream out;
    out << "Sounds:\n";
    for (const auto& voice : voices_.voices()) if (voice.handle)
        out << "id:" << voice.id << ", host:" << voice.handle << ", volume:" << voice.volume << ", pan:" << voice.pan << '\n';
    Base::WriteDiagnosticFile("log_sounds.txt", out.str());
}
}
