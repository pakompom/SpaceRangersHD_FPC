// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include <MatrixPlatform/Battle.hpp>

namespace Base { class CRect; }
using SRobotGameState = MatrixBattleStats;
using SMGDRangersInterfaceText = MatrixTextImage;

#ifdef _WIN32
#include <windows.h>
using RobotInstance = HINSTANCE;
using RobotWindow = HWND;
#else
using RobotInstance = void*;
using RobotWindow = void*;
#endif

struct SRobotsSettings {
    std::uintptr_t FDirect3D;
    std::uintptr_t FD3DDevice;
    // можно менять во время игры
    bool m_ShowStencilShadows;
    bool m_ShowProjShadows;
    bool m_IzvratMS;  // извратный selection объектов

    // нужен рестарт
    bool m_LandTexturesGloss;
    bool m_ObjTexturesGloss;
    bool m_SoftwareCursor;
    std::uint8_t m_SkyBox;       // 0 - none, 1 - dds (low quality), 2 - png (high quality)
    std::uint8_t m_RobotShadow;  // 0 - none, 1 - stencil

    int m_BPP;  // 16, 32
    int m_ResolutionX;
    int m_ResolutionY;
    int m_RefreshRate;  // 0-default

    float m_Brightness;
    float m_Contrast;

    int m_FSAASamples;
    int m_AFDegree;
    float m_MaxDistance;
    bool m_VSync;

    // Remain an aggregate so zero-initialized settings retain their ABI.
    static SRobotsSettings generate_default_settings()
    {
        SRobotsSettings settings{};

        settings.m_ShowStencilShadows = 1;
        settings.m_ShowProjShadows = 1;
        settings.m_IzvratMS = 0;
        settings.m_LandTexturesGloss = 1;
        settings.m_ObjTexturesGloss = 1;
        settings.m_SoftwareCursor = 0;
        settings.m_SkyBox = 2;
        settings.m_RobotShadow = 1;
        settings.m_BPP = 32;
        settings.m_RefreshRate = 0;
        settings.m_Brightness = 0.5;
        settings.m_Contrast = 0.5;
        settings.m_FSAASamples = 0;
        settings.m_AFDegree = 0;
        settings.m_MaxDistance = 1;
        settings.m_VSync = 1;

        return settings;
    }
};

struct SMGDRangersInterface {
    void(MATRIX_CALL *m_Sound)(RobotChar *path);

    RobotSoundHandle(MATRIX_CALL *m_SoundCreate)(RobotChar *path, int group, int loop);
    void(MATRIX_CALL *m_SoundDestroy)(RobotSoundHandle id);
    void(MATRIX_CALL *m_SoundPlay)(RobotSoundHandle id);
    int(MATRIX_CALL *m_SoundIsPlay)(RobotSoundHandle id);
    void(MATRIX_CALL *m_SoundVolume)(RobotSoundHandle id, float vol);
    void(MATRIX_CALL *m_SoundPan)(RobotSoundHandle id, float pan);
    float(MATRIX_CALL *m_SoundGetVolume)(RobotSoundHandle id);
    float(MATRIX_CALL *m_SoundGetPan)(RobotSoundHandle id);

    void(MATRIX_CALL *m_RangersText)(const RobotChar *text, const RobotChar *font, std::uint32_t color, int sizex, int sizey, int alignx, int aligny,
                                   int wordwrap, int smex, int smy, Base::CRect *clipr, SMGDRangersInterfaceText *it);
    void(MATRIX_CALL *m_RangersTextClear)(SMGDRangersInterfaceText *it);

    void(MATRIX_CALL *m_ProgressBar)(float val);

    void(MATRIX_CALL *m_Takt)(void);

    void(MATRIX_CALL *m_Begin)(void);

    float(MATRIX_CALL *m_MusicVolumeGet)(void);
    void(MATRIX_CALL *m_MusicVolumeSet)(float val);
};

// Preserve the x86 host layout and widen only pointer-bearing fields on 64-bit.
static_assert(std::is_standard_layout_v<SRobotsSettings>);
static_assert(offsetof(SRobotsSettings, m_ShowStencilShadows) == 2 * sizeof(void*));
static_assert(offsetof(SRobotsSettings, m_BPP) == 2 * sizeof(void*) + 8);
static_assert(offsetof(SRobotsSettings, m_VSync) == 2 * sizeof(void*) + 44);
static_assert(sizeof(SRobotsSettings) == 2 * sizeof(void*) + 48);
static_assert(sizeof(SMGDRangersInterface) == 16 * sizeof(void*));

enum ESupportError {
    SUPE_OK = 0,
    SUPE_DIRECTX = 1,        // non 9.x DirectX
    SUPE_VIDEODRIVER = 2,    // driver too old
    SUPE_VIDEOHARDWARE = 3,  // video hardware unsupported

};

struct SMGDRobotInterface {
    void(MATRIX_CALL *m_Init)(SMGDRangersInterface *ri);
    void(MATRIX_CALL *m_Deinit)();
    int(MATRIX_CALL *m_Support)();
    int(MATRIX_CALL *m_Run)(RobotInstance hinst, RobotWindow hwnd, RobotChar *map, SRobotsSettings *set, RobotChar *lang, RobotChar *txt_start,
                          RobotChar *txt_win, RobotChar *txt_loss, RobotChar *planet, SRobotGameState *rgs);
};

static_assert(sizeof(SMGDRobotInterface) == 4 * sizeof(void*));

#ifdef MATRIXGAME_EXPORTS
#define MATRIXGAMEDLL_API MATRIX_EXPORT
#else
#define MATRIXGAMEDLL_API MATRIX_IMPORT
#endif

extern "C" {
MATRIXGAMEDLL_API SMGDRobotInterface *MATRIX_ENTRY GetRobotInterface(void);
}

extern SMGDRobotInterface g_RobotInterface;
