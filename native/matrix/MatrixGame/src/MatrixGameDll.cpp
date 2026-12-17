// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "MatrixGameDll.hpp"
#include "MatrixFormGame.hpp"
#include "MatrixGame.h"
#include "3g.hpp"
#include "RunGate.hpp"
#include "input.hpp"
#include "CFile.hpp"
#include <MatrixPlatform/Paths.hpp>
#include <optional>
#include <memory>

#include <time.h>
#include <windows.h>

SMGDRobotInterface g_RobotInterface;
SMGDRangersInterface *g_RangersInterface = nullptr;
int g_ExitState = 0;

void __stdcall Init(SMGDRangersInterface *ri) {
    g_RangersInterface = ri;
}

void __stdcall Deinit() {
    g_RangersInterface = NULL;
}

int __stdcall Support() noexcept {
    // A capability probe must not overwrite a graphics object lent by the host.
    const auto release = [](IDirect3D9* object) { object->Release(); };
    std::unique_ptr<IDirect3D9, decltype(release)> probe(Direct3DCreate9(31), release);
    if (!probe) return SUPE_DIRECTX;
    D3DCAPS9 caps{};
    if (D3D_OK != probe->GetDeviceCaps(D3DADAPTER_DEFAULT, D3DDEVTYPE_HAL, &caps)) return SUPE_DIRECTX;
    if (caps.MaxSimultaneousTextures < 2 || caps.MaxTextureWidth < 2048 || caps.MaxTextureHeight < 2048)
        return SUPE_VIDEOHARDWARE;
    return caps.MaxStreams ? SUPE_OK : SUPE_VIDEODRIVER;
}

int __stdcall Run(HINSTANCE hinst, HWND hwnd, wchar *map, SRobotsSettings *settings, wchar *lang, wchar *txt_start,
                  wchar *txt_win, wchar *txt_loss, wchar *planet, SRobotGameState *rgs) noexcept {
    static Matrix::Runtime::RunGate gate;
    if (!rgs) return 100;
    std::optional<Base::FileEnvironment> files;
    std::optional<CFormMatrixGame> form;
    return gate.invoke([&] {
        *rgs = {};
        g_ExitState = 0;
        // The legacy host supplies resources relative to its current directory.
        // Capture that location per run without changing the host's directory.
        const auto output = Matrix::IO::userDirectories("SpaceRangersHD").data;
        std::filesystem::create_directories(output);
        const std::filesystem::path packages[]{"DATA/robots.pkg"};
        files.emplace(std::filesystem::current_path(), output, packages);
        const uint32_t seed = static_cast<uint32_t>(time(nullptr));
        CGame::Init(hinst, hwnd, map, seed, settings, lang, txt_start, txt_win, txt_loss, planet);
        form.emplace();
        CGame::RunGameLoop(&*form);
        CGame::SaveResult(rgs);
        return FLAG(g_Flags, GFLAG_EXITLOOP) ? g_ExitState : 0;
    }, [&] {
        CGame::SafeFree();
        form.reset();
        files.reset();
        Input::clear();
        ClipCursor(nullptr);
    });
}

MATRIXGAMEDLL_API SMGDRobotInterface *__cdecl GetRobotInterface(void) {
    ZeroMemory(&g_RobotInterface, sizeof(SMGDRobotInterface));
    g_RobotInterface.m_Init = &Init;
    g_RobotInterface.m_Deinit = &Deinit;
    g_RobotInterface.m_Support = &Support;
    g_RobotInterface.m_Run = &Run;
    return &g_RobotInterface;
}
