// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

// Each channel is a product of the selected inputs, shared by D3D9 and the
// portable single-texture shader. Only these combinations are used by 3G.
namespace Matrix::Render {
enum Term { Diffuse = 1, TextureSample = 2, Factor = 4 };
struct Modulation {
    int rgb, alpha;
    int secondRGB{}; // Optional second multiply in the original stage order.
};
namespace TextureStages {
constexpr Modulation Plain{TextureSample, TextureSample};
constexpr Modulation Sprite{TextureSample | Diffuse, TextureSample | Diffuse};
constexpr Modulation Tinted{TextureSample | Factor, TextureSample | Factor};
constexpr Modulation Faded{TextureSample, TextureSample | Factor};
constexpr Modulation Terrain{TextureSample | Diffuse, Diffuse};
constexpr Modulation Lit{TextureSample | Diffuse, TextureSample};
constexpr Modulation TintedLit{TextureSample | Diffuse, TextureSample, Factor};
constexpr Modulation TintedTerrain{TextureSample | Factor, TextureSample | Factor, Diffuse};
constexpr Modulation ShadowMask{Factor, TextureSample};
constexpr Modulation ProjectedShadow{Factor, TextureSample | Factor};
} // namespace TextureStages
} // namespace Matrix::Render
