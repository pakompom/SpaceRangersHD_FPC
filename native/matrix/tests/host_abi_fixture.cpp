// Test plugin only. This target deliberately has a different name from the game.
#include "MatrixGameDll.hpp"
#include "RunGate.hpp"
#include "HostSoundBackend.hpp"
#include "VoicePool.hpp"
#include "random.hpp"
#include <optional>
#include <stdexcept>
#include <MatrixPlatform/Text.hpp>

namespace {
SMGDRangersInterface* callbacks = nullptr;
void MATRIX_CALL initialize(SMGDRangersInterface* host) { callbacks = host; }
void MATRIX_CALL finalize() { callbacks = nullptr; }
int MATRIX_CALL support() { return SUPE_OK; }
int MATRIX_CALL run(RobotInstance instance, RobotWindow window, RobotChar* map, SRobotsSettings* settings,
                   RobotChar*, RobotChar*, RobotChar*, RobotChar*, RobotChar*, SRobotGameState* state) {
    static Matrix::Runtime::RunGate gate;
    std::optional<Matrix::Audio::HostSoundBackend> backend;
    std::optional<Matrix::Audio::VoicePool> voices;
    return gate.invoke([&] {
        // Validate the actual function-table ABI, including high pointer bits.
        if (!callbacks || !settings || !state || !map) return 101;
        MatrixRandom::seed(1);
        if (MatrixRandom::Rnd() != 41) return 105;
        if (reinterpret_cast<std::uintptr_t>(instance) != settings->FDirect3D ||
            reinterpret_cast<std::uintptr_t>(window) != settings->FD3DDevice) return 102;
        std::u16string units;
        for (auto* p = map; *p; ++p) units.push_back(static_cast<char16_t>(*p));
        const auto native = Matrix::Text::fromUtf16(units);
        if (native != L"Карта \U0001f916") return 103;
        backend.emplace(*callbacks);
        voices.emplace(*backend);
        const auto id = voices->play(native, true, .75f, -.25f);
        if (!voices->playing(id) || voices->voices().front().handle != settings->FDirect3D) return 104;
        if (settings->m_FSAASamples == -1) throw std::runtime_error("Injected fixture failure");
        callbacks->m_ProgressBar(.5f);
        state->m_Time = 123;
        return 3;
    }, [&] { voices.reset(); backend.reset(); });
}
SMGDRobotInterface api{initialize, finalize, support, run};
}
extern "C" MATRIX_EXPORT SMGDRobotInterface* MATRIX_ENTRY GetRobotInterface() { return &api; }
