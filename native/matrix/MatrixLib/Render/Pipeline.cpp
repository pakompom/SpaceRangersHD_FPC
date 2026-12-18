// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Backend.hpp"
#include "Material.hpp"
#include <cfloat>
#include <climits>
#include "Battle.glsl.h"
#include <bit>
#include <cstring>
#include <map>
#include <stdexcept>

namespace Matrix::Render {
namespace {
sg_buffer makeBuffer(const void* bytes, size_t size, bool indices) {
    sg_buffer_desc d{};
    d.size = size;
    d.usage.index_buffer = indices;
    d.usage.vertex_buffer = !indices;
    d.usage.write_transient = !bytes;
    d.label = indices ? "Matrix indices" : "Matrix vertices";
    if (bytes) d.data = {bytes, size};
    sg_buffer result{};
    onDevice([&] {
        result = sg_make_buffer(d);
        if (sg_query_buffer_state(result) != SG_RESOURCESTATE_VALID) {
            if (result.id) sg_destroy_buffer(result);
            throw std::runtime_error("Cannot allocate Matrix geometry");
        }
    });
    return result;
}

// Dynamic meshes and immediate draws share a pair of upload buffers per
// pass. Only one write per buffer, before the first binding, on every API.
struct Pages {
    struct Page {
        sg_buffer handle{};
        size_t capacity{};
    };
    std::vector<Page> pages;
    size_t next{};

    ~Pages() {
        if (hardware()) for (auto page : pages) if (page.handle.id) sg_destroy_buffer(page.handle);
    }
    sg_buffer prepare(size_t size, bool index) {
        if (!size) return {};
        if (next == pages.size()) pages.emplace_back();
        auto& page = pages[next++];
        if (page.capacity < size) {
            auto capacity = std::bit_ceil(size);
            sg_buffer handle = makeBuffer(nullptr, capacity, index);
            if (page.handle.id) onDevice([&] { sg_destroy_buffer(page.handle); });
            page = {handle, capacity};
        }
        return page.handle;
    }
};

struct Stream {
    Bytes bytes;
    sg_buffer handle{};

    void upload() const {
        if (bytes.empty()) return;
        sg_write_buffer_desc desc{};
        desc.src.data = {bytes.data(), bytes.size()};
        desc.dst.buffer = handle;
        sg_write_buffer_transient(desc);
    }
    int allocate(size_t size) {
        size_t offset = bytes.size();
        if (size > INT_MAX - offset || !size) throw std::runtime_error("Invalid Matrix stream size");
        bytes.resize((offset + size + 3) & ~size_t(3));
        return int(offset);
    }
    int append(const void* src, size_t size) {
        const auto offset = allocate(size);
        std::memcpy(bytes.data() + offset, src, size);
        return offset;
    }
    int appendInstances(std::span<const PropInstance> instances) {
        const auto offset = allocate(instances.size_bytes());
        auto* dst = bytes.data() + offset;
        // A robot leaning on a slope can have different axis lengths.
        // Store the inverse squared lengths in the unused affine row so
        // the vertex shader can form the inverse transpose without division.
        auto scale = [](float x, float y, float z) {
            float n = x*x + y*y + z*z;
            return n > 0 ? 1.f / n : 0.f;
        };
        for (auto item : instances) {
            auto& m = item.worldView;
            m._14 = scale(m._11, m._12, m._13);
            m._24 = scale(m._21, m._22, m._23);
            m._34 = scale(m._31, m._32, m._33);
            std::memcpy(dst, &item, sizeof(item));
            dst += sizeof(item);
        }
        return offset;
    }
};

// Only states that affect a pipeline should participate in its key. In
// particular, ignore stale stencil/blend modes when those tests are off.
struct Key {
    DWORD fvf;
    unsigned stride;
    sg_pixel_format color;
    sg_pixel_format depth = SG_PIXELFORMAT_DEPTH_STENCIL;
    int samples;
    sg_primitive_type type;
    sg_index_type indices;
    DWORD culling;
    DWORD writes;
    DWORD zFunc;
    bool zWrite;
    ShaderVariant shader;
    bool blending;
    DWORD src, dst;
    std::array<DWORD, D3DRS_CCW_STENCILPASS - D3DRS_STENCILENABLE + 1> stencil{};
    auto operator<=>(const Key&) const = default;
};

// The renderer only inserts pipelines. Entries stay valid for the
// lifetime of queued commands and per-variant lookup caches.
using Pipelines = std::map<Key, sg_pipeline>;
using Pipeline = Pipelines::value_type;

// A material uses up to six textures, one vertex stream and an optional
// instance stream. Keep only those slots in the recorded draw.
struct Bindings {
    sg_buffer vertex_buffers[2]{};
    int vertex_buffer_offsets[2]{};
    sg_buffer index_buffer{};
    int index_buffer_offset{};
    sg_view views[MaxTextures]{};
    sg_sampler samplers[MaxTextures]{};

    void apply(sg_bindings& out) const {
        std::copy_n(vertex_buffers, 2, out.vertex_buffers);
        std::copy_n(vertex_buffer_offsets, 2, out.vertex_buffer_offsets);
        out.index_buffer = index_buffer;
        out.index_buffer_offset = index_buffer_offset;
        std::copy_n(views, MaxTextures, out.views);
        std::copy_n(samplers, MaxTextures, out.samplers);
        sg_apply_bindings(out);
    }
};

struct Command {
    const Pipeline* pipeline{};
    Bindings bindings{};
    D3DVIEWPORT9 viewport{};
    union {
        model_t model{};
        mesh_model_t mesh;
    };
    union {
        compact_t compact{};
        material_t material;
    };
    ShaderVariant shader{};
    int first{}, count{}, baseVertex{};
    int instances = 1;
    bool indexed{};
};

Key keyFor(const DrawState& state, unsigned stride, sg_primitive_type type, sg_index_type indices) {
    const auto& r = state.render;
    const auto& f = frame();
    Key key{};
    key.fvf = state.fvf;
    key.stride = stride;
    key.color = f.color->host ? f.host.color : f.color->colorFormat();
    key.samples = f.color->host ? f.host.samples : 1;
    key.type = type;
    key.indices = indices;
    key.culling = r[D3DRS_CULLMODE];
    key.writes = r[D3DRS_COLORWRITEENABLE] & 15;
    if (f.color->mask()) key.writes = (key.writes >> 3) & 1;
    key.zFunc = r[D3DRS_ZENABLE] ? r[D3DRS_ZFUNC] : DWORD(D3DCMP_ALWAYS);
    key.zWrite = r[D3DRS_ZENABLE] && r[D3DRS_ZWRITEENABLE];
    // A zero source and unit destination preserve every channel.
    if (r[D3DRS_ALPHABLENDENABLE] && r[D3DRS_SRCBLEND] == D3DBLEND_ZERO && r[D3DRS_DESTBLEND] == D3DBLEND_ONE)
        key.writes = 0;
    key.blending = r[D3DRS_ALPHABLENDENABLE] && key.writes;
    if (key.blending) {
        key.src = r[D3DRS_SRCBLEND];
        key.dst = r[D3DRS_DESTBLEND];
    }
    if (r[D3DRS_STENCILENABLE])
        std::copy_n(&r[D3DRS_STENCILENABLE], key.stencil.size(), key.stencil.begin());
    return key;
}

sg_compare_func comparison(DWORD mode) {
    switch (mode) {
        case D3DCMP_EQUAL: return SG_COMPAREFUNC_EQUAL;
        case D3DCMP_NOTEQUAL: return SG_COMPAREFUNC_NOT_EQUAL;
        case D3DCMP_LESSEQUAL: return SG_COMPAREFUNC_LESS_EQUAL;
        case D3DCMP_GREATEREQUAL: return SG_COMPAREFUNC_GREATER_EQUAL;
        default: return SG_COMPAREFUNC_ALWAYS;
    }
}

sg_stencil_op stencilOp(DWORD op) {
    switch (op) {
        case D3DSTENCILOP_ZERO: return SG_STENCILOP_ZERO;
        case D3DSTENCILOP_REPLACE: return SG_STENCILOP_REPLACE;
        case D3DSTENCILOP_INCR: return SG_STENCILOP_INCR_WRAP;
        case D3DSTENCILOP_DECR: return SG_STENCILOP_DECR_WRAP;
        default: return SG_STENCILOP_KEEP;
    }
}

sg_blend_factor blend(DWORD mode, bool alpha) {
    switch (mode) {
        case D3DBLEND_ZERO: return SG_BLENDFACTOR_ZERO;
        case D3DBLEND_SRCALPHA: return SG_BLENDFACTOR_SRC_ALPHA;
        case D3DBLEND_INVSRCALPHA: return SG_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
        case D3DBLEND_SRCCOLOR: return alpha ? SG_BLENDFACTOR_SRC_ALPHA : SG_BLENDFACTOR_SRC_COLOR;
        case D3DBLEND_DESTALPHA: return SG_BLENDFACTOR_DST_ALPHA;
        case D3DBLEND_INVDESTALPHA: return SG_BLENDFACTOR_ONE_MINUS_DST_ALPHA;
        default: return SG_BLENDFACTOR_ONE;
    }
}

sg_vertex_layout_state layout(DWORD fvf, unsigned stride) {
    sg_vertex_layout_state result{};
    result.buffers[0].stride = int(stride);
    // Alias missing inputs to bytes of the mandatory position. Their values
    // are ignored by the shader, keeping original streams byte-for-byte intact.
    auto* a = result.attrs;
    int offset = (fvf & 14) == D3DFVF_XYZ ? 12 : 16;
    a[ATTR_battle_position] = {0, 0, transformed(fvf) ? SG_VERTEXFORMAT_FLOAT4 : SG_VERTEXFORMAT_FLOAT3};
    a[ATTR_battle_normal] = {0, (fvf & D3DFVF_NORMAL) ? offset : 0, SG_VERTEXFORMAT_FLOAT3};
    if (fvf & D3DFVF_NORMAL) offset += 12;
    a[ATTR_battle_color] = {0, (fvf & D3DFVF_DIFFUSE) ? offset : 4, SG_VERTEXFORMAT_UBYTE4N};
    if (fvf & D3DFVF_DIFFUSE) offset += 4;
    unsigned texCount = (fvf >> 8) & 15;
    a[ATTR_battle_uv0] = {0, texCount ? offset : 4,
                          (fvf & D3DFVF_TEXCOORDSIZE3(0)) ? SG_VERTEXFORMAT_FLOAT3 : SG_VERTEXFORMAT_FLOAT2};
    if (texCount) offset += (fvf & D3DFVF_TEXCOORDSIZE3(0)) ? 12 : 8;
    a[ATTR_battle_uv1] = {0, texCount > 1 ? offset : 4, SG_VERTEXFORMAT_FLOAT2};
    if (texCount > 1) offset += 8;
    if (unsigned(offset) > stride) throw std::runtime_error("Invalid Matrix vertex stride");
    return result;
}

sg_pipeline makePipeline(const Key& key, sg_shader shader) {
    sg_pipeline_desc d{};
    d.label = "Matrix material";
    if (meshProgram(key.shader.program)) {
        static_assert(ATTR_mesh_position == ATTR_props_position && ATTR_mesh_normal == ATTR_props_normal &&
                      ATTR_mesh_uv0 == ATTR_props_uv0);
        if (key.stride < 32) throw std::runtime_error("Invalid Matrix mesh stride");
        d.layout.buffers[0].stride = int(key.stride);
        d.layout.attrs[ATTR_mesh_position] = {0, 0, SG_VERTEXFORMAT_FLOAT3};
        d.layout.attrs[ATTR_mesh_normal] = {0, 12, SG_VERTEXFORMAT_FLOAT3};
        d.layout.attrs[ATTR_mesh_uv0] = {0, 24, SG_VERTEXFORMAT_FLOAT2};
        if (key.shader.instanced) {
            d.layout.buffers[1] = {sizeof(PropInstance), SG_VERTEXSTEP_PER_INSTANCE, 1};
            for (int i = 0; i < 4; ++i)
                d.layout.attrs[ATTR_props_c0 + i] = {1, i * 16, SG_VERTEXFORMAT_FLOAT4};
            d.layout.attrs[ATTR_props_color] = {1, offsetof(PropInstance, color), SG_VERTEXFORMAT_UBYTE4N};
        }
    } else if (key.shader.program == Program::Unlit || key.shader.program == Program::Color) {
        static_assert(ATTR_color_position == ATTR_unlit_position && ATTR_color_color == ATTR_unlit_color);
        const auto all = layout(key.fvf, key.stride);
        d.layout.buffers[0] = all.buffers[0];
        d.layout.attrs[ATTR_unlit_position] = all.attrs[ATTR_battle_position];
        d.layout.attrs[ATTR_unlit_color] = all.attrs[ATTR_battle_color];
        if (key.shader.program == Program::Unlit)
            d.layout.attrs[ATTR_unlit_uv0] = all.attrs[ATTR_battle_uv0];
    } else if (key.shader.program == Program::Projected) {
        d.layout.buffers[0].stride = int(key.stride);
        if (key.stride != sizeof(ProjectedVertex)) throw std::runtime_error("Invalid Matrix receiver stride");
        d.layout.attrs[ATTR_projected_position] = {0, offsetof(ProjectedVertex, v), SG_VERTEXFORMAT_FLOAT3};
        d.layout.attrs[ATTR_projected_coords] = {0, offsetof(ProjectedVertex, tu), SG_VERTEXFORMAT_FLOAT3};
        d.layout.attrs[ATTR_projected_corner] = {0, offsetof(ProjectedVertex, x), SG_VERTEXFORMAT_FLOAT2};
    } else if (key.shader.program == Program::Volume) {
        d.layout.buffers[0].stride = int(key.stride);
        d.layout.attrs[ATTR_volume_position].format = key.stride == 16 ? SG_VERTEXFORMAT_FLOAT4 : SG_VERTEXFORMAT_FLOAT3;
    } else {
        d.layout = layout(key.fvf, key.stride);
    }
    d.shader = shader;
    d.primitive_type = key.type;
    d.index_type = key.indices;
    d.sample_count = key.samples;
    d.face_winding = SG_FACEWINDING_CW;
    d.cull_mode = key.culling == D3DCULL_CCW ? SG_CULLMODE_BACK :
                  key.culling == D3DCULL_CW ? SG_CULLMODE_FRONT : SG_CULLMODE_NONE;
    auto& color = d.colors[0];
    color.pixel_format = key.color;
    color.write_mask = key.writes ? sg_color_mask(key.writes) : SG_COLORMASK_NONE;
    if (key.blending) {
        color.blend.enabled = true;
        color.blend.src_factor_rgb = blend(key.src, false);
        color.blend.src_factor_alpha = blend(key.src, true);
        color.blend.dst_factor_rgb = blend(key.dst, false);
        color.blend.dst_factor_alpha = blend(key.dst, true);
    }
    d.depth.pixel_format = key.depth;
    d.depth.compare = comparison(key.zFunc);
    d.depth.write_enabled = key.zWrite;
    if (key.stencil[0]) {
        auto get = [&](unsigned s) { return key.stencil[s - D3DRS_STENCILENABLE]; };
        auto face = [&](unsigned start) {
            sg_stencil_face_state f{};
            f.compare = comparison(get(start));
            f.fail_op = stencilOp(get(start + 1));
            f.depth_fail_op = stencilOp(get(start + 2));
            f.pass_op = stencilOp(get(start + 3));
            return f;
        };
        auto& s = d.stencil;
        s.enabled = true;
        s.read_mask = uint8_t(get(D3DRS_STENCILMASK));
        s.write_mask = uint8_t(get(D3DRS_STENCILWRITEMASK));
        s.ref = uint8_t(get(D3DRS_STENCILREF));
        s.front = face(D3DRS_STENCILFUNC);
        s.back = get(D3DRS_TWOSIDEDSTENCILMODE) ? face(D3DRS_CCW_STENCILFUNC) : s.front;
    }
    sg_pipeline result{};
    onDevice([&] {
        result = sg_make_pipeline(d);
        if (sg_query_pipeline_state(result) != SG_RESOURCESTATE_VALID) {
            if (result.id) sg_destroy_pipeline(result);
            throw std::runtime_error("Cannot allocate Matrix pipeline");
        }
    });
    return result;
}

sg_sampler makeSampler(const Sampler& s) {
    sg_sampler_desc d{};
    auto wrap = [](DWORD address) { return address == D3DTADDRESS_CLAMP ? SG_WRAP_CLAMP_TO_EDGE : SG_WRAP_REPEAT; };
    auto filter = [](DWORD f) { return f >= D3DTEXF_LINEAR ? SG_FILTER_LINEAR : SG_FILTER_NEAREST; };
    d.wrap_u = wrap(s[D3DSAMP_ADDRESSU]);
    d.wrap_v = wrap(s[D3DSAMP_ADDRESSV]);
    d.mag_filter = filter(s[D3DSAMP_MAGFILTER]);
    d.min_filter = filter(s[D3DSAMP_MINFILTER]);
    d.mipmap_filter = filter(s[D3DSAMP_MIPFILTER]);
    if (s[D3DSAMP_MIPFILTER] == D3DTEXF_NONE) d.max_lod = 0.001f;
    if (s[D3DSAMP_MINFILTER] == D3DTEXF_ANISOTROPIC) {
        d.max_anisotropy = std::clamp(s[D3DSAMP_MAXANISOTROPY], DWORD(1), DWORD(16));
        d.min_filter = d.mag_filter = d.mipmap_filter = SG_FILTER_LINEAR;
    }
    sg_sampler sampler{};
    onDevice([&] {
        sampler = sg_make_sampler(d);
        if (sg_query_sampler_state(sampler) != SG_RESOURCESTATE_VALID) {
            if (sampler.id) sg_destroy_sampler(sampler);
            throw std::runtime_error("Cannot allocate Matrix sampler");
        }
    });
    return sampler;
}

// Metal aligns each uniform block separately, by up to 256 bytes. Reserve
// the cost of the selected shader. Most draws use the smaller material.
constexpr size_t vertexBytes(Program program) {
    if (meshProgram(program)) return sizeof(mesh_model_t);
    if (program == Program::Volume || program == Program::Modulate ||
        program == Program::Unlit || program == Program::Color || program == Program::Projected) return sizeof(basic_t);
    return sizeof(model_t);
}

constexpr size_t uniformBytes(Program program) {
    auto aligned = [](size_t bytes) { return (bytes + 255) & ~size_t(255); };
    const bool vertexOnly = program == Program::Volume || program == Program::Color;
    return aligned(vertexBytes(program)) +
           (vertexOnly ? 0 : aligned(program == Program::Combiner ? sizeof(material_t) : sizeof(compact_t)));
}

// Uploads and playback use only a sealed packet. No access to mutable
// scene state, including the logical viewport or the next frame's streams.
struct Submission {
    sg_pass pass{};
    Stream vertices, indices;
    std::vector<Command> commands;
    // A lock or texture replacement can retire the last owner mid-pass.
    // Pin each referenced version once, even across many draws.
    std::vector<std::shared_ptr<void>> resources;
    void draw();
    void clear() {
        vertices.bytes.clear();
        indices.bytes.clear();
        commands.clear();
        resources.clear();
    }
};

struct Renderer {
    Submission recording, inFlight;
    Pipelines pipelines;
    // Cutout and solid shaders share a layout and uniform blocks. Cache
    // the most recent pipeline for each variant.
    struct Variant {
        sg_shader shader{};
        const Pipeline* last{};
        void load(const sg_shader_desc* desc) {
            shader = sg_make_shader(desc);
            if (sg_query_shader_state(shader) != SG_RESOURCESTATE_VALID)
                throw std::runtime_error("Cannot initialize Matrix shader");
        }
        ~Variant() { if (shader.id && hardware()) sg_destroy_shader(shader); }
    };
    Variant shaders[size_t(Program::Count)][2][2];
    std::map<Sampler, sg_sampler> samplers;
    std::array<const decltype(samplers)::value_type*, MaxTextures> lastSampler{};
    sg_sampler whiteSampler{};
    std::map<std::pair<unsigned, unsigned>, Image> depths;
    Image white;
    // Keep mesh offsets in the vertex binding on GLES. Even 3.2 drivers
    // can stall with GL_OUT_OF_MEMORY in batches with large vertex bases.
    const bool useBaseVertex = sg_query_backend() != SG_BACKEND_GLES3 && sg_query_features().draw_base_vertex;
    Pages vertexPages, indexPages;
    template<class T>
    void pin(const std::shared_ptr<T>& resource);

    sg_pass_action action{};
    bool needsClear{};
    // Map initialization can draw many frames' worth of offscreen shadow
    // and minimap layers before the first present.
    size_t budget{}, pending{}, submitted{};
    uint64_t submission{};

    void reserve(size_t bytes) {
        const auto& device = *frame().host.device;
        if (submission == device.frame && submitted + bytes > budget) onDevice([&] { device.commit(); });
        if (submission != device.frame) {
            submission = device.frame;
            vertexPages.next = indexPages.next = submitted = 0;
        }
        submitted += bytes;
    }

    Renderer() {
        // Leave headroom for the host's final compositing pass.
        const auto capacity = size_t(sg_query_desc().uniform_buffer_size);
        budget = std::max(uniformBytes(Program::Combiner), capacity - capacity / 8);
        white.pixels = {1, 1, 1, D3DFMT_A8R8G8B8, SG_PIXELFORMAT_NONE, {255,255,255,255}};
        white.ensureResident();
        auto backend = sg_query_backend();
        if (backend == SG_BACKEND_DUMMY) backend = SG_BACKEND_GLCORE;
        using Descriptor = const sg_shader_desc* (*)(sg_backend);
        auto load = [&](Program program, Descriptor solid, Descriptor cutout = nullptr, bool instanced = false) {
            auto& pair = shaders[size_t(program)][instanced];
            pair[0].load(solid(backend));
            if (cutout) pair[1].load(cutout(backend));
        };
        load(Program::Combiner, battle_shader_desc);
        load(Program::Modulate, simple_no_test_shader_desc, simple_shader_desc);
        load(Program::Surface, surface_no_test_shader_desc, surface_shader_desc);
        load(Program::Skin, skin_shader_desc);
        load(Program::Volume, volume_shader_desc);
        load(Program::Unlit, unlit_shader_desc);
        load(Program::Color, color_shader_desc);
        load(Program::Projected, projected_shader_desc);
        load(Program::Mesh, mesh_no_test_shader_desc, mesh_shader_desc);
        load(Program::Paint, paint_shader_desc);
        load(Program::Mirror, mirror_no_test_shader_desc, mirror_shader_desc);
        load(Program::Backlit, backlit_shader_desc);
        load(Program::Mesh, props_no_test_shader_desc, props_shader_desc, true);
        load(Program::Paint, props_paint_shader_desc, nullptr, true);
        load(Program::Mirror, props_mirror_no_test_shader_desc, props_mirror_shader_desc, true);
        load(Program::Backlit, props_backlit_shader_desc, nullptr, true);
    }
    ~Renderer() {
        if (!hardware()) return;
        for (auto& [key, pipeline] : pipelines) sg_destroy_pipeline(pipeline);
        for (auto& [key, sampler] : samplers) sg_destroy_sampler(sampler);
    }

    const Pipeline* pipeline(const Key& key) {
        auto& [shader, last] = shaders[size_t(key.shader.program)][key.shader.instanced][key.shader.cutout];
        if (last && last->first == key) return last;
        auto& node = *pipelines.try_emplace(key).first;
        if (!node.second.id) node.second = makePipeline(key, shader);
        last = &node;
        return last;
    }
    sg_sampler sampler(Sampler s, unsigned slot) {
        s[D3DSAMP_MIPMAPLODBIAS] = 0; // shader parameter
        auto& last = lastSampler[slot];
        if (last && last->first == s) return last->second;
        auto& node = *samplers.try_emplace(s).first;
        if (!node.second.id) node.second = makeSampler(s);
        last = &node;
        return node.second;
    }

    void bindWhite(Command& cmd, unsigned slot) {
        if (!whiteSampler.id) whiteSampler = sampler({}, slot);
        cmd.bindings.views[slot] = white.gpu->texture;
        cmd.bindings.samplers[slot] = whiteSampler;
    }
    void bindImage(Command& cmd, unsigned slot, Image& image, const Sampler& desc) {
        image.ensureResident();
        pin(image.gpu);
        cmd.bindings.views[slot] = image.gpu->texture;
        cmd.bindings.samplers[slot] = sampler(desc, slot);
    }
};

std::unique_ptr<Renderer> backend;
uint64_t passId = 1;

template<class T>
void Renderer::pin(const std::shared_ptr<T>& resource) {
    if (resource->pinnedPass == passId) return;
    recording.resources.emplace_back(resource);
    resource->pinnedPass = passId;
}

Renderer& renderer() {
    if (!backend) backend = std::make_unique<Renderer>();
    return *backend;
}

void set(float* out, float x, float y, float z, float w) {
    out[0] = x;
    out[1] = y;
    out[2] = z;
    out[3] = w;
}

void unpack(float* out, DWORD color) {
    constexpr float scale = 1.0f / 255;
    set(out, ((color >> 16) & 255) * scale, ((color >> 8) & 255) * scale,
        (color & 255) * scale, (color >> 24) * scale);
}

void modelUniforms(Command& cmd, const DrawState& state, const PropInstance* prop = nullptr) {
    auto& r = state.render;
    auto& v = state.viewport;
    const auto& view = state.matrix[D3DTS_VIEW];
    D3DMATRIX wv;
    if (prop) wv = prop->worldView;
    else D3DXMatrixMultiply(&wv, &state.matrix[D3DTS_WORLD], &view);
    // MatrixMath uses row vectors. The equivalent column-major shader
    // transform has the same bytes and doesn't need a runtime transpose.
    bool screen = transformed(state.fvf);
    auto common = [&](auto& dst) {
        static_assert(sizeof(wv) == sizeof(dst.worldView));
        if (!cmd.shader.instanced) std::memcpy(dst.worldView, &wv, sizeof(wv));
        std::memcpy(dst.projection, &state.matrix[D3DTS_PROJECTION], sizeof(wv));
        if (cmd.shader.program == Program::Volume) return;
        if (!r[D3DRS_LIGHTING] || screen) {
            set(dst.ambient, 1, 1, 1, 1);
            dst.lightColor[3] = 1;
            return;
        }
        const auto& material = state.material;
        const auto& light = state.light;
        const auto& dir = state.viewLight;
        set(dst.lightDir, dir.x, dir.y, dir.z, 1);
        auto d = state.lightEnabled ? light.Diffuse : D3DCOLORVALUE{};
        auto a = state.lightEnabled ? light.Ambient : D3DCOLORVALUE{};
        set(dst.lightColor, d.r * material.Diffuse.r, d.g * material.Diffuse.g,
            d.b * material.Diffuse.b, material.Diffuse.a);
        unpack(dst.ambient, r[D3DRS_AMBIENT]);
        dst.ambient[0] = (dst.ambient[0] + a.r) * material.Ambient.r + material.Emissive.r;
        dst.ambient[1] = (dst.ambient[1] + a.g) * material.Ambient.g + material.Emissive.g;
        dst.ambient[2] = (dst.ambient[2] + a.b) * material.Ambient.b + material.Emissive.b;
    };
    if (meshProgram(cmd.shader.program)) {
        cmd.mesh = {};
        auto& dst = cmd.mesh;
        common(dst);
        // Instanced draws already carry their transform and normal scales
        // in the vertex stream. Keep their unused uniform fields zero.
        if (!cmd.shader.instanced) {
            const D3DXVECTOR3 x(wv._11, wv._12, wv._13), y(wv._21, wv._22, wv._23), z(wv._31, wv._32, wv._33);
            D3DXVECTOR3 a, b, c;
            D3DXVec3Cross(&a, &y, &z);
            D3DXVec3Cross(&b, &z, &x);
            D3DXVec3Cross(&c, &x, &y);
            float det = D3DXVec3Dot(&a, &x);
            float inv = det == 0 ? 0 : 1 / det;
            set(dst.normalBasis[0], a.x * inv, a.y * inv, a.z * inv, 0);
            set(dst.normalBasis[1], b.x * inv, b.y * inv, b.z * inv, 0);
            set(dst.normalBasis[2], c.x * inv, c.y * inv, c.z * inv, 0);
        }
        dst.normalBasis[0][3] = float(v.Width);
        dst.normalBasis[1][3] = float(v.Height);
        dst.normalBasis[2][3] = inverted();
        dst.lightDir[3] = !!r[D3DRS_NORMALIZENORMALS];
        if (cmd.shader.program == Program::Mirror || cmd.shader.program == Program::Backlit) {
            const auto& m = state.matrix[D3DTS_TEXTURE1];
            set(dst.reflection[0], m._11, m._21, m._31, m._41);
            set(dst.reflection[1], m._12, m._22, m._32, m._42);
        }
    } else {
        auto& dst = cmd.model;
        common(dst);
        set(dst.viewport, float(v.X), float(v.Y), float(v.Width), float(v.Height));
        if (cmd.shader.program == Program::Volume) {
            dst.attributes[3] = inverted();
            return;
        }
        if (cmd.shader.program == Program::Unlit || cmd.shader.program == Program::Color) {
            // The unlit vertex program reuses the basic block's light color
            // as its constant multiplier. No per-fragment tint is needed.
            const auto& mask = cmd.compact.mask;
            const bool diffuse = state.fvf & D3DFVF_DIFFUSE;
            set(dst.attributes, screen, diffuse ? mask[2] : 0, diffuse ? mask[3] : 0, inverted());
            std::copy_n(cmd.compact.tint, 4, dst.lightColor);
            return;
        }
        // A normal in the input does not imply a lighting or UV operation
        // uses it. Avoid both the inverse and the eye vector on unlit terrain.
        bool needNormal = dst.lightDir[3] != 0;
        bool reflection = false;
        const unsigned layers = cmd.shader.program == Program::Modulate ? 1 : MaxTextures;
        for (unsigned i = 0; i < layers; ++i) {
            float source = dst.uvData[3 * i][0];
            needNormal |= source == 2 || source == 3;
            reflection |= source == 3;
        }
        dst.ambient[3] = reflection;
        float normal = needNormal && (state.fvf & D3DFVF_NORMAL) ? (r[D3DRS_NORMALIZENORMALS] ? 2 : 1) : 0;
        set(dst.attributes, screen, !!(state.fvf & D3DFVF_DIFFUSE), normal, inverted());
    }
}

TextureChannels bindTextures(Command& cmd, const DrawState& state, Renderer& renderer, const Image& target,
                             const MaterialPlan& plan, unsigned count, bool test) {
    TextureChannels textures{};
    textures.maskTarget = target.mask();
    const auto slots = plan.slots(test);
    for (unsigned i = 0; i < slots; ++i) {
        const auto& image = state.textures[i];
        if (plan.samples(i, count) && image && image.get() != &target && !image->host) {
            if (image->mask()) textures.masks |= 1u << i;
            renderer.bindImage(cmd, i, *image, state.samplers[i]);
            if (test && image->gpu->opaque) textures.opaque |= 1u << i;
            if (meshProgram(plan.program)) continue;
            const auto& stage = state.stages[i];
            unsigned coord = stage[D3DTSS_TEXCOORDINDEX];
            float source = (coord & 0xffff0000) == D3DTSS_TCI_CAMERASPACENORMAL ? 2 :
                           (coord & 0xffff0000) == D3DTSS_TCI_CAMERASPACEREFLECTIONVECTOR ? 3 :
                           coord == 1 ? 1 : (state.fvf & D3DFVF_TEXCOORDSIZE3(0)) ? 4 : 0;
            bool transform = stage[D3DTSS_TEXTURETRANSFORMFLAGS] != D3DTTFF_DISABLE;
            set(cmd.model.uvData[i * 3], source, transform, image->target() && inverted(), 1);
            if (transform) {
                auto& m = state.matrix[D3DTS_TEXTURE0 + i];
                set(cmd.model.uvData[i * 3 + 1], m._11, m._21, m._31, m._41);
                set(cmd.model.uvData[i * 3 + 2], m._12, m._22, m._32, m._42);
            }
        } else {
            renderer.bindWhite(cmd, i);
        }
    }
    return textures;
}

void prepareMaterial(Command& cmd, const DrawState& state, Renderer& renderer, const Image& target,
                     const PropInstance* prop = nullptr) {
    unsigned count = 0;
    while (count < MaxStages && state.stages[count][D3DTSS_COLOROP] != D3DTOP_DISABLE) ++count;
    const auto& r = state.render;
    const bool test = r[D3DRS_ALPHATESTENABLE] && r[D3DRS_ALPHAFUNC] == D3DCMP_GREATEREQUAL && r[D3DRS_ALPHAREF];
    const auto plan = specialize(state, count, test);

    const auto textures = bindTextures(cmd, state, renderer, target, plan, count, test);
    cmd.shader = selectShader(state, plan, test, textures);

    const bool full = plan.program == Program::Combiner;
    if (full) cmd.material = {};
    auto* factor = full ? cmd.material.factor : cmd.compact.tint;
    auto* controls = full ? cmd.material.controls : cmd.compact.params;
    auto* channels = full ? cmd.material.channels : cmd.compact.channels;
    unpack(factor, prop ? prop->color : r[D3DRS_TEXTUREFACTOR]);
    unpack(full ? cmd.material.fogColor : cmd.compact.fog, r[D3DRS_FOGCOLOR]);
    // MSAA can extrapolate vertex alpha below zero at partially covered edges.
    // A zero cutoff would discard those samples even with alpha testing disabled.
    controls[1] = test ? (float(r[D3DRS_ALPHAREF]) - 0.5f) / 255.0f : -FLT_MAX;
    if (r[D3DRS_FOGENABLE]) {
        float start = std::bit_cast<float>(r[D3DRS_FOGSTART]);
        float end = std::bit_cast<float>(r[D3DRS_FOGEND]);
        controls[2] = start;
        if (start != end) controls[3] = 1.0f / (end - start);
    }
    auto bias = [&](unsigned i) { return std::bit_cast<float>(state.samplers[i][D3DSAMP_MIPMAPLODBIAS]); };
    if (full) {
        controls[0] = float(count);
        for (unsigned i = 0; i < count; ++i) {
            const auto& s = state.stages[i];
            set(cmd.material.rgbOps[i], s[D3DTSS_COLOROP], s[D3DTSS_COLORARG1], s[D3DTSS_COLORARG2],
                s[D3DTSS_RESULTARG] == D3DTA_TEMP);
            set(cmd.material.alphaOps[i], s[D3DTSS_ALPHAOP], s[D3DTSS_ALPHAARG1], s[D3DTSS_ALPHAARG2], bias(i));
        }
    } else {
        if (!(plan.rgb & Factor)) factor[0] = factor[1] = factor[2] = 1;
        if (!(plan.alpha & Factor)) factor[3] = 1;
        if (plan.program == Program::Modulate || plan.program == Program::Mesh) {
            controls[0] = bias(0);
            set(cmd.compact.mask, !!(plan.rgb & TextureSample), !!(plan.alpha & TextureSample),
                !!(plan.rgb & Diffuse), !!(plan.alpha & Diffuse));
        } else {
            controls[0] = float(plan.surface);
            channels[2] = plan.layers ? float(plan.layers) : float(!!(plan.alpha & Diffuse));
            channels[3] = float(plan.opacity);
            set(cmd.compact.mask, bias(0), bias(1), bias(2), bias(3));
            if (plan.program == Program::Skin || plan.program == Program::Backlit) {
                controls[0] = bias(4);
                controls[1] = bias(5); // This program never performs an alpha test.
                if (plan.program == Program::Backlit) {
                    factor[3] = 0;
                    channels[2] = state.matrix[D3DTS_TEXTURE5]._31;
                    channels[3] = state.matrix[D3DTS_TEXTURE5]._32;
                }
            }
        }
    }

    channels[0] = float(textures.masks);
    channels[1] = textures.maskTarget;
    if (cmd.shader.program == Program::Projected) {
        // The projected shader uses the fog slots for the half-texel inset.
        controls[2] = .5f / state.textures[0]->pixels.width;
        controls[3] = .5f / state.textures[0]->pixels.height;
    } else if (cmd.shader.program == Program::Color) {
        cmd.bindings.views[0] = {};
        cmd.bindings.samplers[0] = {};
    } else if (test && cmd.shader.program == Program::Mirror && !cmd.shader.cutout) {
        // The solid reflection shader has one extra optional paint slot.
        renderer.bindWhite(cmd, 3);
    }
}

void applyUniforms(const Command& cmd, const Command* previous = nullptr) {
    if (meshProgram(cmd.shader.program)) {
        if (!previous || std::memcmp(&previous->mesh, &cmd.mesh, sizeof(cmd.mesh)))
            sg_apply_uniforms(UB_mesh_model, {&cmd.mesh, sizeof(cmd.mesh)});
    } else {
        static_assert(UB_basic == UB_model && offsetof(model_t, uvData) == offsetof(basic_t, uvData));
        auto bytes = vertexBytes(cmd.shader.program);
        if (!previous || std::memcmp(&previous->model, &cmd.model, bytes))
            sg_apply_uniforms(UB_model, {&cmd.model, bytes});
    }
    if (cmd.shader.program == Program::Volume || cmd.shader.program == Program::Color) return;
    if (cmd.shader.program != Program::Combiner) {
        if (!previous || std::memcmp(&previous->compact, &cmd.compact, sizeof(cmd.compact)))
            sg_apply_uniforms(UB_compact, {&cmd.compact, sizeof(cmd.compact)});
    } else if (!previous || std::memcmp(&previous->material, &cmd.material, sizeof(cmd.material))) {
        sg_apply_uniforms(UB_material, {&cmd.material, sizeof(cmd.material)});
    }
}

void bindBuffer(Geometry& src, Stream& stream, Renderer& renderer,
                sg_buffer& handle, int& offset) {
    if (src.dynamic) {
        // A NOOVERWRITE lock appends to a CPU buffer. Only snapshot bytes
        // addressable from this draw's base. A later draw may need an
        // earlier base, but queued commands keep their own offsets.
        if (src.streamPass != passId || src.revision != src.streamRevision || offset < src.streamStart) {
            src.streamOffset = stream.append(src.bytes.data() + offset, src.written - offset);
            src.streamStart = offset;
            src.streamPass = passId;
            src.streamRevision = src.revision;
        }
        offset = src.streamOffset + (offset - src.streamStart);
    } else {
        if (!src.gpu || src.gpu->generation != generation()) {
            auto storage = std::make_shared<BufferStorage>();
            storage->generation = generation();
            storage->handle = makeBuffer(src.bytes.data(), src.bytes.size(), src.index);
            src.gpu = std::move(storage);
        }
        renderer.pin(src.gpu);
        handle = src.gpu->handle;
    }
}

sg_primitive_type topology(D3DPRIMITIVETYPE type) {
    switch (type) {
        case D3DPT_TRIANGLELIST: return SG_PRIMITIVETYPE_TRIANGLES;
        case D3DPT_TRIANGLESTRIP: return SG_PRIMITIVETYPE_TRIANGLE_STRIP;
        case D3DPT_LINELIST: return SG_PRIMITIVETYPE_LINES;
        case D3DPT_LINESTRIP: return SG_PRIMITIVETYPE_LINE_STRIP;
        case D3DPT_POINTLIST: return SG_PRIMITIVETYPE_POINTS;
        default: throw std::runtime_error("Invalid Matrix primitive type");
    }
}

// Triangle fans and wireframe selection borders are not portable GPU
// topologies. Expand only their indices, without reformatting vertices.
void expand(Command& cmd, const Batch& draw, const DrawState& state, Stream& stream, bool lines) {
    auto index = [&](unsigned i) {
        i += draw.first;
        if (draw.indexFormat == D3DFMT_UNKNOWN) return i;
        auto src = draw.indices ? static_cast<const uint8_t*>(draw.indices) : state.indices->bytes.data();
        if (draw.indexFormat == D3DFMT_INDEX32) {
            uint32_t v;
            std::memcpy(&v, src + size_t(i) * 4, 4);
            return unsigned(v);
        }
        uint16_t v;
        std::memcpy(&v, src + size_t(i) * 2, 2);
        return unsigned(v);
    };
    unsigned triangles = draw.primitive == D3DPT_TRIANGLELIST ? draw.count / 3 : draw.count - 2;
    std::vector<uint32_t> result;
    result.reserve(triangles * (lines ? 6 : 3));
    for (unsigned i = 0; i < triangles; ++i) {
        unsigned base = draw.primitive == D3DPT_TRIANGLELIST ? i * 3 : i;
        unsigned a = index(draw.primitive == D3DPT_TRIANGLEFAN ? 0 : base);
        unsigned b = index(base + 1), c = index(base + 2);
        if (lines) result.insert(result.end(), {a,b,b,c,c,a});
        else result.insert(result.end(), {a,b,c});
    }
    cmd.bindings.index_buffer_offset = stream.append(result.data(), result.size() * sizeof(uint32_t));
    cmd.first = 0;
    cmd.count = int(result.size());
}

void bindGeometry(Command& cmd, const DrawState& state, Batch draw, Renderer& renderer) {
    auto& b = cmd.bindings;
    auto& offset = b.vertex_buffer_offsets[0];
    auto format = draw.indexFormat == D3DFMT_INDEX16 ? SG_INDEXTYPE_UINT16 :
                  draw.indexFormat == D3DFMT_INDEX32 ? SG_INDEXTYPE_UINT32 : SG_INDEXTYPE_NONE;
    cmd.first = int(draw.first);
    cmd.count = int(draw.count);
    if (!draw.stride || draw.count > INT_MAX || draw.first > INT_MAX)
        throw std::runtime_error("Invalid Matrix draw range");
    if (draw.vertices) {
        const auto count = format == SG_INDEXTYPE_NONE ? draw.count : draw.vertexCount;
        if (count > INT_MAX / draw.stride) throw std::runtime_error("Invalid Matrix vertex count");
        offset = renderer.recording.vertices.append(draw.vertices, size_t(draw.stride) * count);
    } else {
        if (!state.vertices) throw std::runtime_error("Matrix draw without a vertex buffer");
        int64_t start = int64_t(state.vertexOffset) + int64_t(draw.base) * draw.stride;
        const auto size = state.vertices->dynamic ? state.vertices->written : state.vertices->bytes.size();
        if (start < 0 || start > INT_MAX || uint64_t(start) >= size)
            throw std::runtime_error("Matrix vertex offset out of range");
        if (format == SG_INDEXTYPE_NONE && uint64_t(draw.first) + draw.count > (size - start) / draw.stride)
            throw std::runtime_error("Matrix vertex range out of bounds");
        if (format == SG_INDEXTYPE_NONE && state.vertices->dynamic) {
            start += int64_t(draw.first) * draw.stride;
            if (start > INT_MAX) throw std::runtime_error("Invalid Matrix vertex offset");
            cmd.first = draw.first = 0;
        }
        offset = int(start);
        bindBuffer(*state.vertices, renderer.recording.vertices, renderer, b.vertex_buffers[0], offset);
    }
    if (format != SG_INDEXTYPE_NONE && !draw.indices) {
        const auto end = (uint64_t(draw.first) + draw.count) * (format == SG_INDEXTYPE_UINT16 ? 2 : 4);
        if (!state.indices || end > (state.indices->dynamic ? state.indices->written : state.indices->bytes.size()))
            throw std::runtime_error("Matrix index range out of bounds");
    }
    bool wire = state.render[D3DRS_FILLMODE] == D3DFILL_WIREFRAME && draw.primitive >= D3DPT_TRIANGLELIST;
    sg_primitive_type primitive;
    if (wire || draw.primitive == D3DPT_TRIANGLEFAN) {
        expand(cmd, draw, state, renderer.recording.indices, wire);
        format = SG_INDEXTYPE_UINT32;
        primitive = wire ? SG_PRIMITIVETYPE_LINES : SG_PRIMITIVETYPE_TRIANGLES;
    } else {
        primitive = topology(draw.primitive);
        if (draw.indices) {
            size_t bytes = size_t(draw.count) * (format == SG_INDEXTYPE_UINT16 ? 2 : 4);
            b.index_buffer_offset = renderer.recording.indices.append(draw.indices, bytes);
        } else if (format != SG_INDEXTYPE_NONE) {
            bindBuffer(*state.indices, renderer.recording.indices, renderer, b.index_buffer, b.index_buffer_offset);
        }
    }
    cmd.indexed = format != SG_INDEXTYPE_NONE;
    // A base vertex lets successive meshes keep the same page binding.
    if (cmd.indexed && renderer.useBaseVertex && !(draw.stride & 3)) {
        cmd.baseVertex = int(offset / draw.stride);
        offset %= draw.stride;
    }
    auto& byteOffset = cmd.indexed ? b.index_buffer_offset : offset;
    const UINT unit = cmd.indexed ? (format == SG_INDEXTYPE_UINT16 ? 2u : 4u) : draw.stride;
    if (byteOffset && (cmd.indexed || !(unit & 3))) {
        const int skip = int(byteOffset / unit);
        if (skip > INT_MAX - cmd.first) throw std::runtime_error("Invalid Matrix draw offset");
        cmd.first += skip;
        byteOffset %= unit;
    }
    auto key = keyFor(state, draw.stride, primitive, format);
    if (!key.writes && key.fvf == D3DFVF_XYZ && cmd.shader.program == Program::Modulate && !cmd.shader.cutout) {
        cmd.shader.program = Program::Volume;
        cmd.model.lightDir[3] = 0;
        cmd.bindings.views[0] = {};
        cmd.bindings.samplers[0] = {};
    }
    if (cmd.shader.instanced) {
        std::fill_n(cmd.compact.tint, 3, 1.0f);
        cmd.instances = int(state.props.size());
        b.vertex_buffer_offsets[1] = renderer.recording.vertices.appendInstances(state.props);
    }
    key.shader = cmd.shader;
    cmd.pipeline = renderer.pipeline(key);
}

void Submission::draw() {
    vertices.upload();
    indices.upload();
    sg_begin_pass(pass);
    sg_bindings bindings{};
    const Command* previous = nullptr;
    D3DVIEWPORT9 viewport{};
    for (auto& cmd : commands) {
        const auto& v = cmd.viewport;
        if (v.Width != viewport.Width || v.Height != viewport.Height || v.X != viewport.X || v.Y != viewport.Y) {
            sg_apply_viewport(int(v.X), int(v.Y), int(v.Width), int(v.Height), true);
            sg_apply_scissor_rect(int(v.X), int(v.Y), int(v.Width), int(v.Height), true);
            viewport = v;
        }
        if (!previous || previous->pipeline != cmd.pipeline) {
            sg_apply_pipeline(cmd.pipeline->second);
            previous = nullptr;
        }
        if (cmd.shader.instanced) cmd.bindings.vertex_buffers[1] = vertices.handle;
        if (!cmd.bindings.vertex_buffers[0].id) cmd.bindings.vertex_buffers[0] = vertices.handle;
        if (cmd.indexed && !cmd.bindings.index_buffer.id) cmd.bindings.index_buffer = indices.handle;
        if (!previous || std::memcmp(&previous->bindings, &cmd.bindings, sizeof(cmd.bindings)))
            cmd.bindings.apply(bindings);
        applyUniforms(cmd, previous);
        if (cmd.baseVertex)
            sg_draw_ex(cmd.first, cmd.count, cmd.instances, cmd.baseVertex, 0);
        else
            sg_draw(cmd.first, cmd.count, cmd.instances);
        previous = &cmd;
    }
    sg_end_pass();
}

D3DVIEWPORT9 outputViewport(D3DVIEWPORT9 v) {
    const auto& f = frame();
    const auto& p = f.color->pixels;
    if (!f.color->host || (p.width == unsigned(f.host.width) && p.height == unsigned(f.host.height))) return v;
    // HUD coordinates and the shader's half-pixel correction stay logical.
    // Round shared edges identically, even for fractional display scales.
    auto edge = [](uint64_t value, unsigned logical, unsigned physical) {
        return unsigned((value * physical + logical / 2) / logical);
    };
    auto x = edge(v.X, p.width, f.host.width);
    auto y = edge(v.Y, p.height, f.host.height);
    v.Width = edge(uint64_t(v.X) + v.Width, p.width, f.host.width) - x;
    v.Height = edge(uint64_t(v.Y) + v.Height, p.height, f.host.height) - y;
    v.X = x;
    v.Y = y;
    return v;
}

sg_pass makePass(Renderer& r) {
    const auto& f = frame();
    sg_pass pass{};
    if (f.color->host) {
        pass = f.host.pass;
    } else {
        f.color->ensureResident();
        auto& p = f.color->pixels;
        Image* depth = f.depth.get();
        if (depth->host || depth->pixels.width != p.width || depth->pixels.height != p.height) {
            depth = &r.depths[{p.width, p.height}];
            depth->pixels.width = p.width;
            depth->pixels.height = p.height;
            depth->pixels.levels = 1;
            depth->pixels.format = D3DFMT_D24S8;
        }
        depth->ensureResident();
        pass.attachments.colors[0] = f.color->gpu->attachment;
        pass.attachments.depth_stencil = depth->gpu->attachment;
        f.color->modified = true;
    }
    pass.label = f.color->host ? "Matrix battle" : "Matrix offscreen";
    pass.action = r.action;
    auto preserve = [](auto& a) {
        if (a.load_action != SG_LOADACTION_CLEAR) a.load_action = SG_LOADACTION_LOAD;
        a.store_action = SG_STOREACTION_STORE;
    };
    preserve(pass.action.colors[0]);
    preserve(pass.action.depth);
    preserve(pass.action.stencil);
    return pass;
}
} // namespace

void resetBackend() noexcept {
    if (auto* queue = renderQueue()) queue->release();
    backend.reset();
    ++passId;
}

// A single-surface model may draw the same triangles twice, first opaque
// with a reflection and then as an animated mask. The opaque range can
// have reordered indices. The caller guarantees it is the same geometry.
bool Device::MergeMaskPass() const {
    const auto& s = frame().state;
    if (s.plan.surface != SurfaceMode::Mask || !hardware() || !backend || backend->recording.commands.empty() ||
        !frame().color->host || !s.vertices || !s.indices || s.render[D3DRS_ALPHATESTENABLE] ||
        s.render[D3DRS_STENCILENABLE] || s.render[D3DRS_FILLMODE] == D3DFILL_WIREFRAME ||
        s.stages[0][D3DTSS_TEXCOORDINDEX] || s.stages[0][D3DTSS_TEXTURETRANSFORMFLAGS] ||
        !translatedUV(s, 1) || classify(s, 2).surface != SurfaceMode::Mask)
        return false;
    auto& r = *backend;
    auto& cmd = r.recording.commands.back();
    const auto viewport = outputViewport(s.viewport);
    if (cmd.shader.program != Program::Mirror || cmd.compact.channels[2] != 0 || !s.vertices->gpu || !s.indices->gpu ||
        cmd.viewport.X != viewport.X || cmd.viewport.Y != viewport.Y ||
        cmd.viewport.Width != viewport.Width || cmd.viewport.Height != viewport.Height ||
        cmd.bindings.vertex_buffers[0].id != s.vertices->gpu->handle.id ||
        cmd.bindings.index_buffer.id != s.indices->gpu->handle.id) return false;
    auto key = keyFor(s, s.stride, SG_PRIMITIVETYPE_TRIANGLES,
                      s.indices->wide ? SG_INDEXTYPE_UINT32 : SG_INDEXTYPE_UINT16);
    if (!key.blending || key.src != D3DBLEND_SRCALPHA || key.dst != D3DBLEND_INVSRCALPHA ||
        key.zWrite || key.zFunc != D3DCMP_LESSEQUAL || key.writes != 15) return false;
    key.blending = false;
    key.src = key.dst = 0;
    key.zWrite = true;
    key.shader = {Program::Mirror, false, !s.props.empty()};
    if (cmd.pipeline->first != key) return false;
    for (unsigned i = 0; i < 2; ++i)
        if (s.textures[i] && (s.textures[i]->target() || s.textures[i]->host)) return false;

    key.shader.program = cmd.shader.program = Program::Backlit;
    cmd.pipeline = r.pipeline(key);
    auto& block = cmd.compact;
    block.channels[2] = s.matrix[D3DTS_TEXTURE1]._31;
    block.channels[3] = s.matrix[D3DTS_TEXTURE1]._32;
    block.tint[3] = 1;
    block.mask[3] = std::bit_cast<float>(s.samplers[0][D3DSAMP_MIPMAPLODBIAS]);
    block.params[0] = std::bit_cast<float>(s.samplers[1][D3DSAMP_MIPMAPLODBIAS]);
    unsigned masks = unsigned(block.channels[0]);
    for (unsigned i = 0; i < 2; ++i) {
        const auto& image = s.textures[i];
        if (image) {
            if (image->mask()) masks |= 1u << (i + 3);
            r.bindImage(cmd, i + 3, *image, s.samplers[i]);
        } else {
            r.bindWhite(cmd, i + 3);
        }
    }
    block.channels[0] = float(masks);
    r.bindWhite(cmd, 5);
    return true;
}

void enqueue(const DrawState& state, const Batch& draw) {
    if (!state.viewport.Width || !state.viewport.Height) return;
    auto& r = renderer();
    auto instances = state.props;
    do {
        if (r.pending + uniformBytes(Program::Combiner) > r.budget) flush();
        auto& cmd = r.recording.commands.emplace_back();
        try {
            cmd.viewport = outputViewport(state.viewport);
            // The stencil pass inherits the last landscape or water material.
            // Its rays always need extrusion, independent of those texture stages.
            const auto* prop = instances.empty() ? nullptr : instances.data();
            if (draw.shadow) {
                cmd.shader.program = Program::Volume;
                std::memcpy(cmd.model.lightDir, &draw.shadow[0], sizeof(D3DXVECTOR4));
                std::memcpy(cmd.model.lightColor, &draw.shadow[1], sizeof(D3DXVECTOR4));
            } else {
                prepareMaterial(cmd, state, r, *frame().color, prop);
            }
            modelUniforms(cmd, state, prop);
            bindGeometry(cmd, state, draw, r);
            r.pending += uniformBytes(cmd.shader.program);
            if (!prop || cmd.shader.instanced) break;
            // Unusual skin stages and separate masks keep their own per-object draws.
            instances = instances.subspan(1);
        } catch (...) {
            // A failed draw must not reach a later end-of-scene flush.
            r.recording.commands.pop_back();
            throw;
        }
    } while (!instances.empty());
}

void clear(DWORD flags, DWORD color, float z, DWORD stencil) {
    auto& r = renderer();
    if (!r.recording.commands.empty()) flush();
    if (flags & D3DCLEAR_TARGET) {
        float c[4];
        unpack(c, color);
        if (frame().color->mask()) c[0] = c[3];
        r.action.colors[0].load_action = SG_LOADACTION_CLEAR;
        r.action.colors[0].clear_value = {c[0], c[1], c[2], c[3]};
    }
    if (flags & D3DCLEAR_ZBUFFER) {
        r.action.depth.load_action = SG_LOADACTION_CLEAR;
        r.action.depth.clear_value = z;
    }
    if (flags & D3DCLEAR_STENCIL) {
        r.action.stencil.load_action = SG_LOADACTION_CLEAR;
        r.action.stencil.clear_value = uint8_t(stencil);
    }
    r.needsClear = true;
}

void flush(bool endScene) {
    if (!hardware() || !backend || (!backend->needsClear && backend->recording.commands.empty())) return;
    auto& r = *backend;
    auto* queue = renderQueue();
    if (queue) queue->invoke(nullptr, nullptr);
    auto pass = makePass(r);
    // The host presents only color and clears depth and stencil next frame.
    // Intermediate flushes still need both attachments for subsequent draws.
    if (endScene && frame().color->host) {
        pass.action.depth.store_action = SG_STOREACTION_DONTCARE;
        pass.action.stencil.store_action = SG_STOREACTION_DONTCARE;
    }
    r.reserve(r.pending);
    auto& batch = r.recording;
    batch.pass = pass;
    batch.vertices.handle = r.vertexPages.prepare(batch.vertices.bytes.size(), false);
    batch.indices.handle = r.indexPages.prepare(batch.indices.bytes.size(), true);
    if (queue && endScene && frame().color->host) {
        std::swap(batch, r.inFlight);
        // Release retired handles before publishing the next packet.
        batch.clear();
        queue->data = &r.inFlight;
        queue->draw = [](void* data) { static_cast<Submission*>(data)->draw(); };
    } else {
        onDevice([&] { batch.draw(); });
        batch.clear();
    }
    r.pending = 0;
    r.action = {};
    r.needsClear = false;
    ++passId;
}

void uploadTarget(Image& image) {
    // Sokol attachments cannot be initialized from bytes or copy targets.
    // Draw the restored CPU snapshot at native resolution. Leave pending
    // scene commands intact: their destination can be a different image.
    if (auto* queue = renderQueue()) queue->release();
    auto& r = renderer();
    auto& p = image.pixels;
    auto source = std::make_shared<Image>();
    source->pixels = p;
    DrawState state{};
    state.fvf = D3DFVF_XYZRHW | D3DFVF_TEX1;
    state.viewport = {0, 0, p.width, p.height, 0, 1};
    state.textures[0] = source;
    auto& op = state.stages[0];
    op[D3DTSS_COLOROP] = op[D3DTSS_ALPHAOP] = D3DTOP_SELECTARG1;
    op[D3DTSS_COLORARG1] = op[D3DTSS_ALPHAARG1] = D3DTA_TEXTURE;
    op[D3DTSS_RESULTARG] = D3DTA_CURRENT;
    state.stages[1][D3DTSS_COLOROP] = D3DTOP_DISABLE;
    struct Vertex { float x,y,z,w,u,v; };
    float x = float(p.width) - .5f, y = float(p.height) - .5f;
    Vertex quad[] = {{-.5f,-.5f,0,1,0,0}, {x,-.5f,0,1,1,0}, {-.5f,y,0,1,0,1}, {x,y,0,1,1,1}};

    Command cmd{};
    prepareMaterial(cmd, state, r, image);
    modelUniforms(cmd, state);
    Key key{};
    key.fvf = state.fvf;
    key.shader = cmd.shader;
    key.stride = sizeof(Vertex);
    key.color = image.colorFormat();
    key.depth = SG_PIXELFORMAT_NONE;
    key.samples = 1;
    key.type = SG_PRIMITIVETYPE_TRIANGLE_STRIP;
    key.indices = SG_INDEXTYPE_NONE;
    key.writes = 15;
    key.zFunc = D3DCMP_ALWAYS;
    auto pipeline = r.pipeline(key)->second;
    BufferStorage vertices{makeBuffer(quad, sizeof(quad), false), generation()};
    cmd.bindings.vertex_buffers[0] = vertices.handle;
    sg_pass pass{};
    pass.label = "Matrix restore texture";
    pass.attachments.colors[0] = image.gpu->attachment;
    pass.action.colors[0].load_action = SG_LOADACTION_DONTCARE;
    r.reserve(uniformBytes(cmd.shader.program));
    sg_begin_pass(pass);
    sg_apply_pipeline(pipeline);
    sg_bindings bindings{};
    cmd.bindings.apply(bindings);
    applyUniforms(cmd);
    sg_draw(0, 4, 1);
    sg_end_pass();
}
} // namespace Matrix::Render
