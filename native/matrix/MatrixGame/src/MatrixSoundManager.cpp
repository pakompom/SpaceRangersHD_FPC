// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version; see LICENSE.
#include "MatrixSoundManager.hpp"
#include "BattleHost.hpp"
#include "MatrixMap.hpp"
#include "SoundSystem.hpp"
#include "HostSoundBackend.hpp"
#include <memory>

namespace {
using namespace Matrix::Audio;
std::unique_ptr<HostSoundBackend> backend;
std::unique_ptr<SoundSystem> sound;
static_assert(soundCellSize == GLOBAL_SCALE * 2);
Position position(const D3DXVECTOR3& value) { return {value.x, value.y, value.z}; }
Listener currentListener() {
    if (!g_MatrixMap) return {};
    return {position(g_MatrixMap->m_Camera.GetFrustumCenter()), position(g_MatrixMap->m_Camera.GetRight())};
}
SoundSystem* positionedSound() {
    if (sound) sound->listener(currentListener());
    return sound.get();
}
SoundDefinition rawSound(const wchar_t* name, float attn, float pan0, float pan1, float vol0, float vol1) {
    SoundDefinition definition;
    if (name) definition.path = name;
    definition.attenuation = attn;
    definition.pan0 = pan0; definition.pan1 = pan1;
    definition.volume0 = vol0; definition.volume1 = vol1;
    return definition;
}
}

void CSound::Init() {
    Clear();
    if (!g_RangersInterface) return;
    auto nextBackend = std::make_unique<HostSoundBackend>(*g_RangersInterface);
    auto nextSound = std::make_unique<SoundSystem>(*nextBackend, *g_MatrixData->BlockGet(L"Sounds"));
    backend = std::move(nextBackend);
    sound = std::move(nextSound);
}
void CSound::Clear() noexcept { sound.reset(); backend.reset(); }
void CSound::SureLoaded(ESound snd) { if (sound) sound->catalog().get(snd); }
bool CSound::IsSoundPlay(uint32_t id) { return sound && sound->playing(id); }
void CSound::LayerOff(ESoundLayer layer) { if (sound) sound->stopLayer(layer); }
void CSound::StopPlay(uint32_t id) { if (sound) sound->stop(id); }
void CSound::StopPlayAllSounds() { if (sound) sound->clear(); }
float CSound::GetSoundMaxDistSQ(ESound snd) { return sound ? sound->catalog().get(snd).maxDistanceSquared() : 0; }
uint32_t CSound::Play(ESound snd, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    return sound ? sound->play(snd, layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(ESound snd, float volume, float pan, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    return sound ? sound->play(snd, volume, pan, layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(const wchar_t* name, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    return sound && name ? sound->play(sound->catalog().get(name), layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(const wchar_t* name, const D3DXVECTOR3& pos, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    auto* audio = positionedSound();
    return audio && name ? audio->playAt(audio->catalog().get(name), position(pos), layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(ESound snd, const D3DXVECTOR3& pos, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    auto* audio = positionedSound();
    return audio ? audio->playAt(snd, position(pos), layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(const D3DXVECTOR3& pos, float attn, float pan0, float pan1, float vol0, float vol1, const wchar_t* name) {
    auto* audio = positionedSound();
    return audio ? audio->playAt(rawSound(name, attn, pan0, pan1, vol0, vol1), position(pos)) : SOUND_ID_EMPTY;
}
uint32_t CSound::Play(uint32_t id, ESound snd, const D3DXVECTOR3& pos, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    auto* audio = positionedSound();
    return audio ? audio->continueAt(id, snd, position(pos), layer, interrupt) : SOUND_ID_EMPTY;
}
uint32_t CSound::ChangePos(uint32_t id, ESound snd, const D3DXVECTOR3& pos) {
    auto* audio = positionedSound();
    return audio ? audio->changePosition(id, snd, position(pos)) : SOUND_ID_EMPTY;
}
void CSound::CalcPanVol(const D3DXVECTOR3& pos, float attn, float pan0, float pan1, float vol0, float vol1, float* pan, float* volume) {
    const auto levels = spatialLevels(currentListener(), position(pos), rawSound(nullptr, attn, pan0, pan1, vol0, vol1));
    if (pan) *pan = levels.pan;
    if (volume) *volume = levels.volume;
}
uint32_t CSound::Pos2Key(const D3DXVECTOR3& pos) { return soundPositionKey(position(pos)); }
void CSound::AddSound(ESound snd, const D3DXVECTOR3& pos, ESoundLayer layer, ESoundInterruptFlag interrupt) {
    if (auto* audio = positionedSound()) audio->add(snd, position(pos), layer, interrupt);
}
void CSound::AddSound(const wchar_t* name, const D3DXVECTOR3& pos) {
    if (auto* audio = positionedSound(); audio && name) audio->addOneShot(audio->catalog().get(name), position(pos));
}
void CSound::AddSound(const D3DXVECTOR3& pos, float attn, float pan0, float pan1, float vol0, float vol1, const wchar_t* name) {
    if (auto* audio = positionedSound()) audio->addOneShot(rawSound(name, attn, pan0, pan1, vol0, vol1), position(pos));
}
void CSound::Takt() {
    auto* audio = positionedSound();
    if (audio && g_MatrixMap && audio->advance(g_MatrixMap->GetTime()) && FLAG(g_Config.m_DIFlags, DI_ACTIVESOUNDS))
        g_MatrixMap->m_DI.T(L"Active sounds: ", std::to_wstring(audio->activeCount()).c_str());
}
void CSound::SaveSoundLog() { if (sound) sound->saveLog(); }
