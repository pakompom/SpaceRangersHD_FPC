// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Backend.hpp"
#include <cstring>

namespace Matrix::Render {
namespace {
// Inspect every level. Bilinear and mip filtering preserve this bound.
bool opaquePixels(const Bytes& rgba) {
    for (size_t i = 3; i < rgba.size(); i += 4)
        if (rgba[i] != 255) return false;
    return true;
}

void pack565(Bytes& rgba) {
    auto* dst = rgba.data();
    for (size_t i = 0; i < rgba.size(); i += 4) {
        auto quantize = [](unsigned value, unsigned limit) { return (value * limit + 127) / 255; };
        uint16_t rgb = uint16_t((quantize(rgba[i], 31) << 11) |
                                (quantize(rgba[i + 1], 63) << 5) | quantize(rgba[i + 2], 31));
        std::memcpy(dst, &rgb, sizeof(rgb));
        dst += sizeof(rgb);
    }
    rgba.resize(rgba.size() / 2);
}

bool colorAttachment(D3DFORMAT format) {
    return format == D3DFMT_A8 || format == D3DFMT_X8R8G8B8 || format == D3DFMT_A8R8G8B8;
}

std::shared_ptr<Image> makeImage(unsigned width, unsigned height, unsigned levels, DWORD usage,
                                 D3DFORMAT format, D3DPOOL pool) {
    auto result = std::make_shared<Image>();
    auto& p = result->pixels;
    p.width = width;
    p.height = height;
    p.format = format;
    p.levels = mipCount(width, height, levels);
    result->pool = pool;
    result->usage = usage;
    if (!result->target() && !result->depth()) p.bytes.resize(p.offset(p.levels));
    return result;
}

HRESULT describe(const Image& image, UINT level, D3DSURFACE_DESC* desc) {
    const auto& p = image.pixels;
    if (!desc || level >= p.levels) return E_FAIL;
    *desc = {p.format, image.pool, p.levelWidth(level), p.levelHeight(level), D3DMULTISAMPLE_NONE, 0, image.usage};
    return S_OK;
}
} // namespace

Texture* borrowScreen() {
    if (!hardware()) return nullptr;
    const auto view = frame().host.device->screen;
    if (!view.id) return nullptr;
    if (auto* queue = renderQueue()) queue->invoke(nullptr, nullptr);
    const auto source = sg_query_view_image(view);
    auto image = makeImage(sg_query_image_width(source), sg_query_image_height(source), 1,
                           D3DUSAGE_RENDERTARGET, D3DFMT_X8R8G8B8, D3DPOOL_DEFAULT);
    image->gpu = std::make_shared<ResidentImage>();
    image->gpu->generation = generation();
    image->gpu->texture = view;
    return new Texture(std::move(image));
}

bool currentScreen(const Texture& texture) noexcept {
    const auto& gpu = texture.image()->gpu;
    return hardware() && gpu && gpu->generation == generation() &&
           gpu->texture.id == frame().host.device->screen.id;
}

void drawToTexture(Texture& destination, const std::function<void()>& draw) {
    auto& f = frame();
    const auto& target = destination.image();
    if (!target->target()) throw std::logic_error("Expected a render target");
    flush();
    struct Restore {
        Frame& f;
        std::shared_ptr<Image> color, depth;
        DrawState state;
        ~Restore() {
            f.color = std::move(color);
            f.depth = std::move(depth);
            f.state = std::move(state);
        }
    } restore{f, f.color, f.depth, f.state};
    f.color = target;
    f.state.viewport = {0, 0, target->pixels.width, target->pixels.height, 0, 1};
    try {
        draw();
        flush();
    } catch (...) {
        // Never replay a partial offscreen pass on the restored target.
        resetBackend();
        throw;
    }
}

void downsample(Texture& source, Texture& destination) {
    // At half resolution each bilinear sample averages one 2x2 block,
    // including its alpha. The normal material path handles GL orientation.
    const auto& src = source.image()->pixels;
    const auto& dst = destination.image()->pixels;
    if (src.width != 2 * dst.width || src.height != 2 * dst.height)
        throw std::invalid_argument("Expected a half-size render target");
    if (!hardware()) return;
    drawToTexture(destination, [&] {
        DrawState s{};
        s.viewport = frame().state.viewport;
        s.fvf = D3DFVF_XYZRHW | D3DFVF_TEX1;
        s.render[D3DRS_COLORWRITEENABLE] = 15;
        s.textures[0] = source.image();
        s.samplers[0][D3DSAMP_MINFILTER] = s.samplers[0][D3DSAMP_MAGFILTER] = D3DTEXF_LINEAR;
        auto& op = s.stages[0];
        op[D3DTSS_COLOROP] = op[D3DTSS_ALPHAOP] = D3DTOP_SELECTARG1;
        op[D3DTSS_COLORARG1] = op[D3DTSS_ALPHAARG1] = D3DTA_TEXTURE;
        op[D3DTSS_RESULTARG] = D3DTA_CURRENT;
        s.stages[1][D3DTSS_COLOROP] = D3DTOP_DISABLE;
        struct Vertex { float x,y,z,w,u,v; };
        const float x = float(dst.width) - .5f, y = float(dst.height) - .5f;
        const Vertex quad[] = {{-.5f,-.5f,0,1,0,0}, {x,-.5f,0,1,1,0}, {-.5f,y,0,1,0,1}, {x,y,0,1,1,1}};
        enqueue(s, {D3DPT_TRIANGLESTRIP, 0, 4, 0, sizeof(Vertex), quad, nullptr, D3DFMT_UNKNOWN});
    });
}

ResidentImage::~ResidentImage() {
    // A borrowed screen has only a view, with no image owned by this renderer.
    if (!image.id || generation != Render::generation() || !hardware()) return;
    onDevice([&] {
        if (attachment.id) sg_destroy_view(attachment);
        if (texture.id) sg_destroy_view(texture);
        sg_destroy_image(image);
    });
}

void Image::restorePixels() {
    if (pixels.bytes.empty() && !encoded.empty()) pixels = decode(encoded, pixels.levels, pixels.blocks);
}

void Image::ensureResident() {
    if (!hardware() || host || (gpu && gpu->generation == generation())) return;
    auto resident = std::make_shared<ResidentImage>();
    resident->generation = generation();
    sg_image_desc desc{};
    desc.width = int(pixels.width);
    desc.height = int(pixels.height);
    desc.num_mipmaps = int(pixels.levels);
    desc.sample_count = 1;
    desc.pixel_format = colorFormat();
    Bytes converted;
    if (depth()) {
        desc.pixel_format = SG_PIXELFORMAT_DEPTH_STENCIL;
        desc.usage.depth_stencil_attachment = true;
    } else if (target()) {
        desc.usage.color_attachment = true;
    } else {
        restorePixels();
        const auto bc = pixels.blocks;
        if (mask()) {
            desc.data = {pixels.bytes.data(), pixels.bytes.size()};
        } else if (bc != SG_PIXELFORMAT_NONE && sg_query_pixelformat(bc).sample &&
                   !(pixels.width % 4) && !(pixels.height % 4)) {
            desc.pixel_format = bc;
            desc.data = {pixels.bytes.data(), pixels.bytes.size()};
        } else {
            if (bc == SG_PIXELFORMAT_NONE) {
                converted = pixels.rgba(false);
            } else {
                auto decoded = pixels;
                decoded.decompress();
                converted = decoded.rgba(false);
            }
            resident->opaque = opaquePixels(converted);
            // Keep native block compression when available. Large opaque
            // mip chains otherwise account for most terrain texture traffic.
            if (resident->opaque && pixels.levels > 1 && pixels.width >= 128 && pixels.height >= 128) {
                const auto packed = sg_query_pixelformat(SG_PIXELFORMAT_RGB565);
                if (packed.sample && packed.filter) {
                    pack565(converted);
                    desc.pixel_format = SG_PIXELFORMAT_RGB565;
                }
            }
            desc.data = {converted.data(), converted.size()};
        }
    }
    desc.label = depth() ? "Matrix depth" : target() ? "Matrix render image" : "Matrix texture";
    onDevice([&] {
        resident->image = sg_make_image(desc);
        if (sg_query_image_state(resident->image) != SG_RESOURCESTATE_VALID)
            throw std::runtime_error("Cannot allocate Matrix image");
        if (!depth()) {
            sg_view_desc sampler{};
            sampler.texture.image = resident->image;
            resident->texture = sg_make_view(sampler);
            if (sg_query_view_state(resident->texture) != SG_RESOURCESTATE_VALID)
                throw std::runtime_error("Cannot allocate Matrix texture view");
        }
        if (depth() || target()) {
            sg_view_desc output{};
            if (depth()) output.depth_stencil_attachment.image = resident->image;
            else output.color_attachment.image = resident->image;
            resident->attachment = sg_make_view(output);
            if (sg_query_view_state(resident->attachment) != SG_RESOURCESTATE_VALID)
                throw std::runtime_error("Cannot allocate Matrix target view");
        }
    });
    gpu = std::move(resident);
    if (!encoded.empty()) Bytes{}.swap(pixels.bytes);
    if (target() && !pixels.bytes.empty()) uploadTarget(*this);
}

void Image::unpackPixels() {
    // A CPU lock or surface copy may change any mip level. Keep the unpacked
    // pixels authoritative from now on, including after a device reset.
    restorePixels();
    Bytes{}.swap(encoded);
    pixels.decompress();
}

HRESULT Image::lock(UINT level, D3DLOCKED_RECT* lock, const RECT* area, DWORD flags) {
    if (!lock || depth() || target() || level >= pixels.levels) return E_FAIL;
    const int w = int(pixels.levelWidth(level)), h = int(pixels.levelHeight(level));
    const RECT rect = area ? *area : RECT{0,0,w,h};
    if (rect.left < 0 || rect.top < 0 || rect.right > w || rect.bottom > h ||
        rect.left >= rect.right || rect.top >= rect.bottom)
        throw std::runtime_error("Invalid Matrix texture lock rectangle");
    unpackPixels();
    lock->Pitch = w * int(pixels.pixelSize());
    lock->pBits = pixels.bytes.data() + pixels.offset(level) + rect.top * lock->Pitch + rect.left * pixels.pixelSize();
    lockedForWrite = !(flags & D3DLOCK_READONLY);
    return S_OK;
}

HRESULT Image::unlock(UINT level) {
    if (level >= pixels.levels) return E_FAIL;
    if (lockedForWrite) {
        gpu.reset();
        lockedForWrite = false;
    }
    return S_OK;
}

Texture::Texture(std::shared_ptr<Image> image) : image_(std::move(image)) {}
Texture::~Texture() = default;
UINT Texture::GetLevelCount() const { return image_->pixels.levels; }
HRESULT Texture::GetLevelDesc(UINT level, D3DSURFACE_DESC* desc) const { return describe(*image_, level, desc); }
HRESULT Texture::GetSurfaceLevel(UINT level, Surface** out) {
    if (!out || level >= GetLevelCount()) return E_FAIL;
    *out = new Surface(image_, level);
    return S_OK;
}
HRESULT Texture::LockRect(UINT level, D3DLOCKED_RECT* lock, const RECT* area, DWORD flags) {
    return image_->lock(level, lock, area, flags);
}
HRESULT Texture::UnlockRect(UINT level) { return image_->unlock(level); }
HRESULT Texture::AddDirtyRect(const RECT*) {
    image_->gpu.reset();
    return S_OK;
}
void Texture::PreLoad() { image_->ensureResident(); }

Surface::Surface(std::shared_ptr<Image> image, UINT level) : image_(std::move(image)), level_(level) {}
HRESULT Surface::GetDesc(D3DSURFACE_DESC* desc) const { return describe(*image_, level_, desc); }
HRESULT Surface::LockRect(D3DLOCKED_RECT* lock, const RECT* area, DWORD flags) {
    return image_->lock(level_, lock, area, flags);
}
HRESULT Surface::UnlockRect() { return image_->unlock(level_); }

HRESULT Device::CreateTexture(UINT width, UINT height, UINT levels, DWORD usage, D3DFORMAT format,
                              D3DPOOL pool, Texture** out, void*) {
    if (!out || !width || !height || format == D3DFMT_UNKNOWN || format == D3DFMT_D24S8) return E_FAIL;
    if ((usage & D3DUSAGE_RENDERTARGET) && (levels != 1 || !colorAttachment(format))) return E_FAIL;
    *out = new Texture(makeImage(width, height, levels, usage, format, pool));
    return S_OK;
}
HRESULT Device::CreateRenderTarget(UINT w, UINT h, D3DFORMAT format, DWORD, DWORD, BOOL, Surface** out, void*) {
    if (!out || !w || !h || !colorAttachment(format)) return E_FAIL;
    *out = new Surface(makeImage(w, h, 1, D3DUSAGE_RENDERTARGET, format, D3DPOOL_DEFAULT), 0);
    return S_OK;
}
HRESULT Device::CreateDepthStencilSurface(UINT w, UINT h, D3DFORMAT, DWORD, DWORD, BOOL, Surface** out, void*) {
    if (!out || !w || !h) return E_FAIL;
    *out = new Surface(makeImage(w, h, 1, 0, D3DFMT_D24S8, D3DPOOL_DEFAULT), 0);
    return S_OK;
}

HRESULT Device::UpdateTexture(Texture* from, Texture* to) {
    if (!from || !to) return E_FAIL;
    const auto& src = from->image();
    const auto& dst = to->image();
    if (src->pixels.width != dst->pixels.width || src->pixels.height != dst->pixels.height ||
        src->pixels.format != dst->pixels.format || src->pixels.levels != dst->pixels.levels) return E_FAIL;
    if (src->target()) return E_FAIL;
    if (dst->target()) src->unpackPixels();
    dst->pixels = src->pixels;
    dst->encoded = src->encoded;
    dst->gpu.reset();
    dst->modified = false;
    return S_OK;
}
} // namespace Matrix::Render

HRESULT D3DXLoadSurfaceFromSurface(IDirect3DSurface9* to, void*, const RECT* dst, IDirect3DSurface9* from, void*,
                                   const RECT* src, DWORD, D3DCOLOR) {
    if (!from || !to || dst || src) return E_FAIL;
    auto& in = *from->image();
    auto& out = *to->image();
    if (in.target() || in.depth() || out.depth()) return E_FAIL;
    in.unpackPixels();
    if (!out.target()) out.unpackPixels();
    if (in.pixels.levelSize(from->level()) != out.pixels.levelSize(to->level())) return E_FAIL;
    out.pixels.bytes.resize(out.pixels.offset(out.pixels.levels));
    std::memmove(out.pixels.bytes.data() + out.pixels.offset(to->level()),
                 in.pixels.bytes.data() + in.pixels.offset(from->level()), in.pixels.levelSize(from->level()));
    out.gpu.reset();
    out.modified = false;
    return S_OK;
}

HRESULT D3DXCreateTextureFromFileInMemoryEx(IDirect3DDevice9*, const void* source, UINT bytes, UINT width, UINT height,
                                           UINT levels, DWORD usage, D3DFORMAT format, D3DPOOL pool, DWORD, DWORD,
                                           D3DCOLOR key, void*, void*, IDirect3DTexture9** texture) {
    if (!texture || !source || !bytes || width || height || key || (usage & D3DUSAGE_RENDERTARGET)) return E_FAIL;
    auto result = std::make_shared<Matrix::Render::Image>();
    result->usage = usage;
    result->pool = pool;
    const std::span file{static_cast<const std::uint8_t*>(source), bytes};
    // Generate BC1 for the requested opaque terrain sheets or retain BC2
    // for DDS files with missing mipmaps. Otherwise choose storage at upload.
    auto generated = format == D3DFMT_DXT1 ? SG_PIXELFORMAT_BC1_RGBA : SG_PIXELFORMAT_BC2_RGBA;
    if (!Matrix::Render::hardware() || !sg_query_pixelformat(generated).sample) generated = SG_PIXELFORMAT_NONE;
    result->pixels = Matrix::Render::decode(file, levels, generated);
    if (file.size() < result->pixels.bytes.size()) result->encoded.assign(file.begin(), file.end());
    *texture = new IDirect3DTexture9(std::move(result));
    return S_OK;
}
