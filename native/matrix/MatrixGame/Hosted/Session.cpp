// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Session.hpp"
#include "HostServices.hpp"

#include "MatrixGame.h"
#include "MatrixFormGame.hpp"
#include "MatrixMap.hpp"
#include "BattleInput.hpp"
#include "MatrixLogic.hpp"
#include "CFile.hpp"
#include "CReminder.hpp"
#include "input.hpp"
#include "stupid_logger.hpp"
#include "fps_counter.hpp"
#include <MatrixPlatform/Text.hpp>
#include <MatrixPlatform/File.hpp>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <optional>
#include <stdexcept>

MatrixBattleServices* g_RangersInterface = nullptr;
int g_ExitState = 0;

namespace {
void report(MatrixError* error, const char* message) noexcept {
    if (error) std::snprintf(error->message, sizeof(error->message), "%s", message);
}

void reportException(MatrixError* error) noexcept {
    try { throw; }
    catch (const Base::CException& ex) {
        try { report(error, Matrix::Text::toUtf8(ex.Info()).c_str()); }
        catch (...) { report(error, "MatrixGame engine error"); }
    }
    catch (const std::exception& ex) { report(error, ex.what()); }
    catch (...) { report(error, "Unknown MatrixGame error"); }
}

std::wstring nativeText(const RobotChar* text) {
    if (!text) return {};
#ifdef _WIN32
    return text;
#else
    return Matrix::Text::fromUtf16(text);
#endif
}

void validate(const MatrixLaunch* launch) {
    if (!launch || launch->version != MatrixSessionVersion || launch->size != sizeof(MatrixLaunch)
        || launch->settingsSize != sizeof(MatrixBattleSettings))
        throw std::invalid_argument("Incompatible MatrixGame host interface");
    if (!launch->dataRoot || !launch->writeRoot || !launch->map || !*launch->map
        || !launch->settings || !launch->callbacks)
        throw std::invalid_argument("Incomplete MatrixGame launch request");
    const auto& settings = *launch->settings;
    if (settings.m_ResolutionX < Matrix::Host::MinWidth || settings.m_ResolutionY < Matrix::Host::MinHeight ||
        settings.m_ResolutionX > 16384 || settings.m_ResolutionY > 16384)
        throw std::invalid_argument("Unsupported planetary battle dimensions");
    const auto& cb = *launch->callbacks;
    if (!cb.m_SoundCreate || !cb.m_SoundDestroy || !cb.m_SoundPlay || !cb.m_SoundIsPlay ||
        !cb.m_SoundVolume || !cb.m_SoundPan || !cb.m_RangersText || !cb.m_RangersTextClear ||
        !cb.m_ProgressBar || !cb.m_MusicVolumeGet || !cb.m_MusicVolumeSet)
        throw std::invalid_argument("Missing planetary battle callback");
}

// Never allow a host callback to start a second map or destroy a session
// underneath a live call. The game itself remains single-threaded.
std::atomic_flag busy = ATOMIC_FLAG_INIT;
struct Call {
    bool acquired = !busy.test_and_set(std::memory_order_acquire);
    ~Call() { if (acquired) busy.clear(std::memory_order_release); }
};

}

struct MatrixSession {
    MatrixBattleServices callbacks;
    MatrixDisplay output;
    Base::FileEnvironment files;
    std::optional<CFormMatrixGame> form;
    Input::BattleInput input;
    fps_counter<240> fps;
    bool started = false, failed = false;

    MatrixSession(const MatrixLaunch& request, const MatrixDisplay& sinks)
        : callbacks(*request.callbacks), output(sinks),
          files(Matrix::IO::pathFromUtf8(request.dataRoot), Matrix::IO::pathFromUtf8(request.writeRoot),
                std::array<std::filesystem::path, 1>{"DATA/robots.pkg"}), input(sinks.touchScale) {}

    void start(const MatrixLaunch& request) {
        auto map = nativeText(request.map);
        auto language = nativeText(request.language);
        auto briefing = nativeText(request.briefing);
        auto victory = nativeText(request.victory);
        auto defeat = nativeText(request.defeat);
        auto planet = nativeText(request.planet);
        g_ExitState = 0;
        g_RangersInterface = &callbacks;
        started = true;
        CGame::Init(output.target, map.c_str(), request.seed, request.settings,
                    language.empty() ? nullptr : language.c_str(), briefing.c_str(),
                    victory.c_str(), defeat.c_str(), planet.c_str());
        form.emplace();
        FormChange(&*form);
        SETFLAG(g_Flags, GFLAG_APPACTIVE);
        RESETFLAG(g_Flags, GFLAG_EXITLOOP);
    }

    bool close() noexcept {
        const bool ok = !started || CGame::SafeFree();
        form.reset();
        g_RangersInterface = nullptr;
        Input::clear();
        return ok;
    }

    int step(int elapsedMs, int allowEdgeScroll, const Matrix::Input::Event* events, int count) {
        if (elapsedMs < 0 || count < 0 || (count && !events))
            throw std::invalid_argument("Invalid battle step");
        input.process(*form, events, count, elapsedMs, allowEdgeScroll != 0);
        if (FLAG(g_Flags, GFLAG_APPACTIVE) && !FLAG(g_Flags, GFLAG_EXITLOOP | GFLAG_APPCLOSE)) {
            const int rate = FLAG(g_Flags, GFLAG_4SPEED) ? 4 : 1;
            const int delta = std::min(elapsedMs, 100 / rate) * rate;
            lgr.add_ticks(delta);
            Base::SRemindCore::Takt(delta);
            form->Takt(delta);
        }
        if (FLAG(g_Flags, GFLAG_APPCLOSE)) return 0;
        return FLAG(g_Flags, GFLAG_EXITLOOP) ? g_ExitState : MatrixRunning;
    }

    void draw(const MatrixRenderTarget& target) {
        if (!FLAG(g_Flags, GFLAG_APPACTIVE) || FLAG(g_Flags, GFLAG_EXITLOOP | GFLAG_APPCLOSE)) return;
        const bool restored = Matrix::Render::beginFrame(target);
        try {
            if (restored) g_MatrixMap->RestoreGeneratedTextures();
            form->Draw();
        } catch (...) {
            try { Matrix::Render::endFrame(); } catch (...) {}
            throw;
        }
        Matrix::Render::endFrame();
        input.frameDrawn();
        fps++;
        g_DrawFPS = int(fps.count());
    }
};

namespace {
std::optional<MatrixSession> active;

bool valid(MatrixSession* session, const Call& call, MatrixError* error) noexcept {
    if (call.acquired && active && session == &*active) return true;
    report(error, "Inactive or busy planetary battle");
    return false;
}
}

namespace Matrix::Host {
bool validateLaunch(const MatrixLaunch* launch, MatrixError* error) noexcept {
    try { validate(launch); return true; }
    catch (...) { reportException(error); return false; }
}

bool supportsCursor() noexcept { return active && active->output.cursor; }
bool setCursor(const Matrix::Input::CursorSheet* sheet, int frame) noexcept {
    return supportsCursor() && active->output.cursor(active->output.context, sheet, frame);
}
void screenshot() noexcept {
    if (active && active->output.screenshot) active->output.screenshot(active->output.context);
}
}

MatrixSession* MATRIX_ENTRY matrix_session_begin(const MatrixLaunch* launch, const MatrixDisplay* output, MatrixError* error) noexcept {
    Call call;
    if (!call.acquired || active) {
        report(error, "A planetary battle is already active");
        return nullptr;
    }
    if (!Matrix::Host::validateLaunch(launch, error)) return nullptr;
    try {
        if (!output) throw std::invalid_argument("Missing battle output");
        active.emplace(*launch, *output);
        active->start(*launch);
        return &*active;
    } catch (...) {
        reportException(error);
        if (active) active->close();
        active.reset();
        return nullptr;
    }
}

int MATRIX_ENTRY matrix_session_step(MatrixSession* session, int elapsedMs, int allowEdgeScroll,
                                     const Matrix::Input::Event* events, int count, MatrixError* error) noexcept {
    Call call;
    if (!valid(session, call, error)) return MatrixFailure;
    try {
        if (session->failed) throw std::runtime_error("Battle failed previously");
        return session->step(elapsedMs, allowEdgeScroll, events, count);
    } catch (...) {
        session->failed = true;
        reportException(error);
        return MatrixFailure;
    }
}

int MATRIX_ENTRY matrix_session_draw(MatrixSession* session, const MatrixRenderTarget* target, MatrixError* error) noexcept {
    Call call;
    if (!valid(session, call, error)) return MatrixFailure;
    try {
        if (!target || session->failed) throw std::runtime_error("Cannot draw planetary battle");
        session->draw(*target);
        return 0;
    } catch (...) {
        session->failed = true;
        reportException(error);
        return MatrixFailure;
    }
}

int MATRIX_ENTRY matrix_session_end(MatrixSession* session, MatrixBattleStats* stats, MatrixError* error) noexcept {
    Call call;
    if (!valid(session, call, error)) return MatrixFailure;
    bool ok = true;
    if (stats) {
        *stats = {};
        try { if (!session->failed) CGame::SaveResult(stats); }
        catch (...) { reportException(error); ok = false; }
    }
    if (!session->close() && ok) {
        report(error, "Error releasing planetary battle resources");
        ok = false;
    }
    active.reset();
    return ok ? 0 : MatrixFailure;
}
