// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include "SoundDefinitions.hpp"
#ifdef MATRIX_HOSTED
#include "MatrixMath.hpp"
#else
#include "d3dx9math.h"
#endif

class CSound
{
public:
    static bool IsSoundPlay(uint32_t id);

    static void Init();
    static void Clear() noexcept;
    static void LayerOff(ESoundLayer sl);
    static void SureLoaded(ESound snd);

    static uint32_t Play(ESound snd, ESoundLayer sl = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    static uint32_t Play(ESound snd, float vol, float pan, ESoundLayer sl = SL_ALL, ESoundInterruptFlag interrupt = SEF_INTERRUPT);

    static uint32_t Play(const wchar_t *name, ESoundLayer sl = SL_ALL,
                      ESoundInterruptFlag interrupt = SEF_INTERRUPT);  // name - robots sound
    static uint32_t Play(const wchar_t *name, const D3DXVECTOR3 &pos, ESoundLayer sl = SL_ALL,
                      ESoundInterruptFlag interrupt = SEF_INTERRUPT);  // name - robots sound
    static uint32_t Play(const D3DXVECTOR3 &pos, float attn, float pan0, float pan1, float vol0, float vol1, const wchar_t *name);
    static uint32_t Play(ESound snd, const D3DXVECTOR3 &pos, ESoundLayer sl = SL_ALL,
                      ESoundInterruptFlag interrupt = SEF_INTERRUPT);
    static uint32_t Play(uint32_t id, ESound snd, const D3DXVECTOR3 &pos, ESoundLayer sl = SL_ALL,
                      ESoundInterruptFlag interrupt = SEF_INTERRUPT);  // use only for ambient
    static void StopPlay(uint32_t id);
    static void StopPlayAllSounds();
    static uint32_t ChangePos(uint32_t id, ESound snd, const D3DXVECTOR3 &pos);
    static float GetSoundMaxDistSQ(ESound snd);

    static void CalcPanVol(const D3DXVECTOR3 &pos, float attn, float pan0, float pan1, float vol0, float vol1,
                           float *pan, float *vol);

    static void Takt();

    static void AddSound(ESound snd, const D3DXVECTOR3 &pos, ESoundLayer sl = SL_ALL,
                         ESoundInterruptFlag ifl = SEF_INTERRUPT);  // automatic position

    static void AddSound(const wchar_t *name, const D3DXVECTOR3 &pos);  // automatic position
    static void AddSound(const D3DXVECTOR3 &pos, float attn, float pan0, float pan1, float vol0, float vol1,
                         const wchar_t *name);

    static uint32_t Pos2Key(const D3DXVECTOR3 &pos);

    static void SaveSoundLog();
};
