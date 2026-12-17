// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include "Draw.hpp"
#include "TextureStages.hpp"

namespace Matrix::Render {
constexpr unsigned MaxTextures = 6;
constexpr int WhiteAlpha = 7; // Sentinel shared with surface_fs, mirror_fs and skin_fs.
enum class Program {
    Combiner, Modulate, Surface, Skin, Volume, Mesh, Paint, Mirror, Backlit, Props, Count
};

// Bit flags shared with skin_fs.
enum SkinLayer { Gloss = 1, TeamPaint = 2, Backlight = 4 };

constexpr bool meshProgram(Program program) {
    return program == Program::Mesh || program == Program::Paint ||
           program == Program::Mirror || program == Program::Backlit;
}

struct MaterialPlan {
    Program program = Program::Combiner;
    int rgb{}, alpha{};
    SurfaceMode surface{};
    int layers{}, opacity{}; // Alpha override: 1..6 = texture slot + 1, 7 = white.

    unsigned slots(bool cutout = false) const {
        if (program == Program::Modulate || program == Program::Mesh) return 1;
        if (program == Program::Paint || (program == Program::Mirror && cutout)) return 3;
        if (program == Program::Surface || program == Program::Mirror) return 4;
        return MaxTextures;
    }
    bool samples(unsigned slot, unsigned stages) const {
        if (program == Program::Modulate || program == Program::Mesh) return (rgb | alpha) & TextureSample;
        if (layers) {
            unsigned colors = 1 + ((layers & Gloss) ? 2 : 0) + !!(layers & TeamPaint) + ((layers & Backlight) ? 2 : 0);
            return slot < colors || opacity == int(slot + 1);
        }
        if (surface == SurfaceMode::Macro) return slot < 2 || opacity == int(slot + 1);
        if (surface != SurfaceMode::None && slot >= 2)
            return surface == SurfaceMode::MacroGloss || (slot == 2 &&
                    (surface == SurfaceMode::Shore || surface == SurfaceMode::Reflection ||
                     surface == SurfaceMode::TerrainGloss || surface == SurfaceMode::Glow));
        return slot < stages;
    }
};

struct DrawState;
MaterialPlan classify(const DrawState& state, unsigned count);
MaterialPlan specialize(const DrawState& state, unsigned count, bool alphaTest);
bool translatedUV(const DrawState& state, unsigned stage);
} // namespace Matrix::Render
