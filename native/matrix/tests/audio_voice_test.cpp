#include "Test.hpp"
#include "SoundTestBackend.hpp"
#include "VoicePool.hpp"
#include "HostSoundBackend.hpp"
#include <MatrixPlatform/Text.hpp>
#include <limits>

namespace {
SoundTestBackend* host = nullptr;
RobotSoundHandle MATRIX_CALL create(RobotChar* path, int group, int loop) {
    const std::u16string units(path, path + std::char_traits<RobotChar>::length(path));
    path[0] = 'X'; // Must affect only the adapter's private copy.
    return host->create(Matrix::Text::fromUtf16(units), group, loop != 0);
}
void MATRIX_CALL destroy(RobotSoundHandle sound) { host->destroy(sound); }
void MATRIX_CALL play(RobotSoundHandle sound) { host->play(sound); }
int MATRIX_CALL playing(RobotSoundHandle sound) { return host->playing(sound); }
void MATRIX_CALL volume(RobotSoundHandle sound, float value) { host->volume(sound, value); }
void MATRIX_CALL pan(RobotSoundHandle sound, float value) { host->pan(sound, value); }
}
int main() {
    using namespace Matrix::Audio;
    SoundTestBackend backend;
    {
        VoicePool voices(backend);
        CHECK(!voices.playing(SOUND_ID_EMPTY));
        voices.stop(SOUND_ID_EMPTY); voices.clear();
        const auto first = voices.play(L"one", false, .5f, 0, SL_INTERFACE);
        CHECK(first != SOUND_ID_EMPTY && voices.playing(first));
        CHECK(voices.play(L"skip", false, .5f, 0, SL_INTERFACE, SEF_SKIP) == SOUND_ID_EMPTY);
        CHECK(backend.records.size() == 1);
        const auto replacement = voices.play(L"two", true, .7f, 0, SL_INTERFACE);
        CHECK(replacement != first && backend.records.size() == 1 && backend.destroyed.size() == 1);
        voices.stop(first); // A stale layer/id cannot affect its replacement.
        CHECK(voices.playing(replacement));
        voices.stopLayer(SL_INTERFACE);
        CHECK(backend.records.empty());
        CHECK(voices.activeCount() == 0);
        const auto quiet = voices.play(L"quiet", false, .01f, 0);
        for (std::size_t i = 1; i < VoicePool::capacity; ++i) voices.play(L"loud", false, .8f, 0);
        CHECK(voices.activeCount() == 16);
        backend.failCreate = true;
        CHECK(voices.play(L"missing", false, 1, 0) == SOUND_ID_EMPTY);
        CHECK(voices.playing(quiet));
        backend.failCreate = false; backend.failPlay = true;
        CHECK(voices.play(L"unplayable", false, 1, 0) == SOUND_ID_EMPTY);
        CHECK(voices.playing(quiet) && backend.records.size() == 16);
        backend.failPlay = false;
        const auto newest = voices.play(L"new", false, .6f, 0);
        CHECK(!voices.playing(quiet) && voices.playing(newest));
        CHECK(voices.update(newest, 2, -2));
        const auto record = backend.records.rbegin()->second;
        CHECK(record.volume == 1 && record.pan == -1);
        CHECK(!voices.update(newest, std::numeric_limits<float>::quiet_NaN(), 0));
        CHECK(voices.play(L"muted", false, 0, 0) == SOUND_ID_EMPTY);
        CHECK(voices.play(L"bad", false, 1, std::numeric_limits<float>::infinity()) == SOUND_ID_EMPTY);
        backend.records.rbegin()->second.playing = false;
        voices.collect();
        CHECK(!voices.playing(newest) && voices.activeCount() == 15);
        voices.clear(); voices.clear();
        CHECK(backend.records.empty());
        voices.play(L"destructor", true, .5f, 0);
    }
    CHECK(backend.records.empty() && !backend.badHandle);

    host = &backend;
    MatrixBattleServices callbacks{};
    rejects<std::invalid_argument>([&] { HostSoundBackend invalid(callbacks); });
    callbacks.m_SoundCreate = create; callbacks.m_SoundDestroy = destroy;
    callbacks.m_SoundPlay = play; callbacks.m_SoundIsPlay = playing;
    callbacks.m_SoundVolume = volume; callbacks.m_SoundPan = pan;
    {
        HostSoundBackend adapter(callbacks);
        callbacks = {}; // The adapter retained callback addresses, not this table.
        VoicePool voices(adapter);
        const std::wstring path = L"Звук 🤖.wav";
        const auto id = voices.play(path, true, .75f, -.25f);
        CHECK(voices.playing(id));
        CHECK(backend.records.begin()->second.path == path && path.front() == L'З');
        CHECK(backend.records.begin()->second.loop);
        CHECK(backend.records.begin()->first > 0xffffffffULL || sizeof(void*) == 4);
        rejects<std::invalid_argument>([&] { voices.play(std::wstring_view(L"bad\0path", 8), false, 1, 0); });
        CHECK(voices.playing(id) && backend.records.size() == 1);
    }
    CHECK(backend.records.empty() && !backend.badHandle);
}
