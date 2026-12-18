// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Backend.hpp"
#include "Battle.glsl.h"
#include "MatrixInstantDraw.hpp"
#include "MatrixRenderPipeline.hpp"
#include "TerrainStrip.hpp"
#include "Test.hpp"
#include <cstring>
#include <iostream>

using namespace Matrix::Render;

namespace {
void terrainStrip() {
    // Two separated quads, then a continuous row sharing their top edge.
    // Each grid point must be emitted once, including its light contribution.
    std::vector<TerrainSample> grid(12);
    std::vector<int> emitted;
    auto emit = [&](const TerrainSample& p) { emitted.push_back(int(&p - grid.data())); };
    auto include = [](int x, int y) { return y == 0 ? x != 1 : x < 2; };
    const auto indices = BuildTerrainStrip(grid, 4, emit, include);
    CHECK(emitted == std::vector<int>({4,0,5,1, 6,2,7,3, 8,9,10}));
    CHECK(indices == std::vector<WORD>({0,1,2,3, 3,4, 4,5,6,7, 7,8, 8,0,9,2,10,4}));

    grid.assign(12, TerrainSample{-1, true});
    emitted.clear();
    CHECK(BuildTerrainStrip(grid, 4, emit, include).empty());
    CHECK(emitted.empty());
}

void pixels() {
    CHECK(mipCount(8, 2, 0) == 4);
    CHECK(mipCount(1, 1, 10) == 1);
    rejects<std::runtime_error>([] { mipCount(0, 256, 1); });
    Pixels p{1, 2, 1, D3DFMT_A8R8G8B8, SG_PIXELFORMAT_NONE, {1,2,3,4,5,6,7,8}};
    const Bytes expected{7,6,5,8,3,2,1,4};
    CHECK(p.rgba(true) == expected);
    p.format = D3DFMT_A8;
    p.bytes = {12, 34};
    const Bytes alpha{255,255,255,12,255,255,255,34};
    CHECK(p.rgba(false) == alpha);
    p.bytes.pop_back();
    rejects<std::runtime_error>([&] { p.rgba(false); });
}

void blockCompression() {
    // A red BC1 block, with the bottom mip levels missing. Native BC
    // sampling can retain it for one mip. Requesting the full chain also
    // exercises the GLES/software fallback, where small blocks are cropped.
    Bytes dds(128 + 8);
    std::memcpy(dds.data(), "DDS ", 4);
    dds[4] = 124;
    dds[12] = dds[16] = 4;
    dds[76] = 32;
    dds[80] = 4;
    std::memcpy(dds.data() + 84, "DXT1", 4);
    dds[129] = 0xf8;
    auto native = decode(dds, 1);
    CHECK(native.blocks == SG_PIXELFORMAT_BC1_RGBA && native.bytes.size() == 8);
    auto chain = decode(dds, 0);
    CHECK(chain.levels == 3 && chain.bytes.size() == 4 * (16 + 4 + 1));
    auto rgba = chain.rgba(false);
    for (size_t i = 0; i < rgba.size(); i += 4) {
        CHECK(rgba[i] == 255 && !rgba[i+1] && !rgba[i+2] && rgba[i+3] == 255);
    }

    dds[87] = '3';
    rejects<std::runtime_error>([&] { decode(dds, 1); });
    dds.insert(dds.begin() + 128, 8, 0x7f);
    auto filled = decode(dds, 0, SG_PIXELFORMAT_BC2_RGBA);
    CHECK(filled.blocks == SG_PIXELFORMAT_BC2_RGBA && filled.bytes.size() == 48);
    CHECK(std::equal(dds.begin() + 128, dds.end(), filled.bytes.begin()));
    filled.decompress();
    for (size_t i = filled.offset(1); i < filled.bytes.size(); i += 4) {
        CHECK(filled.bytes[i + 2] == 255);
        CHECK(filled.bytes[i + 3] == 187); // average of 255 and 119
    }
    auto bc2 = decode(dds, 1);
    bc2.decompress();
    CHECK(bc2.bytes[3] == 255 && bc2.bytes[7] == 119);
    dds[87] = '5';
    dds[128] = 80;
    dds[129] = 10;
    dds[130] = 2;
    auto bc3 = decode(dds, 1);
    bc3.decompress();
    CHECK(bc3.bytes[3] == 70 && bc3.bytes[7] == 80);

    // A grayscale ramp spans all four BC1 palette entries. Even the
    // one-pixel mip must be a complete block with opaque samples.
    dds.assign(128 + 4 * 4 * 3, 0);
    std::memcpy(dds.data(), "DDS ", 4);
    dds[4] = 124;
    dds[12] = dds[16] = 4;
    dds[76] = 32;
    dds[80] = 0x40;
    dds[88] = 24;
    dds[94] = dds[97] = dds[100] = 255;
    for (int i = 0; i < 16; ++i) std::memset(dds.data() + 128 + i * 3, (i % 4) * 85, 3);
    auto terrain = decode(dds, 0, SG_PIXELFORMAT_BC1_RGBA);
    CHECK(terrain.blocks == SG_PIXELFORMAT_BC1_RGBA && terrain.bytes.size() == 24);
    terrain.decompress();
    auto original = decode(dds, 0);
    CHECK(std::equal(original.bytes.begin(), original.bytes.begin() + 64, terrain.bytes.begin()));
    for (size_t i = 3; i < terrain.bytes.size(); i += 4) CHECK(terrain.bytes[i] == 255);
}

void fileTexture(Device& device) {
    // BC1 without mipmaps expands to a larger full color mip chain.
    // After upload only the smaller source needs to remain in memory.
    Bytes dds(128 + 32);
    std::memcpy(dds.data(), "DDS ", 4);
    dds[4] = 124;
    dds[12] = dds[16] = 8;
    dds[76] = 32;
    dds[80] = 4;
    std::memcpy(dds.data() + 84, "DXT1", 4);
    for (size_t i = 129; i < dds.size(); i += 8) dds[i] = 0xf8;
    Texture* texture;
    CHECK(D3DXCreateTextureFromFileInMemoryEx(&device, dds.data(), UINT(dds.size()), 0, 0, 0, 0,
          D3DFMT_UNKNOWN, D3DPOOL_MANAGED, 0, 0, 0, nullptr, nullptr, &texture) == S_OK);
    const auto& image = *texture->image();
    texture->PreLoad();
    CHECK(image.encoded == dds && image.pixels.bytes.empty());
    CHECK(texture->AddDirtyRect(nullptr) == S_OK);
    texture->PreLoad();
    CHECK(image.encoded == dds && image.pixels.bytes.empty());
    CHECK(image.gpu->opaque);
    D3DLOCKED_RECT lock{};
    CHECK(texture->LockRect(3, &lock, nullptr, 0) == S_OK);
    auto* pixel = static_cast<std::uint8_t*>(lock.pBits);
    CHECK(pixel[2] == 255 && !pixel[1] && !pixel[0]);
    pixel[1] = 47;
    pixel[3] = 0; // A transparent texel in the last mip still requires the cutout shader.
    CHECK(texture->UnlockRect(3) == S_OK);
    texture->PreLoad();
    CHECK(image.encoded.empty() && !image.gpu->opaque);
    CHECK(texture->LockRect(3, &lock, nullptr, D3DLOCK_READONLY) == S_OK);
    CHECK(static_cast<std::uint8_t*>(lock.pBits)[1] == 47);
    CHECK(texture->UnlockRect(3) == S_OK);
    texture->Release();
}

void materials() {
    const auto saved = frame().state;
    const auto& state = frame().state;
    SetColorOp(0, D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_DIFFUSE);
    SetAlphaOpSelect(0, D3DTA_TEXTURE);
    SetColorOp(1, D3DTOP_MODULATE, D3DTA_TFACTOR, D3DTA_CURRENT);
    SetAlphaOpSelect(1, D3DTA_CURRENT);
    auto plan = classify(state, 2);
    CHECK(plan.program == Program::Modulate && plan.rgb == (Factor | Diffuse | TextureSample));
    CHECK(plan.alpha == TextureSample && plan.slots() == 1);
    // Duplicate factors and complements must go through the full combiner.
    SetColorOp(1, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_CURRENT);
    CHECK(classify(state, 2).program == Program::Combiner);
    SetColorOp(1, D3DTOP_MODULATE, D3DTA_TFACTOR | D3DTA_COMPLEMENT, D3DTA_CURRENT);
    CHECK(classify(state, 2).program == Program::Combiner);

    // A skin can omit gloss, team paint or the animated backlight. Exercise
    // both short and full chains, plus inherited state requiring the fallback.
    SetColorOp(0, D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_TFACTOR);
    SetAlphaOpSelect(0, D3DTA_TEXTURE);
    SetColorOp(1, D3DTOP_BLENDCURRENTALPHA, D3DTA_CURRENT, D3DTA_TEXTURE);
    SetAlphaOpDisable(1);
    SetColorOp(2, D3DTOP_MODULATE, D3DTA_CURRENT, D3DTA_DIFFUSE);
    SetAlphaOpSelect(2, D3DTA_CURRENT);
    frame().state.fvf = D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_TEX1;
    plan = specialize(state, 3, false);
    CHECK(plan.program == Program::Paint && plan.opacity == 7 && !plan.samples(2, 3));
    CHECK(specialize(state, 3, true).program == Program::Combiner);
    frame().state.textures[0] = std::make_shared<Image>();
    frame().state.textures[2] = std::make_shared<Image>();
    plan = specialize(state, 3, false);
    CHECK(plan.layers == TeamPaint && plan.opacity == 1 && !plan.samples(2, 3));
    SetAlphaOpSelect(2, D3DTA_TEXTURE);
    plan = specialize(state, 3, false);
    CHECK(plan.opacity == 3 && plan.samples(2, 3));
    g_D3DD->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_COUNT2);
    CHECK(specialize(state, 3, false).program == Program::Skin);
    g_D3DD->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE);
    SetAlphaOpSelect(0, D3DTA_CURRENT);
    CHECK(specialize(state, 3, false).program == Program::Combiner);
    SetColorOpSelect(0, D3DTA_TEXTURE);
    SetColorOp(1, D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_CURRENT);
    g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_TEMP);
    SetColorOp(2, D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_TFACTOR);
    SetAlphaOpSelect(2, D3DTA_TEXTURE);
    SetColorOp(3, D3DTOP_BLENDCURRENTALPHA, D3DTA_CURRENT, D3DTA_TEXTURE);
    SetAlphaOpDisable(3);
    SetColorOp(4, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_CURRENT);
    SetAlphaOpSelect(4, D3DTA_TEXTURE);
    SetColorOp(5, D3DTOP_BLENDCURRENTALPHA, D3DTA_TEXTURE, D3DTA_CURRENT);
    SetAlphaOpSelect(5, D3DTA_CURRENT);
    SetColorOp(6, D3DTOP_ADD, D3DTA_TEMP, D3DTA_CURRENT);
    SetAlphaOpSelect(6, D3DTA_CURRENT);
    frame().state.textures[4] = std::make_shared<Image>();
    frame().state.textures[5] = std::make_shared<Image>();
    g_D3DD->SetTextureStageState(5, D3DTSS_TEXCOORDINDEX, 0);
    g_D3DD->SetTextureStageState(5, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_COUNT2);
    plan = specialize(state, 7, false);
    CHECK(plan.program == Program::Backlit && plan.layers == (Gloss | TeamPaint | Backlight) && plan.opacity == 5);
    frame().state.matrix[D3DTS_TEXTURE5]._11 = 2;
    CHECK(specialize(state, 7, false).program == Program::Skin);
    g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_CURRENT);
    CHECK(specialize(state, 7, false).program == Program::Combiner);
    SetColorOp(0, D3DTOP_MODULATE, D3DTA_TEXTURE, D3DTA_DIFFUSE);
    SetAlphaOpSelect(0, D3DTA_TEXTURE);
    g_D3DD->SetTextureStageState(0, D3DTSS_RESULTARG, D3DTA_TEMP);
    SetColorOpSelect(1, D3DTA_TEMP);
    SetAlphaOpSelect(1, D3DTA_TEXTURE);
    SetColorOp(2, D3DTOP_BLENDCURRENTALPHA, D3DTA_TEXTURE, D3DTA_CURRENT);
    SetAlphaOpSelect(2, D3DTA_TEMP);
    CHECK(classify(state, 3).surface == SurfaceMode::Glow);
    SetAlphaOpSelect(2, D3DTA_CURRENT);
    CHECK(classify(state, 3).program == Program::Combiner);
    frame().state = saved;

    // The compact program must match exactly what a D3D9 caller can
    // observe, including a partial edit after switching between passes.
    for (auto mode : {TextureStages::Plain, TextureStages::Sprite, TextureStages::Tinted,
                      TextureStages::Faded, TextureStages::Terrain, TextureStages::Lit,
                      TextureStages::TintedLit, TextureStages::TintedTerrain,
                      TextureStages::ShadowMask, TextureStages::ProjectedShadow}) {
        SetTextureStages(mode);
        CHECK(state.plan.program == Program::Modulate);
        unsigned count = 0;
        while (count < MaxStages && state.stages[count][D3DTSS_COLOROP] != D3DTOP_DISABLE) ++count;
        CHECK(count == (mode.secondRGB ? 2u : 1u));
        auto direct = classify(state, count);
        frame().state.plan = {};
        auto stages = classify(state, count);
        CHECK(stages.program == Program::Modulate && direct.program == stages.program);
        CHECK(direct.rgb == stages.rgb && direct.alpha == stages.alpha);
    }
    SetTextureStages(TextureStages::ProjectedShadow);
    g_D3DD->SetTextureStageState(0, D3DTSS_TEXCOORDINDEX, 1);
    CHECK(state.plan.program == Program::Modulate);
    SetAlphaOpSelect(0, D3DTA_TEXTURE | D3DTA_COMPLEMENT);
    CHECK(classify(state, 1).program == Program::Combiner);

    CRenderPipeline terrain;
    terrain.m_TerBot[0](0);
    CHECK(state.plan.alpha == Diffuse && state.samplers[0][D3DSAMP_ADDRESSV] == D3DTADDRESS_CLAMP);
    terrain.m_TerSurf[SURF_TYPE](0, true);
    CHECK(state.plan.alpha == (TextureSample | Factor) && state.samplers[0][D3DSAMP_ADDRESSV] == D3DTADDRESS_WRAP);
    terrain.m_TerSurf[SURF_TYPE_MACRO](0, false);
    plan = classify(state, 3);
    CHECK(plan.surface == SurfaceMode::Macro && (plan.rgb & Factor) && (plan.alpha & Factor));
    CHECK(plan.samples(1, 3) && !plan.samples(2, 3) && !plan.samples(3, 3));
    terrain.m_TerSurf[SURF_TYPE_MACRO_WHITE](0, true);
    plan = classify(state, 3);
    CHECK(plan.surface == SurfaceMode::Macro && plan.alpha == TextureSample && plan.rgb == TextureSample);
    terrain.m_TerBot[1](0);
    plan = classify(state, 3);
    CHECK(plan.surface == SurfaceMode::Macro && plan.alpha == Diffuse);
    SetAlphaOpSelect(2, D3DTA_TEXTURE);
    terrain.m_TerBot[1](0); // Inherits the previous stage's alpha.
    plan = classify(state, 3);
    CHECK(plan.surface == SurfaceMode::Macro && plan.opacity == 7 && !plan.samples(2, 3));
    frame().state.textures[2] = std::make_shared<Image>();
    plan = classify(state, 3);
    CHECK(plan.opacity == 3 && plan.samples(2, 3));
    frame().state.textures[2].reset();
    SetAlphaOpSelect(2, D3DTA_TEXTURE | D3DTA_COMPLEMENT);
    CHECK(classify(state, 3).program == Program::Combiner);
    terrain.m_TerSurf[SURF_TYPE_MACRO_GLOSS](0, false);
    plan = classify(state, 6);
    CHECK(plan.surface == SurfaceMode::MacroGloss && plan.samples(3, 6) && (plan.alpha & Factor));
    terrain.m_TerSurf[SURF_TYPE_MACRO_GLOSS_WHITE](0, true);
    plan = classify(state, 6);
    CHECK(plan.surface == SurfaceMode::MacroGloss && plan.alpha == TextureSample);
    SetColorOp(3, D3DTOP_BLENDTEXTUREALPHA, D3DTA_CURRENT, D3DTA_TEXTURE);
    CHECK(classify(state, 6).program == Program::Combiner);
    terrain.m_TerSurf[SURF_TYPE_GLOSS](0, false);
    plan = classify(state, 5);
    CHECK(plan.surface == SurfaceMode::TerrainGloss && !plan.samples(3, 5));
    g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_CURRENT);
    CHECK(classify(state, 5).program == Program::Combiner);

    CRenderPipeline::SetMaskStages();
    CHECK(classify(state, 2).surface == SurfaceMode::Mask);
    CRenderPipeline::SetWaterStages(false);
    CHECK(classify(state, 2).surface == SurfaceMode::Water);
    CRenderPipeline::SetWaterStages(true);
    g_D3DD->SetTextureStageState(2, D3DTSS_TEXCOORDINDEX, D3DTSS_TCI_CAMERASPACENORMAL);
    plan = classify(state, 3);
    CHECK(plan.program == Program::Surface && plan.surface == SurfaceMode::Shore && plan.samples(2, 3));
    SetColorOp(2, D3DTOP_BLENDTEXTUREALPHA, D3DTA_CURRENT, D3DTA_TEXTURE);
    CHECK(classify(state, 3).program == Program::Combiner);

    CRenderPipeline::SetReflectionStages(false);
    plan = classify(state, 4);
    CHECK(plan.program == Program::Surface && plan.surface == SurfaceMode::Reflection && plan.rgb == 0);
    CRenderPipeline::SetReflectionStages(true);
    CHECK(classify(state, 5).rgb == Factor);
    g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_CURRENT);
    CHECK(classify(state, 5).program == Program::Combiner);
    g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_TEMP);
    SetTextureStages(TextureStages::TintedLit);
    CHECK(classify(state, 2).program == Program::Combiner);
    frame().state = saved;
}

void shaderVariants() {
    DrawState state{};
    state.fvf = D3DFVF_XYZRHW | D3DFVF_DIFFUSE | D3DFVF_TEX1;
    const MaterialPlan sprite{Program::Modulate, TextureSample | Diffuse, TextureSample | Diffuse};
    CHECK(selectShader(state, sprite, false, {}).program == Program::Unlit);
    // An opaque texture alone says nothing about the vertex alpha.
    CHECK(selectShader(state, sprite, true, {.opaque = 1}).cutout);
    CHECK(selectShader(state, sprite, false, {.maskTarget = true}).program == Program::Modulate);
    state.stages[0][D3DTSS_TEXTURETRANSFORMFLAGS] = D3DTTFF_COUNT2;
    CHECK(selectShader(state, sprite, false, {}).program == Program::Modulate);

    state.stages[0][D3DTSS_TEXTURETRANSFORMFLAGS] = D3DTTFF_DISABLE;
    state.fvf = ProjectedVertex::FVF;
    state.render[D3DRS_STENCILENABLE] = TRUE;
    state.textures[0] = std::make_shared<Image>();
    const MaterialPlan mask{Program::Modulate, TextureSample, TextureSample};
    auto receiver = [&] { return selectShader(state, mask, true, {.masks = 1}).program; };
    CHECK(receiver() == Program::Modulate);
    state.textures[0]->usage = D3DUSAGE_RENDERTARGET;
    CHECK(receiver() == Program::Projected);
    state.render[D3DRS_COLORWRITEENABLE] = 15;
    CHECK(receiver() == Program::Modulate);
}

void meshes(Device& device, Texture* image) {
    const auto saved = frame().state;
    struct Capture { mesh_model_t mesh; int instances; } capture{};
    const auto& mesh = capture.mesh;
    sg_trace_hooks hooks{};
    hooks.user_data = &capture;
    hooks.apply_uniforms = [](int slot, const sg_range* data, void* ctx) {
        if (slot == UB_mesh_model && data->size == sizeof(mesh_model_t))
            std::memcpy(&static_cast<Capture*>(ctx)->mesh, data->ptr, data->size);
    };
    hooks.draw = [](int, int, int count, void* ctx) { static_cast<Capture*>(ctx)->instances = count; };
    auto previous = sg_install_trace_hooks(&hooks);
    device.SetFVF(D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_TEX1);
    for (unsigned i = 0; i < 4; ++i) device.SetTexture(i, image);
    auto& world = frame().state.matrix[D3DTS_WORLD];
    world._11 = -2;
    world._22 = 4;
    world._33 = 8;
    device.SetRenderState(D3DRS_NORMALIZENORMALS, TRUE);
    device.SetRenderState(D3DRS_ALPHAFUNC, D3DCMP_GREATEREQUAL);
    device.SetRenderState(D3DRS_ALPHAREF, 128);
    float vertices[3][8]{};
    auto draw = [&](bool test) {
        device.SetRenderState(D3DRS_ALPHATESTENABLE, test);
        CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLELIST, 1, vertices, sizeof(vertices[0])) == S_OK);
        flush();
    };
    SetTextureStages(TextureStages::TintedLit);
    {
        PropInstance props[2]{};
        PropBatch batch(props);
        draw(false);
        CHECK(capture.instances == 2);
        draw(true);
        CHECK(capture.instances == 2);
    }
    draw(true);
    CHECK(capture.instances == 1);
    CHECK(mesh.normalBasis[0][0] == -0.5f && mesh.normalBasis[1][1] == 0.25f && mesh.normalBasis[2][2] == 0.125f);
    CHECK(mesh.lightDir[3] == 1);
    draw(false);
    device.SetTextureStageState(1, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_COUNT2);
    device.SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, D3DTSS_TCI_CAMERASPACEREFLECTIONVECTOR);
    CRenderPipeline::SetReflectionStages(true);
    CHECK(specialize(frame().state, 5, true).program == Program::Mirror);
    draw(true);
    CHECK(mesh.reflection[0][0] == 1 && mesh.reflection[1][1] == 1);
    draw(false);
    Buffer *vb, *ib;
    CHECK(device.CreateVertexBuffer(sizeof(vertices), 0, frame().state.fvf, D3DPOOL_DEFAULT, &vb, nullptr) == S_OK);
    CHECK(device.CreateIndexBuffer(3 * sizeof(WORD), 0, D3DFMT_INDEX16, D3DPOOL_DEFAULT, &ib, nullptr) == S_OK);
    device.SetStreamSource(0, vb, 0, sizeof(vertices[0]));
    device.SetIndices(ib);
    vb->Release();
    ib->Release();
    device.SetRenderState(D3DRS_SRCBLEND, D3DBLEND_SRCALPHA);
    device.SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA);
    auto pair = [&](bool cutout, bool canMerge) {
        device.SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, D3DTSS_TCI_CAMERASPACEREFLECTIONVECTOR);
        CRenderPipeline::SetReflectionStages(true);
        device.SetRenderState(D3DRS_ALPHATESTENABLE, cutout);
        device.SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE);
        device.SetRenderState(D3DRS_ZWRITEENABLE, TRUE);
        CHECK(device.DrawIndexedPrimitive(D3DPT_TRIANGLELIST, 0, 0, 3, 0, 1) == S_OK);
        device.SetTextureStageState(1, D3DTSS_TEXCOORDINDEX, 0);
        g_D3DD->SetTextureStageState(1, D3DTSS_RESULTARG, D3DTA_CURRENT);
        CRenderPipeline::SetMaskStages();
        device.SetRenderState(D3DRS_ALPHATESTENABLE, FALSE);
        device.SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE);
        device.SetRenderState(D3DRS_ZWRITEENABLE, FALSE);
        const auto viewport = frame().state.viewport;
        frame().state.viewport.Width = 0;
        CHECK(!device.MergeMaskPass());
        frame().state.viewport = viewport;
        CHECK(device.MergeMaskPass() == canMerge);
        flush();
        CHECK(!device.MergeMaskPass());
    };
    // A fully opaque chain cannot fail its alpha test. Changing just
    // one texel must restore the actual cutout and the separate pass.
    pair(true, true);
    D3DLOCKED_RECT lock{};
    CHECK(image->LockRect(0, &lock, nullptr, 0) == S_OK);
    static_cast<uint8_t*>(lock.pBits)[3] = 0;
    CHECK(image->UnlockRect(0) == S_OK);
    pair(true, false);
    pair(false, true);
    {
        PropInstance props[3]{};
        PropBatch batch(props);
        pair(true, false);
        CHECK(capture.instances == 3);
        pair(false, true);
        CHECK(capture.instances == 3);
    }

    // Empty water passes can leave a layered material active. It must not
    // intercept a stencil silhouette or turn off vertex extrusion.
    device.SetSurfaceMode(SurfaceMode::Water);
    device.SetRenderState(D3DRS_COLORWRITEENABLE, 0);
    device.SetFVF(D3DFVF_XYZ);
    frame().state.stride = sizeof(D3DXVECTOR4);
    basic_t volume{};
    hooks.draw = nullptr;
    hooks.user_data = &volume;
    hooks.apply_uniforms = [](int slot, const sg_range* data, void* ctx) {
        CHECK(slot == UB_basic && data->size == sizeof(basic_t));
        std::memcpy(ctx, data->ptr, sizeof(basic_t));
    };
    sg_install_trace_hooks(&hooks);
    const WORD indices[]{0, 1, 2};
    device.DrawShadowRays(0, 3, indices, {1, 0, -1, 42}, {0, 0, 1, 13});
    flush();
    CHECK(volume.lightDir[3] == 42 && volume.lightColor[3] == 13);
    sg_install_trace_hooks(&previous);
    frame().state = saved;
}

void geometry(Device& device) {
    const auto saved = frame().state;
    size_t bytes = 0;
    sg_trace_hooks hooks{};
    hooks.user_data = &bytes;
    hooks.write_buffer_transient = [](const sg_write_buffer_desc* desc, void* data) {
        *static_cast<size_t*>(data) += desc->src.data.size;
    };
    auto previous = sg_install_trace_hooks(&hooks);
    constexpr int groups = 32;
    SVert_V4 quad[4]{};
    CInstDraw::StaticInit();
    CInstDraw::DrawFrameBegin();
    for (int i = 0; i < groups; ++i) {
        CInstDraw::BeginDraw(IDFVF_V4);
        CInstDraw::AddVerts(quad, nullptr);
        CInstDraw::ActualDraw();
    }
    CInstDraw::ClearAll();
    flush();
    CHECK(bytes == groups * sizeof(quad));

    Buffer* buffer;
    CHECK(device.CreateVertexBuffer(sizeof(quad) * groups, D3DUSAGE_DYNAMIC, D3DFVF_XYZRHW,
                                    D3DPOOL_DEFAULT, &buffer, nullptr) == S_OK);
    device.SetStreamSource(0, buffer, 0, sizeof(quad[0]));
    bytes = 0;
    for (int i = 0; i < groups; ++i) {
        void* memory;
        CHECK(buffer->Lock(i * sizeof(quad), sizeof(quad), &memory, i ? D3DLOCK_NOOVERWRITE : D3DLOCK_DISCARD) == S_OK);
        std::memcpy(memory, quad, sizeof(quad));
        buffer->Unlock();
        CHECK(device.DrawPrimitive(D3DPT_TRIANGLESTRIP, 4 * i, 2) == S_OK);
    }
    buffer->Release();
    flush();
    CHECK(bytes == groups * sizeof(quad));

    bytes = 0;
    constexpr WORD indices[] = {0, 1, 2, 1, 3, 2};
    CHECK(device.DrawTransientIndices(D3DPT_TRIANGLELIST, 4 * (groups - 1), 2, indices) == S_OK);
    flush();
    CHECK(bytes == sizeof(quad) + sizeof(indices));
    bytes = 0;
    CHECK(device.DrawIndexedPrimitiveUP(D3DPT_TRIANGLELIST, 0, 4, 2, indices, D3DFMT_INDEX16,
                                        quad, sizeof(quad[0])) == S_OK);
    flush();
    CHECK(bytes == sizeof(quad) + sizeof(indices));
    sg_install_trace_hooks(&previous);
    frame().state = saved;
}

void terrainAlpha(Device& device) {
    const auto saved = frame().state;
    float cutoff = 0;
    sg_trace_hooks hooks{};
    hooks.user_data = &cutoff;
    hooks.apply_uniforms = [](int slot, const sg_range* data, void* ctx) {
        if (slot == UB_compact && data->size == sizeof(compact_t))
            *static_cast<float*>(ctx) = static_cast<const compact_t*>(data->ptr)->params[1];
    };
    auto previous = sg_install_trace_hooks(&hooks);
    device.SetFVF(SMatrixMapVertexBottom::FVF);
    SetTextureStages(TextureStages::Terrain);
    device.SetRenderState(D3DRS_ALPHAFUNC, D3DCMP_GREATEREQUAL);
    auto draw = [&](bool enabled, DWORD ref) {
        device.SetRenderState(D3DRS_ALPHATESTENABLE, enabled);
        device.SetRenderState(D3DRS_ALPHAREF, ref);
        cutoff = 0;
        SMatrixMapVertexBottom quad[4]{};
        CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, quad, sizeof(quad[0])) == S_OK);
        flush();
        return cutoff;
    };
    // At an MSAA edge the pixel center can lie outside the covered triangle.
    CHECK(draw(true, 128) == 0.5f);
    CHECK(draw(false, 128) <= -0.01f);
    CHECK(draw(true, 0) <= -0.01f);
    sg_install_trace_hooks(&previous);
    frame().state = saved;
}

void maskPass(Device& device, Texture* mask, Surface* output) {
    const auto saved = frame().state;
    struct Capture {
        std::array<int, 4> viewport, scissor;
        float masks{}, writes{};
    } capture{};
    sg_trace_hooks hooks{};
    hooks.user_data = &capture;
    hooks.apply_viewport = [](int x, int y, int w, int h, bool, void* data) {
        static_cast<Capture*>(data)->viewport = {x, y, w, h};
    };
    hooks.apply_scissor_rect = [](int x, int y, int w, int h, bool, void* data) {
        static_cast<Capture*>(data)->scissor = {x, y, w, h};
    };
    hooks.apply_uniforms = [](int slot, const sg_range* data, void* ctx) {
        if (slot != UB_material || data->size != sizeof(material_t)) return;
        auto& sample = *static_cast<Capture*>(ctx);
        const auto& material = *static_cast<const material_t*>(data->ptr);
        sample.masks = material.channels[0];
        sample.writes = material.channels[1];
    };
    auto previous = sg_install_trace_hooks(&hooks);
    resize(48, 48); // Logical HUD over a 64 by 64 output.
    D3DVIEWPORT9 rect{1, 2, 4, 5, 0, 1};
    device.SetViewport(&rect);
    device.SetFVF(D3DFVF_XYZRHW);
    CRenderPipeline::SetWaterStages(true);
    SetAlphaOp(2, D3DTOP_SUBTRACT, D3DTA_TEXTURE, D3DTA_CURRENT);
    device.SetTexture(0, mask);
    device.SetTexture(2, mask);
    SVert_V4 quad[4]{};
    CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, quad, sizeof(quad[0])) == S_OK);
    flush();
    CHECK(capture.masks == 5 && capture.writes == 0);
    CHECK((capture.viewport == std::array{1, 3, 6, 6}) && capture.scissor == capture.viewport);

    Surface* host;
    CHECK(device.GetRenderTarget(0, &host) == S_OK);
    CHECK(device.SetRenderTarget(0, output) == S_OK);
    CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, quad, sizeof(quad[0])) == S_OK);
    CHECK(device.SetRenderTarget(0, host) == S_OK);
    host->Release();
    CHECK(capture.masks == 0 && capture.writes == 1);
    CHECK((capture.viewport == std::array{1, 2, 4, 5}) && capture.scissor == capture.viewport);
    resize(64, 64);
    sg_install_trace_hooks(&previous);
    frame().state = saved;
}

unsigned errors;
MatrixRenderDevice host{0, 0, [] { sg_commit(); ++host.frame; }, {}, nullptr};
void setup() {
    sg_desc desc{};
    desc.uniform_buffer_size = 8 * 1024;
    desc.environment.defaults.color_format = SG_PIXELFORMAT_RGBA8;
    desc.environment.defaults.depth_format = SG_PIXELFORMAT_DEPTH_STENCIL;
    desc.environment.defaults.sample_count = 1;
    desc.logger.func = [](const char*, uint32_t level, uint32_t item, const char* message, uint32_t, const char*, void*) {
        if (level > 1) return;
        ++errors;
        std::cerr << "Sokol error " << item << ' ' << (message ? message : "") << '\n';
    };
    sg_setup(desc);
    CHECK(sg_isvalid());
    ++host.generation;
}

void borrowedScreen() {
    CHECK(!borrowScreen());
    sg_image_desc desc{};
    desc.width = 96;
    desc.height = 72;
    desc.usage.color_attachment = true;
    const auto source = sg_make_image(desc);
    sg_view_desc view{};
    view.texture.image = source;
    host.screen = sg_make_view(view);
    const auto screen = host.screen;
    auto* texture = borrowScreen();
    CHECK(texture && currentScreen(*texture));
    texture->PreLoad();
    CHECK(texture->image()->gpu->texture.id == screen.id);
    host.screen = {};
    CHECK(!currentScreen(*texture));
    texture->Release();
    CHECK(sg_query_view_state(screen) == SG_RESOURCESTATE_VALID);
    sg_destroy_view(screen);
    sg_destroy_image(source);
}

// Emulate a host that consumes the completed scene after the next frame
// has changed its viewport and dropped the last public geometry handles.
void queuedScene(Device& device, const MatrixRenderTarget& target) {
    static MatrixRenderQueue queue{
        [](MatrixRenderTask fn, void* data) {
            if (queue.draw) {
                queue.draw(queue.data);
                queue.draw = nullptr;
            }
            if (fn) fn(data);
        },
        [] { queue.invoke(nullptr, nullptr); }, nullptr, nullptr
    };
    host.queue = &queue;
    struct Capture { int draws{}; std::array<int, 4> viewport{}; } capture;
    sg_trace_hooks hooks{};
    hooks.user_data = &capture;
    hooks.draw = [](int, int, int, void* data) { ++static_cast<Capture*>(data)->draws; };
    hooks.apply_viewport = [](int x, int y, int w, int h, bool, void* data) {
        static_cast<Capture*>(data)->viewport = {x, y, w, h};
    };
    auto previous = sg_install_trace_hooks(&hooks);
    const auto buffer = frame().state.vertices->gpu->handle;
    const auto texture = frame().state.textures[0]->gpu->image;
    resize(48, 48);
    D3DVIEWPORT9 rect{1, 2, 4, 5, 0, 1};
    device.SetViewport(&rect);
    CHECK(device.BeginScene() == S_OK);
    CHECK(device.DrawPrimitive(D3DPT_TRIANGLEFAN, 0, 2) == S_OK);
    CHECK(device.EndScene() == S_OK);
    endFrame();
    CHECK(queue.draw && !capture.draws);
    beginFrame(target);
    resize(64, 64);
    frame().state.vertices.reset();
    frame().state.textures[0].reset();
    CHECK(sg_query_buffer_state(buffer) == SG_RESOURCESTATE_VALID);
    CHECK(sg_query_image_state(texture) == SG_RESOURCESTATE_VALID);
    // Device operations drain the pass and return errors to the caller.
    rejects<std::runtime_error>([] { onDevice([] { throw std::runtime_error("upload failed"); }); });
    CHECK((capture.draws == 1 && capture.viewport == std::array{1, 3, 6, 6}));
    host.commit();

    // Shutdown must also consume a pending pass with transient vertices.
    const float triangle[3][3]{};
    CHECK(device.BeginScene() == S_OK);
    CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLELIST, 1, triangle, sizeof(triangle[0])) == S_OK);
    CHECK(device.EndScene() == S_OK);
    CHECK(queue.draw && capture.draws == 1);
    shutdown();
    CHECK(!queue.draw && capture.draws == 2);
    sg_install_trace_hooks(&previous);
    host.queue = nullptr;
}

void render() {
    setup();
    MatrixRenderTarget target{};
    target.pass.swapchain.width = target.width = 64;
    target.pass.swapchain.height = target.height = 64;
    target.pass.swapchain.color_format = target.color = SG_PIXELFORMAT_RGBA8;
    target.pass.swapchain.depth_format = SG_PIXELFORMAT_DEPTH_STENCIL;
    target.pass.swapchain.sample_count = target.samples = 1;
    target.device = &host;
    target.generation = host.generation;
    initialize(64, 64, &target);
    borrowedScreen();
    Device device;
    materials();
    shaderVariants();
    geometry(device);
    terrainAlpha(device);
    fileTexture(device);
    Texture* image;
    CHECK(device.CreateTexture(8, 8, 1, 0, D3DFMT_A8R8G8B8, D3DPOOL_MANAGED, &image, nullptr) == S_OK);
    D3DLOCKED_RECT lock{};
    CHECK(image->LockRect(0, &lock, nullptr, 0) == S_OK);
    std::memset(lock.pBits, 255, 8 * lock.Pitch);
    CHECK(image->UnlockRect(0) == S_OK);
    meshes(device, image);

    Texture* offscreen;
    CHECK(device.CreateTexture(8, 8, 1, D3DUSAGE_RENDERTARGET, D3DFMT_A4R4G4B4,
                               D3DPOOL_DEFAULT, &offscreen, nullptr) == E_FAIL);
    CHECK(device.CreateTexture(8, 8, 2, D3DUSAGE_RENDERTARGET, D3DFMT_A8,
                               D3DPOOL_DEFAULT, &offscreen, nullptr) == E_FAIL);
    CHECK(device.CreateTexture(8, 8, 1, D3DUSAGE_RENDERTARGET, D3DFMT_A8,
                               D3DPOOL_DEFAULT, &offscreen, nullptr) == S_OK);
    CHECK(device.UpdateTexture(image, offscreen) == E_FAIL);
    CHECK(offscreen->LockRect(0, &lock, nullptr, 0) == E_FAIL);
    offscreen->PreLoad();
    CHECK(sg_query_image_pixelformat(offscreen->image()->gpu->image) == SG_PIXELFORMAT_R8);
    Surface* surface;
    CHECK(offscreen->GetSurfaceLevel(0, &surface) == S_OK);
    CHECK(device.ColorFill(surface, nullptr, 0x7f000000) == S_OK);
    maskPass(device, offscreen, surface);
    const auto hostDepth = frame().depth;
    Surface* depth;
    CHECK(device.CreateDepthStencilSurface(8, 8, D3DFMT_D24S8, D3DMULTISAMPLE_NONE, 0,
                                          TRUE, &depth, nullptr) == S_OK);
    drawToTexture(*offscreen, [&] {
        CHECK(device.SetDepthStencilSurface(depth) == S_OK);
        CHECK(frame().depth == depth->image());
    });
    CHECK(frame().depth == hostDepth);
    depth->Release();
    surface->Release();
    offscreen->Release();
    CHECK(device.CreateTexture(8, 8, 1, D3DUSAGE_RENDERTARGET, D3DFMT_A8R8G8B8,
                               D3DPOOL_DEFAULT, &offscreen, nullptr) == S_OK);
    CHECK(device.UpdateTexture(image, offscreen) == S_OK);
    CHECK(device.UpdateTexture(offscreen, image) == E_FAIL);
    CHECK(offscreen->LockRect(0, &lock, nullptr, D3DLOCK_READONLY) == E_FAIL);
    offscreen->PreLoad();
    CHECK(offscreen->GetSurfaceLevel(0, &surface) == S_OK);
    CHECK(device.ColorFill(surface, nullptr, 0xff00ff00) == S_OK);
    surface->Release();
    offscreen->Release();

    constexpr float quad[4][3]{{-1,-1,0},{1,-1,0},{1,1,0},{-1,1,0}};
    Buffer* buffer;
    CHECK(device.CreateVertexBuffer(sizeof(quad), 0, D3DFVF_XYZ, D3DPOOL_DEFAULT, &buffer, nullptr) == S_OK);
    void* memory;
    CHECK(buffer->Lock(0, 0, &memory, 0) == S_OK);
    std::memcpy(memory, quad, sizeof(quad));
    buffer->Unlock();
    device.SetStreamSource(0, buffer, 0, sizeof(quad[0]));
    device.SetFVF(D3DFVF_XYZ);
    device.SetTexture(0, image);
    buffer->Release();
    image->Release();

    // Deliberately exceed a tiny uniform arena. Retain the same static mesh
    // and image over device recreation, invalidating all old Sokol names.
    for (int generation = 1; generation <= 2; ++generation) {
        if (generation == 2) {
            sg_shutdown();
            CHECK(!hardware());
            setup();
            CHECK(!hardware());
            rejects<std::runtime_error>([&] { beginFrame(target); });
            // Loading may continue before the host returns new attachments.
            device.Clear(0, nullptr, D3DCLEAR_TARGET, 0, 1, 0);
            device.DrawPrimitive(D3DPT_TRIANGLEFAN, 0, 2);
            endFrame();
            CHECK(!sg_query_stats().total.images.allocated);
            target.generation = host.generation;
        }
        CHECK(beginFrame(target) == (generation == 2));
        device.Clear(0, nullptr, D3DCLEAR_TARGET | D3DCLEAR_ZBUFFER, 0, 1, 0);
        rejects<std::runtime_error>([&] { device.DrawPrimitive(D3DPT_TRIANGLEFAN, 1, 2); });
        auto before = host.frame;
        for (int i = 0; i < 32; ++i) {
            CHECK(device.DrawPrimitive(D3DPT_TRIANGLEFAN, 0, 2) == S_OK);
            CHECK(device.DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, quad, sizeof(quad[0])) == S_OK);
        }
        endFrame();
        CHECK(host.frame > before);
        CHECK(frame().state.vertices->gpu->generation == target.generation);
        CHECK(frame().state.textures[0]->gpu->generation == target.generation);
        host.commit();
    }
    queuedScene(device, target);
    const auto stats = sg_query_stats().total;
    CHECK(stats.images.allocated == stats.images.deallocated);
    CHECK(stats.views.allocated == stats.views.deallocated);
    CHECK(stats.buffers.allocated == stats.buffers.deallocated);
    CHECK(stats.samplers.allocated == stats.samplers.deallocated);
    CHECK(stats.shaders.allocated == stats.shaders.deallocated);
    CHECK(stats.pipelines.allocated == stats.pipelines.deallocated);
    sg_shutdown();

    // A failed load can end before beginFrame. Teardown must leave resources
    // whose numeric names have already been reused by the new device intact.
    setup();
    target.generation = host.generation;
    initialize(64, 64, &target);
    device.Clear(0, nullptr, D3DCLEAR_TARGET, 0, 1, 0);
    sg_shutdown();
    setup();
    sg_image_desc desc{};
    desc.width = desc.height = 1;
    desc.usage.color_attachment = true;
    auto replacement = sg_make_image(desc);
    shutdown();
    CHECK(sg_query_image_state(replacement) == SG_RESOURCESTATE_VALID);
    sg_shutdown();
    CHECK(errors == 0);
}
} // namespace

int main() {
    try {
        terrainStrip();
        pixels();
        blockCompression();
        render();
        return 0;
    } catch (const std::exception& e) {
        shutdown();
        if (sg_isvalid()) sg_shutdown();
        std::cerr << "Renderer test failed: " << e.what() << '\n';
        return 1;
    }
}
