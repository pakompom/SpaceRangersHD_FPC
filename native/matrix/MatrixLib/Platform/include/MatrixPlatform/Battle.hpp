// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include <MatrixPlatform/Export.hpp>
#include <cstddef>
#include <cstdint>
#include <type_traits>

#ifdef _WIN32
using RobotChar = wchar_t;
#else
using RobotChar = char16_t;
#endif
using RobotSoundHandle = std::uintptr_t;
// Host strings are UTF-16 code units on every platform, never native UTF-32.
static_assert(sizeof(RobotChar) == 2);

// Hosted battles borrow the display and audio device. The host chooses
// presentation, gamma and multisampling separately from the scene settings.
struct MatrixBattleSettings {
    bool m_ShowStencilShadows;
    bool m_ShowProjShadows;
    bool m_IzvratMS;
    bool m_LandTexturesGloss;
    bool m_ObjTexturesGloss;
    bool m_SoftwareCursor;
    std::uint8_t m_SkyBox;
    std::uint8_t m_RobotShadow;
    int m_ResolutionX;
    int m_ResolutionY;
    int m_AFDegree;
    float m_MaxDistance;

    static constexpr MatrixBattleSettings generate_default_settings() {
        MatrixBattleSettings settings{};
        settings.m_ShowStencilShadows = settings.m_ShowProjShadows = true;
        settings.m_LandTexturesGloss = settings.m_ObjTexturesGloss = true;
        settings.m_SkyBox = 2;
        settings.m_RobotShadow = 1;
        settings.m_MaxDistance = 1.f;
        return settings;
    }
};

struct MatrixBattleStats {
    int m_Time;
    int m_BuildRobot;
    int m_KillRobot;
    int m_BuildTurret;
    int m_KillTurret;
    int m_KillBuilding;
};

struct MatrixTextRect {
    int left, top, right, bottom;
};

// The rasterizer owns the top-down BGRA pixels until m_RangersTextClear.
// m_Image is an opaque handle. m_Pitch is the row stride in bytes.
struct MatrixTextImage {
    std::uintptr_t m_Image;
    std::uint8_t *m_Buf;
    std::uint32_t m_Pitch;
    int m_SizeX;
    int m_SizeY;
};

struct MatrixBattleServices {
    RobotSoundHandle(MATRIX_CALL *m_SoundCreate)(RobotChar *path, int group, int loop);
    void(MATRIX_CALL *m_SoundDestroy)(RobotSoundHandle id);
    void(MATRIX_CALL *m_SoundPlay)(RobotSoundHandle id);
    int(MATRIX_CALL *m_SoundIsPlay)(RobotSoundHandle id);
    void(MATRIX_CALL *m_SoundVolume)(RobotSoundHandle id, float vol);
    void(MATRIX_CALL *m_SoundPan)(RobotSoundHandle id, float pan);

    void(MATRIX_CALL *m_RangersText)(const RobotChar *text, const RobotChar *font, std::uint32_t color,
                                     int width, int height, int alignX, int alignY, int wrap, int offsetX, int offsetY,
                                     const MatrixTextRect *clip, MatrixTextImage *result);
    void(MATRIX_CALL *m_RangersTextClear)(MatrixTextImage *it);

    // Return zero to stop loading after a close request or host failure.
    int(MATRIX_CALL *m_ProgressBar)(float val);
    float(MATRIX_CALL *m_MusicVolumeGet)(void);
    void(MATRIX_CALL *m_MusicVolumeSet)(float val);
};

static_assert(std::is_standard_layout_v<MatrixBattleSettings>);
static_assert(sizeof(bool) == 1 && sizeof(int) == 4 && sizeof(float) == 4);
static_assert(offsetof(MatrixBattleSettings, m_ResolutionX) == 8);
static_assert(offsetof(MatrixBattleSettings, m_MaxDistance) == 20);
static_assert(sizeof(MatrixBattleSettings) == 24);
static_assert(sizeof(MatrixBattleStats) == 24);
static_assert(sizeof(MatrixBattleServices) == 11 * sizeof(void*));
static_assert(sizeof(MatrixTextRect) == 16);
static_assert(offsetof(MatrixTextImage, m_Buf) == sizeof(void*));
static_assert(offsetof(MatrixTextImage, m_Pitch) == 2 * sizeof(void*));
