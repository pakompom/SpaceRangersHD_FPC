// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Backend.hpp"
#include <climits>
#include "3g.hpp"
#include <limits>
#include <stdexcept>

namespace Matrix::Render {
namespace {
Device device;
std::unique_ptr<Frame> active;
bool bottomLeft;
bool insideScene;

bool current(const MatrixRenderTarget& target) noexcept {
    return target.device && target.device->commit && target.device->generation == target.generation && sg_isvalid();
}

void defaults(DrawState& state) {
    auto& r = state.render;
    r[D3DRS_ZENABLE] = TRUE;
    r[D3DRS_ZWRITEENABLE] = TRUE;
    r[D3DRS_ZFUNC] = D3DCMP_LESSEQUAL;
    r[D3DRS_CULLMODE] = D3DCULL_CCW;
    r[D3DRS_COLORWRITEENABLE] = 15;
    r[D3DRS_TEXTUREFACTOR] = 0xffffffff;
    r[D3DRS_STENCILMASK] = r[D3DRS_STENCILWRITEMASK] = 255;
    r[D3DRS_STENCILFUNC] = r[D3DRS_CCW_STENCILFUNC] = D3DCMP_ALWAYS;
    r[D3DRS_SRCBLEND] = D3DBLEND_ONE;
    r[D3DRS_DESTBLEND] = D3DBLEND_ZERO;
    r[D3DRS_ALPHAFUNC] = D3DCMP_ALWAYS;
    r[D3DRS_SHADEMODE] = D3DSHADE_GOURAUD;
    for (unsigned i = 0; i < MaxStages; ++i) {
        auto& s = state.stages[i];
        s[D3DTSS_COLOROP] = i == 0 ? D3DTOP_MODULATE : D3DTOP_DISABLE;
        s[D3DTSS_ALPHAOP] = i == 0 ? D3DTOP_SELECTARG1 : D3DTOP_DISABLE;
        s[D3DTSS_COLORARG1] = s[D3DTSS_ALPHAARG1] = D3DTA_TEXTURE;
        s[D3DTSS_COLORARG2] = s[D3DTSS_ALPHAARG2] = D3DTA_CURRENT;
        s[D3DTSS_RESULTARG] = D3DTA_CURRENT;
        s[D3DTSS_TEXCOORDINDEX] = i;
        auto& sampler = state.samplers[i];
        sampler[D3DSAMP_MAGFILTER] = sampler[D3DSAMP_MINFILTER] = D3DTEXF_POINT;
        sampler[D3DSAMP_MAXANISOTROPY] = 1;
    }
    state.material.Diffuse = state.material.Ambient = {1,1,1,1};
    for (auto& m : state.matrix) D3DXMatrixIdentity(&m);
}

std::shared_ptr<Image> hostImage(bool depth) {
    auto image = std::make_shared<Image>();
    image->usage = depth ? 0 : D3DUSAGE_RENDERTARGET;
    image->pixels.format = depth ? D3DFMT_D24S8 : D3DFMT_X8R8G8B8;
    image->pixels.levels = 1;
    image->host = true;
    return image;
}

UINT countFor(D3DPRIMITIVETYPE type, UINT primitives) {
    if (!primitives) return 0;
    if (primitives > UINT_MAX / 3) throw std::runtime_error("Invalid Matrix primitive count");
    switch (type) {
        case D3DPT_TRIANGLELIST: return primitives * 3;
        case D3DPT_TRIANGLESTRIP: case D3DPT_TRIANGLEFAN: return primitives + 2;
        case D3DPT_LINELIST: return primitives * 2;
        case D3DPT_LINESTRIP: return primitives + 1;
        case D3DPT_POINTLIST: return primitives;
    }
    throw std::runtime_error("Invalid Matrix primitive");
}

HRESULT submit(const DrawState& state, const Batch& batch) {
    if (batch.count && hardware() && (frame().color->host || frame().color->target())) enqueue(state, batch);
    return S_OK;
}

DrawState solidScreen(DWORD color) {
    const auto& p = frame().color->pixels;
    DrawState s{};
    defaults(s);
    s.fvf = D3DFVF_XYZRHW;
    s.viewport = {0,0,p.width,p.height,0,1};
    s.render[D3DRS_CULLMODE] = D3DCULL_NONE;
    s.render[D3DRS_TEXTUREFACTOR] = color;
    s.stages[0][D3DTSS_COLOROP] = s.stages[0][D3DTSS_ALPHAOP] = D3DTOP_SELECTARG1;
    s.stages[0][D3DTSS_COLORARG1] = s.stages[0][D3DTSS_ALPHAARG1] = D3DTA_TFACTOR;
    return s;
}

void clearRectangle(const D3DRECT& rect, DWORD flags, DWORD color, float z, DWORD stencil) {
    // The original clears depth over opaque HUD rectangles before drawing
    // terrain and uses the stencil reference to outline selected robots.
    // Draw the exact rectangle, independent of the current material.
    const auto& p = frame().color->pixels;
    auto x = [&](LONG coord) { return float(std::clamp<LONG>(coord, 0, LONG(p.width))) - 0.5f; };
    auto y = [&](LONG coord) { return float(std::clamp<LONG>(coord, 0, LONG(p.height))) - 0.5f; };
    const float l = x(rect.x1), r = x(rect.x2), t = y(rect.y1), b = y(rect.y2);
    if (l >= r || t >= b) return;
    const D3DXVECTOR4 corners[]{{l,t,z,1},{r,t,z,1},{l,b,z,1},{r,b,z,1}};
    auto s = solidScreen(color);
    s.render[D3DRS_COLORWRITEENABLE] = (flags & D3DCLEAR_TARGET) ? 15 : 0;
    s.render[D3DRS_ZFUNC] = D3DCMP_ALWAYS;
    s.render[D3DRS_ZWRITEENABLE] = !!(flags & D3DCLEAR_ZBUFFER);
    s.render[D3DRS_STENCILENABLE] = !!(flags & D3DCLEAR_STENCIL);
    s.render[D3DRS_STENCILPASS] = D3DSTENCILOP_REPLACE;
    s.render[D3DRS_STENCILREF] = stencil;
    submit(s, {D3DPT_TRIANGLESTRIP, 0, 4, 0, sizeof(corners[0]), corners, nullptr, D3DFMT_UNKNOWN});
}
} // namespace

void overlayStrip(const D3DXVECTOR4* vertices, unsigned count, DWORD color) {
    auto s = solidScreen(color);
    s.render[D3DRS_ZENABLE] = s.render[D3DRS_ZWRITEENABLE] = FALSE;
    s.render[D3DRS_ALPHABLENDENABLE] = TRUE;
    s.render[D3DRS_SRCBLEND] = D3DBLEND_SRCALPHA;
    s.render[D3DRS_DESTBLEND] = D3DBLEND_INVSRCALPHA;
    submit(s, {D3DPT_TRIANGLESTRIP, 0, count, 0, sizeof(*vertices), vertices, nullptr, D3DFMT_UNKNOWN});
}

Frame& frame() {
    if (!active) throw std::logic_error("Matrix renderer not initialized");
    return *active;
}
// A loading callback can recreate Sokol before the next beginFrame, reusing
// the same numeric handles. Defer GPU work until we get fresh attachments.
bool hardware() noexcept { return active && current(active->host); }
MatrixRenderQueue* renderQueue() noexcept {
    return hardware() ? active->host.device->queue : nullptr;
}
bool inverted() noexcept { return bottomLeft; }
uint32_t generation() noexcept { return active ? active->host.generation : 0; }

void initialize(int width, int height, const MatrixRenderTarget* target) {
    if (active) throw std::logic_error("Matrix renderer already initialized");
    if (target && !current(*target)) throw std::runtime_error("Host graphics not initialized");
    auto f = std::make_unique<Frame>();
    f->color = hostImage(false);
    f->depth = hostImage(true);
    defaults(f->state);
    if (target) f->host = *target;
    active = std::move(f);
    bottomLeft = target && !sg_query_features().origin_top_left;
    g_D3D = g_D3DD = &device;
    g_D3DDCaps = {};
    g_D3DDCaps.RasterCaps = D3DPRASTERCAPS_WFOG;
    g_D3Dpp = {};
    if (target && target->samples > 1) g_D3Dpp.MultiSampleType = target->samples;
    g_AvailableTexMem = int(device.GetAvailableTextureMem() / (1024 * 1024));
    SETFLAG(g_Flags, GFLAG_STENCILAVAILABLE);
    resize(width, height);
}

void resize(int width, int height) {
    if (width <= 0 || height <= 0) throw std::invalid_argument("Invalid battle viewport");
    auto& f = frame();
    if (!f.color->host || !f.depth->host) throw std::logic_error("Resize during offscreen rendering");
    g_ScreenX = width;
    g_ScreenY = height;
    f.color->pixels.width = f.depth->pixels.width = unsigned(width);
    f.color->pixels.height = f.depth->pixels.height = unsigned(height);
    f.state.viewport = {0,0,unsigned(width),unsigned(height),0,1};
}

bool beginFrame(const MatrixRenderTarget& target) {
    auto& f = frame();
    if (!current(target)) throw std::runtime_error("Lost battle graphics device");
    const bool recreated = f.host.generation != target.generation;
    if (recreated) resetBackend();
    f.host = target;
    bottomLeft = !sg_query_features().origin_top_left;
    g_D3Dpp.MultiSampleType = target.samples > 1 ? target.samples : 0;
    return recreated;
}

void endFrame() {
    flush();
    insideScene = false;
}

void shutdown() noexcept {
    resetBackend();
    if (active) {
        active->state = {};
        active->color.reset();
        active->depth.reset();
        active.reset();
    }
    g_D3D = g_D3DD = nullptr;
    bottomLeft = insideScene = false;
}

HRESULT Device::SetRenderState(D3DRENDERSTATETYPE state, DWORD value) {
    frame().state.render.at(state) = value;
    return S_OK;
}
HRESULT Device::SetSamplerState(DWORD stage, D3DSAMPLERSTATETYPE state, DWORD value) {
    frame().state.samplers.at(stage).at(state) = value;
    return S_OK;
}
HRESULT Device::SetTextureStageState(DWORD stage, D3DTEXTURESTAGESTATETYPE state, DWORD value) {
    auto& draw = frame().state;
    auto& previous = draw.stages.at(stage).at(state);
    if (state <= D3DTSS_RESULTARG && previous != value) draw.plan = {};
    previous = value;
    return S_OK;
}
void Device::SetSurfaceMode(SurfaceMode mode) {
    const bool tinted = mode == SurfaceMode::TintedReflection;
    auto& plan = frame().state.plan;
    plan = {Program::Surface, tinted ? Factor : 0, 0, tinted ? SurfaceMode::Reflection : mode};
    if (mode == SurfaceMode::None) plan = {};
}
void Device::SetModulation(Modulation mode) {
    frame().state.plan = {Program::Modulate, mode.rgb | mode.secondRGB, mode.alpha};
}
HRESULT Device::SetTexture(DWORD stage, Texture* texture) {
    frame().state.textures.at(stage) = texture ? texture->image() : nullptr;
    return S_OK;
}
HRESULT Device::SetTransform(D3DTRANSFORMSTATETYPE type, const D3DMATRIX* matrix) {
    auto& state = frame().state;
    state.matrix.at(type) = *matrix;
    if (type == D3DTS_VIEW) state.updateLightDirection();
    return S_OK;
}
HRESULT Device::GetTransform(D3DTRANSFORMSTATETYPE type, D3DMATRIX* matrix) {
    *matrix = frame().state.matrix.at(type);
    return S_OK;
}
HRESULT Device::SetMaterial(const D3DMATERIAL9* material) {
    frame().state.material = *material;
    return S_OK;
}
HRESULT Device::SetLight(DWORD index, const D3DLIGHT9* light) {
    if (index != 0 || light->Type != D3DLIGHT_DIRECTIONAL) return E_FAIL;
    auto& state = frame().state;
    state.light = *light;
    state.updateLightDirection();
    return S_OK;
}
HRESULT Device::LightEnable(DWORD index, BOOL enabled) {
    if (index != 0) return E_FAIL;
    frame().state.lightEnabled = enabled != FALSE;
    return S_OK;
}
HRESULT Device::SetViewport(const D3DVIEWPORT9* viewport) {
    frame().state.viewport = *viewport;
    return S_OK;
}
HRESULT Device::GetViewport(D3DVIEWPORT9* viewport) {
    *viewport = frame().state.viewport;
    return S_OK;
}
HRESULT Device::SetFVF(DWORD format) {
    frame().state.fvf = format;
    return S_OK;
}
HRESULT Device::SetIndices(Buffer* indices) {
    frame().state.indices = indices ? indices->geometry() : nullptr;
    return S_OK;
}
HRESULT Device::SetStreamSource(UINT stream, Buffer* vertices, UINT offset, UINT stride) {
    if (stream) return E_FAIL;
    auto& s = frame().state;
    s.vertices = vertices ? vertices->geometry() : nullptr;
    s.vertexOffset = offset;
    s.stride = stride;
    return S_OK;
}
HRESULT Device::GetDisplayMode(UINT index, D3DDISPLAYMODE* mode) {
    if (index) return E_FAIL;
    *mode = {};
    return S_OK;
}
UINT Device::GetAvailableTextureMem() const {
    // A soft eviction budget for the original cache. The GPU backends do not
    // expose portable VRAM statistics; never query the driver on each draw.
    return 256u * 1024 * 1024;
}

BufferStorage::~BufferStorage() {
    if (handle.id && generation == Render::generation() && hardware()) {
        onDevice([&] { sg_destroy_buffer(handle); });
    }
}
Buffer::Buffer(std::shared_ptr<Geometry> geometry) : geometry_(std::move(geometry)) {}
HRESULT Buffer::Lock(UINT offset, UINT length, void** memory, DWORD flags) {
    auto& g = *geometry_;
    if (!memory || offset > g.bytes.size() || length > g.bytes.size() - offset)
        throw std::runtime_error("Invalid geometry lock range");
    if (flags & D3DLOCK_DISCARD) g.written = 0;
    if (flags & (D3DLOCK_DISCARD | D3DLOCK_NOOVERWRITE)) g.dynamic = true;
    g.lockEnd = length ? size_t(offset) + length : g.bytes.size();
    *memory = g.bytes.data() + offset;
    return S_OK;
}
HRESULT Buffer::Unlock() {
    auto& g = *geometry_;
    g.gpu.reset();
    g.written = std::max(g.written, g.lockEnd);
    ++g.revision;
    return S_OK;
}
HRESULT Device::CreateVertexBuffer(UINT bytes, DWORD usage, DWORD, D3DPOOL, Buffer** vertices, void*) {
    auto data = std::make_shared<Geometry>();
    data->bytes.resize(bytes);
    data->dynamic = usage & D3DUSAGE_DYNAMIC;
    *vertices = new Buffer(std::move(data));
    return S_OK;
}
HRESULT Device::CreateIndexBuffer(UINT bytes, DWORD usage, D3DFORMAT format, D3DPOOL pool, Buffer** indices, void*) {
    if (format != D3DFMT_INDEX16 && format != D3DFMT_INDEX32) return E_FAIL;
    CreateVertexBuffer(bytes, usage, 0, pool, indices, nullptr);
    auto& data = *(*indices)->geometry();
    data.index = true;
    data.wide = format == D3DFMT_INDEX32;
    return S_OK;
}

HRESULT Device::GetRenderTarget(DWORD index, Surface** output) {
    if (index) return E_FAIL;
    *output = new Surface(frame().color, 0);
    return S_OK;
}
HRESULT Device::GetDepthStencilSurface(Surface** output) {
    *output = new Surface(frame().depth, 0);
    return S_OK;
}
HRESULT Device::SetRenderTarget(DWORD index, Surface* input) {
    if (index || !input || !input->image()->target()) return E_FAIL;
    flush();
    frame().color = input->image();
    return S_OK;
}
HRESULT Device::SetDepthStencilSurface(Surface* input) {
    if (!input || !input->image()->depth()) return E_FAIL;
    flush();
    frame().depth = input->image();
    return S_OK;
}
HRESULT Device::ColorFill(Surface* surface, const RECT* area, D3DCOLOR color) {
    if (!surface || !surface->image()->target()) return E_FAIL;
    if (!hardware()) return S_OK;
    auto old = frame().color;
    flush();
    frame().color = surface->image();
    if (area) clearRectangle({area->left,area->top,area->right,area->bottom}, D3DCLEAR_TARGET, color, 1, 0);
    else clear(D3DCLEAR_TARGET, color, 1, 0);
    flush();
    frame().color = std::move(old);
    return S_OK;
}
HRESULT Device::BeginScene() {
    if (insideScene) return E_FAIL;
    insideScene = true;
    return S_OK;
}
HRESULT Device::EndScene() {
    flush(true);
    insideScene = false;
    return S_OK;
}
HRESULT Device::Clear(DWORD count, const D3DRECT* rects, DWORD flags, D3DCOLOR color, float z, DWORD stencil) {
    if (!hardware()) return S_OK;
    const auto& p = frame().color->pixels;
    const auto& v = frame().state.viewport;
    if (rects) {
        for (DWORD i = 0; i < count; ++i) clearRectangle(rects[i], flags, color, z, stencil);
    } else if (v.X || v.Y || v.Width != p.width || v.Height != p.height) {
        clearRectangle({LONG(v.X), LONG(v.Y), LONG(v.X + v.Width), LONG(v.Y + v.Height)}, flags, color, z, stencil);
    } else {
        clear(flags, color, z, stencil);
    }
    return S_OK;
}

PropBatch::PropBatch(std::span<const PropInstance> instances)
    : current(frame().state.props), previous(current) {
    current = instances;
}

void Device::DrawShadowRays(INT base, UINT count, const WORD* indices, const D3DXVECTOR4& ray, const D3DXVECTOR4& plane) {
    const D3DXVECTOR4 params[]{ray, plane};
    submit(frame().state, {D3DPT_TRIANGLELIST, 0, count, base, sizeof(D3DXVECTOR4),
                           nullptr, indices, D3DFMT_INDEX16, 0, params});
}

bool Device::OpaqueModelPass() const {
    const auto &r = frame().state.render;
    return frame().color && frame().color->host && r[D3DRS_ZENABLE] && r[D3DRS_ZWRITEENABLE] &&
           r[D3DRS_ZFUNC] == D3DCMP_LESSEQUAL && !r[D3DRS_ALPHABLENDENABLE] && !r[D3DRS_ALPHATESTENABLE] &&
           !r[D3DRS_STENCILENABLE];
}
HRESULT Device::DrawPrimitive(D3DPRIMITIVETYPE type, UINT start, UINT primitives) {
    const auto& s = frame().state;
    return submit(s, {type,start,countFor(type, primitives),0,s.stride,nullptr,nullptr,D3DFMT_UNKNOWN});
}
HRESULT Device::DrawIndexedPrimitive(D3DPRIMITIVETYPE type, INT base, UINT, UINT, UINT start, UINT primitives) {
    const auto& s = frame().state;
    if (!s.indices) return E_FAIL;
    return submit(s, {type,start,countFor(type, primitives),base,s.stride,nullptr,nullptr,
                      s.indices->wide ? D3DFMT_INDEX32 : D3DFMT_INDEX16});
}
HRESULT Device::DrawTransientIndices(D3DPRIMITIVETYPE type, INT base, UINT primitives, const WORD* indices) {
    const auto& s = frame().state;
    if (!s.vertices || !s.stride || !indices) return E_FAIL;
    return submit(s, {type,0,countFor(type, primitives),base,s.stride,nullptr,indices,D3DFMT_INDEX16});
}
HRESULT Device::DrawPrimitiveUP(D3DPRIMITIVETYPE type, UINT primitives, const void* vertices, UINT stride) {
    if (!vertices || !stride) return E_FAIL;
    return submit(frame().state, {type,0,countFor(type, primitives),0,stride,vertices,nullptr,D3DFMT_UNKNOWN});
}
HRESULT Device::DrawIndexedTransient(D3DPRIMITIVETYPE type, UINT count, UINT primitives,
                                     const void* vertices, UINT stride) {
    const auto& s = frame().state;
    if (!s.indices || !vertices || !count || !stride || count > INT_MAX / stride) return E_FAIL;
    return submit(s, {type,0,countFor(type, primitives),0,stride,vertices,nullptr,
                      s.indices->wide ? D3DFMT_INDEX32 : D3DFMT_INDEX16,count});
}
HRESULT Device::DrawIndexedPrimitiveUP(D3DPRIMITIVETYPE type, UINT first, UINT count, UINT primitives,
                                       const void* indices, D3DFORMAT format, const void* vertices, UINT stride) {
    if (!vertices || !indices || !count || first || !stride || count > INT_MAX / stride ||
        (format != D3DFMT_INDEX16 && format != D3DFMT_INDEX32)) return E_FAIL;
    return submit(frame().state, {type,0,countFor(type, primitives),0,stride,vertices,indices,format,count});
}
} // namespace Matrix::Render
