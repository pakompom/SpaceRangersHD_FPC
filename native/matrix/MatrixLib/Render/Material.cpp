// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Backend.hpp"

namespace Matrix::Render {
namespace {
constexpr int Invalid = -1;
// Fold custom stages only when no intermediate clamp or temporary
// register can change the result.
int product(const Stage& stage, unsigned index, bool alpha, int previous) {
    auto term = [&](DWORD arg) -> int {
        switch (arg) {
            case D3DTA_CURRENT: return previous;
            case D3DTA_DIFFUSE: return Diffuse;
            case D3DTA_TEXTURE: return index == 0 ? TextureSample : Invalid;
            case D3DTA_TFACTOR: return Factor;
            default: return Invalid;
        }
    };
    auto op = alpha ? D3DTSS_ALPHAOP : D3DTSS_COLOROP;
    switch (stage[op]) {
        case D3DTOP_DISABLE: return previous;
        case D3DTOP_SELECTARG1: return term(stage[op + 1]);
        case D3DTOP_SELECTARG2: return term(stage[op + 2]);
        case D3DTOP_MODULATE: {
            int a = term(stage[op + 1]), b = term(stage[op + 2]);
            return (a & b) ? Invalid : (a | b);
        }
        default: return Invalid;
    }
}

bool color(const Stage& s, DWORD op, DWORD a, DWORD b = 0) {
    if (s[D3DTSS_COLOROP] != op) return false;
    auto x = s[D3DTSS_COLORARG1], y = s[D3DTSS_COLORARG2];
    if (op == D3DTOP_SELECTARG1) return x == a;
    return (a == x && b == y) || ((op == D3DTOP_MODULATE || op == D3DTOP_ADD) && a == y && b == x);
}

bool glossStages(const DrawState& state, unsigned sum) {
    const auto& s = state.stages;
    return color(s[0], D3DTOP_SELECTARG1, D3DTA_TEXTURE) &&
           color(s[1], D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_CURRENT) &&
           color(s[sum], D3DTOP_ADD, D3DTA_TEMP, D3DTA_CURRENT);
}

// A disabled alpha operation, like SELECT CURRENT, preserves the previous
// result. The direct shaders can also select an unmodified texture alpha.
int alphaSource(const Stage& stage, unsigned index) {
    if (stage[D3DTSS_ALPHAOP] == D3DTOP_DISABLE) return 0;
    if (stage[D3DTSS_ALPHAOP] != D3DTOP_SELECTARG1) return Invalid;
    if (stage[D3DTSS_ALPHAARG1] == D3DTA_CURRENT) return 0;
    return stage[D3DTSS_ALPHAARG1] == D3DTA_TEXTURE ? int(index + 1) : Invalid;
}

int opacitySource(const DrawState& state, int source) {
    if (source > int(MaxTextures) || (source && !state.textures[source - 1])) return WhiteAlpha;
    return source;
}

// TerBotM and TerSurfM share a texture-alpha overlay. The bottom may
// inherit alpha operations from a previous pass. Check the whole suffix
// before omitting its texture reads. Gloss uses the first two stages as
// a temporary and, without a macro layer, tints *after* the saturated add.
MaterialPlan terrainLayers(const DrawState& state, unsigned count) {
    const auto& s = state.stages;
    const unsigned base = count == 3 ? 0 : 2;
    if (base && !glossStages(state, count == 5 ? 3 : 5)) return {};
    int opacity = 0;
    for (unsigned i = count - 1; i > base && !opacity; --i)
        opacity = alphaSource(s[i], i);
    if (opacity == Invalid || (base && opacity)) return {};
    if (count == 5) {
        if (!color(s[2], D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_DIFFUSE) ||
            !color(s[4], D3DTOP_MODULATE, D3DTA_TFACTOR, D3DTA_CURRENT) ||
            product(s[2], 0, true, Diffuse) != (TextureSample | Factor)) return {};
        return {Program::Surface, Factor, Factor, SurfaceMode::TerrainGloss};
    }
    if (!color(s[base + 1], D3DTOP_BLENDTEXTUREALPHA, D3DTA_TEXTURE, D3DTA_CURRENT) ||
        !color(s[base + 2], D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_CURRENT)) return {};
    const int rgb = product(s[base], 0, false, Diffuse);
    const int alpha = product(s[base], 0, true, Diffuse);
    if ((rgb != TextureSample && rgb != (TextureSample | Factor)) ||
        (alpha != TextureSample && alpha != (TextureSample | Factor) && (base || alpha != Diffuse))) return {};
    return {Program::Surface, rgb, alpha, base ? SurfaceMode::MacroGloss : SurfaceMode::Macro,
            0, opacitySource(state, opacity)};
}

// Match the exact color operations used by MatrixSkinManager. Stage state
// is inherited, so also check the source of each blend weight and final alpha.
MaterialPlan skinLayers(const DrawState& state, unsigned count) {
    if (count < 3 || count > 7) return {};
    const auto& s = state.stages;
    const bool gloss = count >= 5;
    const unsigned base = gloss ? 2 : 0;
    if (gloss && !glossStages(state, count - 1)) return {};
    if (!color(s[base], D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_TFACTOR)) return {};
    const bool team = color(s[base + 1], D3DTOP_BLENDCURRENTALPHA, D3DTA_CURRENT, D3DTA_TEXTURE);
    const unsigned lighting = base + 1 + team;
    if (!color(s[lighting], D3DTOP_MODULATE, D3DTA_CURRENT, D3DTA_DIFFUSE)) return {};
    const bool back = count == lighting + 2 + gloss;
    if (back && !color(s[lighting + 1], D3DTOP_BLENDCURRENTALPHA, D3DTA_TEXTURE, D3DTA_CURRENT)) return {};
    if (count != lighting + 1 + back + gloss) return {};

    int alpha = 0;
    for (unsigned i = 0; i < count; ++i) {
        const auto& stage = s[i];
        const bool temp = gloss && i == 1;
        if (stage[D3DTSS_RESULTARG] != (temp ? D3DTA_TEMP : D3DTA_CURRENT)) return {};
        if (stage[D3DTSS_COLOROP] == D3DTOP_BLENDCURRENTALPHA && alpha != int(i)) return {};
        if (temp) continue;
        const int source = alphaSource(stage, i);
        if (source == Invalid) return {};
        if (source) alpha = source;
    }
    const int layers = (gloss ? Gloss : 0) | (team ? TeamPaint : 0) | (back ? Backlight : 0);
    return {Program::Skin, Factor, 0, SurfaceMode::None, layers, opacitySource(state, alpha)};
}
} // namespace

MaterialPlan classify(const DrawState& state, unsigned count) {
    const auto& s = state.stages;
    // obj_ord4 without gloss stores lit RGB and base alpha together in
    // TEMP, then reads a separate mask for the animated backlight.
    if (count == 3 && s[0][D3DTSS_RESULTARG] == D3DTA_TEMP &&
        s[1][D3DTSS_RESULTARG] == D3DTA_CURRENT && s[2][D3DTSS_RESULTARG] == D3DTA_CURRENT &&
        color(s[0], D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_DIFFUSE) &&
        color(s[1], D3DTOP_SELECTARG1, D3DTA_TEMP) &&
        color(s[2], D3DTOP_BLENDCURRENTALPHA, D3DTA_TEXTURE, D3DTA_CURRENT) &&
        s[0][D3DTSS_ALPHAOP] == D3DTOP_SELECTARG1 && s[0][D3DTSS_ALPHAARG1] == D3DTA_TEXTURE &&
        s[1][D3DTSS_ALPHAOP] == D3DTOP_SELECTARG1 && s[1][D3DTSS_ALPHAARG1] == D3DTA_TEXTURE &&
        s[2][D3DTSS_ALPHAOP] == D3DTOP_SELECTARG1 && s[2][D3DTSS_ALPHAARG1] == D3DTA_TEMP)
        return {Program::Surface, 0, 0, SurfaceMode::Glow};
    const bool gloss = state.plan.program == Program::Combiner && (count == 5 || count == 6);
    const bool reflection = state.plan.surface == SurfaceMode::Reflection || gloss;
    for (unsigned i = 0; i < count; ++i) {
        DWORD result = reflection && i == 1 ? D3DTA_TEMP : D3DTA_CURRENT;
        if (s[i][D3DTSS_RESULTARG] != result) return {};
    }
    if (state.plan.program != Program::Combiner) return state.plan;

    if (gloss || count == 3) return terrainLayers(state, count);
    if (count > 2) return {};
    int rgb = Diffuse, alpha = Diffuse;
    for (unsigned i = 0; i < count; ++i) {
        rgb = product(s[i], i, false, rgb);
        alpha = product(s[i], i, true, alpha);
        if (rgb == Invalid || alpha == Invalid) return {};
    }
    return {Program::Modulate, rgb, alpha};
}

bool translatedUV(const DrawState& state, unsigned stage) {
    const auto& s = state.stages[stage];
    const auto& m = state.matrix[D3DTS_TEXTURE0 + stage];
    return s[D3DTSS_TEXCOORDINDEX] == 0 && s[D3DTSS_TEXTURETRANSFORMFLAGS] == D3DTTFF_COUNT2 &&
           m._11 == 1 && m._22 == 1 && m._12 == 0 && m._21 == 0 && m._41 == 0 && m._42 == 0;
}

MaterialPlan specialize(const DrawState& state, unsigned count, bool alphaTest) {
    auto plan = classify(state, count);
    if (plan.program == Program::Combiner && !alphaTest) plan = skinLayers(state, count);

    // Object meshes share one UV pair for all maps except the environment.
    // Require that exact layout and keep transformed decals, animated layers
    // and render-target flips on the general vertex path.
    if (state.fvf != (D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_TEX1)) return plan;
    Program program;
    if (plan.program == Program::Modulate) program = Program::Mesh;
    else if (plan.surface == SurfaceMode::Reflection) program = Program::Mirror;
    else if (plan.layers == TeamPaint) program = Program::Paint;
    else if ((plan.layers == Gloss || plan.layers == (Gloss | TeamPaint)) &&
             (plan.opacity <= 4 || plan.opacity == WhiteAlpha)) program = Program::Mirror;
    else if (plan.layers == (Gloss | TeamPaint | Backlight) && plan.opacity == 5 && translatedUV(state, 5))
        program = Program::Backlit;
    else return plan;
    for (unsigned i = 0; i < plan.slots(); ++i) {
        const auto& image = state.textures[i];
        if (!plan.samples(i, count) || !image) continue;
        if (image->target()) return plan;
        const auto& stage = state.stages[i];
        const auto coord = stage[D3DTSS_TEXCOORDINDEX];
        const bool transform = stage[D3DTSS_TEXTURETRANSFORMFLAGS] != D3DTTFF_DISABLE;
        if (i == 5 && program == Program::Backlit) continue;
        if (i == 1 && (program == Program::Mirror || program == Program::Backlit)) {
            if (!transform || coord != D3DTSS_TCI_CAMERASPACEREFLECTIONVECTOR) return plan;
        } else if (transform || coord == 1 || (coord & 0xffff0000)) return plan;
    }
    plan.program = program;
    return plan;
}

ShaderVariant selectShader(const DrawState& state, const MaterialPlan& plan, bool alphaTest, TextureChannels textures) {
    // The full combiner performs its own alpha test. A specialized shader
    // may omit it only if the entire alpha product is a known opaque sample.
    bool cutout = alphaTest && plan.program != Program::Combiner;
    if ((plan.program == Program::Mesh || plan.program == Program::Modulate) &&
        plan.alpha == TextureSample && (textures.opaque & 1)) cutout = false;
    if (plan.program == Program::Mirror && !plan.layers && (textures.opaque & (1u << 2))) cutout = false;

    if (meshProgram(plan.program)) {
        // Instance color replaces the RGB factor. Plain meshes apply it
        // through diffuse, layered skins apply it before the team blend.
        const bool instance = !state.props.empty() && (plan.rgb & Factor) && !(plan.alpha & Factor) &&
                              (plan.program != Program::Mesh || (plan.rgb & Diffuse));
        return {plan.program, cutout, instance};
    }
    if (plan.program != Program::Modulate) return {plan.program, cutout};

    const auto& r = state.render;
    // The projected shader applies the render target's Y orientation to
    // both the receiver UVs and the atlas tile, unlike an uploaded A8 mask.
    if (state.fvf == ProjectedVertex::FVF && cutout && textures.masks == 1 &&
        state.textures[0]->target() && plan.alpha == TextureSample &&
        r[D3DRS_STENCILENABLE] && !r[D3DRS_COLORWRITEENABLE])
        return {Program::Projected}; // Always tests the receiver mask.

    if (!cutout && !textures.masks && !textures.maskTarget && !r[D3DRS_FOGENABLE] &&
        (!r[D3DRS_LIGHTING] || transformed(state.fvf)) && (state.fvf & D3DFVF_DIFFUSE)) {
        if (!((plan.rgb | plan.alpha) & TextureSample)) return {Program::Color};
        const auto& stage = state.stages[0];
        if ((plan.rgb & TextureSample) && !stage[D3DTSS_TEXCOORDINDEX] &&
            !stage[D3DTSS_TEXTURETRANSFORMFLAGS] && !(state.fvf & D3DFVF_TEXCOORDSIZE3(0)) &&
            (!state.textures[0] || !state.textures[0]->target())) return {Program::Unlit};
    }
    return {plan.program, cutout};
}
} // namespace Matrix::Render
