#pragma once
#include "SoundBackend.hpp"
#include <MatrixPlatform/Battle.hpp>

namespace Matrix::Audio {
// Copies the callback addresses; never depends on a mutable global interface
// pointer. The host/module providing these functions must outlive this adapter.
class HostSoundBackend final : public SoundBackend {
    struct Callbacks {
        decltype(MatrixBattleServices::m_SoundCreate) create;
        decltype(MatrixBattleServices::m_SoundDestroy) destroy;
        decltype(MatrixBattleServices::m_SoundPlay) play;
        decltype(MatrixBattleServices::m_SoundIsPlay) playing;
        decltype(MatrixBattleServices::m_SoundVolume) volume;
        decltype(MatrixBattleServices::m_SoundPan) pan;
    } callbacks_;
    explicit HostSoundBackend(Callbacks callbacks);
public:
    // The DLL and hosted tables have the same sound functions at different offsets.
    template<class Services>
    explicit HostSoundBackend(const Services& host)
        : HostSoundBackend(Callbacks{host.m_SoundCreate, host.m_SoundDestroy, host.m_SoundPlay,
                                     host.m_SoundIsPlay, host.m_SoundVolume, host.m_SoundPan}) {}
    SoundHandle create(std::wstring_view path, int group, bool loop) override;
    void destroy(SoundHandle sound) noexcept override;
    bool play(SoundHandle sound) noexcept override;
    bool playing(SoundHandle sound) noexcept override;
    void volume(SoundHandle sound, float value) noexcept override;
    void pan(SoundHandle sound, float value) noexcept override;
};
}
