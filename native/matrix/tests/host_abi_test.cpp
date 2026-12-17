#include "Test.hpp"
#include "MatrixGameDll.hpp"
#include <MatrixPlatform/SharedLibrary.hpp>
#include <MatrixPlatform/File.hpp>
#include <cstdlib>

namespace {
constexpr std::uintptr_t token = sizeof(void*) == 8 ? std::uintptr_t{0x12345678} << (sizeof(void*) == 8 ? 32 : 0) : 0x12345678;
bool released = false;
float progress = 0;
bool started = false;
float soundVolume = 0, soundPan = 0;
RobotSoundHandle MATRIX_CALL sound(RobotChar* path, int group, int loop) {
    started = false;
    const std::u16string units(path, path + std::char_traits<RobotChar>::length(path));
    return group == 0 && loop == 1 && units == u"Карта \U0001f916" ? token : 0;
}
void MATRIX_CALL destroy(RobotSoundHandle value) { released = value == token; }
void MATRIX_CALL play(RobotSoundHandle value) { started = value == token; }
int MATRIX_CALL playing(RobotSoundHandle value) { return value == token && started; }
void MATRIX_CALL volume(RobotSoundHandle value, float amount) { if (value == token) soundVolume = amount; }
void MATRIX_CALL pan(RobotSoundHandle value, float amount) { if (value == token) soundPan = amount; }
void MATRIX_CALL update(float value) { progress = value; }
}
int main(int argc, char** argv) {
    CHECK(argc == 2);
    for (int iteration = 0; iteration < 2; ++iteration) {
        Matrix::IO::SharedLibrary library(Matrix::IO::pathFromUtf8(argv[1]));
        using Entry = SMGDRobotInterface* (MATRIX_ENTRY*)();
        auto get = library.function<Entry>("GetRobotInterface");
        rejects<std::exception>([&] { library.function<Entry>("MissingEntryPoint"); });
        auto* api = get();
        CHECK(api && api->m_Support() == SUPE_OK);
        SMGDRangersInterface callbacks{};
        callbacks.m_SoundCreate = sound; callbacks.m_SoundDestroy = destroy; callbacks.m_ProgressBar = update;
        callbacks.m_SoundPlay = play; callbacks.m_SoundIsPlay = playing;
        callbacks.m_SoundVolume = volume; callbacks.m_SoundPan = pan;
        api->m_Init(&callbacks);
        auto settings = SRobotsSettings::generate_default_settings();
        CHECK(settings.FDirect3D == 0 && settings.FD3DDevice == 0 && settings.m_ResolutionX == 0);
        settings.FDirect3D = token; settings.FD3DDevice = token + 1;
        std::basic_string<RobotChar> map;
        for (auto c : std::u16string(u"Карта \U0001f916")) map.push_back(static_cast<RobotChar>(c));
        SRobotGameState state{};
        released = false; progress = 0;
        std::srand(1729);
        const auto hostNext = std::rand();
        std::srand(1729);
        CHECK(api->m_Run(reinterpret_cast<RobotInstance>(token), reinterpret_cast<RobotWindow>(token + 1),
            map.data(), &settings, nullptr, nullptr, nullptr, nullptr, nullptr, &state) == 3);
        CHECK(state.m_Time == 123 && released && progress == .5f);
        CHECK(started && soundVolume == .75f && soundPan == -.25f);
        CHECK(std::rand() == hostNext);
        settings.m_FSAASamples = -1; released = false;
        CHECK(api->m_Run(reinterpret_cast<RobotInstance>(token), reinterpret_cast<RobotWindow>(token + 1),
            map.data(), &settings, nullptr, nullptr, nullptr, nullptr, nullptr, &state) == 100);
        CHECK(released); // internal exception was contained and its host resource released
        settings.m_FSAASamples = 0;
        CHECK(api->m_Run(reinterpret_cast<RobotInstance>(token), reinterpret_cast<RobotWindow>(token + 1),
            map.data(), &settings, nullptr, nullptr, nullptr, nullptr, nullptr, &state) == 3);
        api->m_Deinit();
    }
}
