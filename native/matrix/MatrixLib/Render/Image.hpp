// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include "Draw.hpp"
#include <functional>
#include <span>
#include <vector>

namespace Matrix::Render {
using Bytes = std::vector<std::uint8_t>;

// The caller owns the texture wrapper, the host owns its sampled view.
Texture* borrowScreen();
bool currentScreen(const Texture& texture) noexcept;

// Offscreen passes preserve the caller's viewport, bindings and draw state.
void drawToTexture(Texture& destination, const std::function<void()>& draw);
void downsample(Texture& source, Texture& destination);

// A chain is tightly packed in order of decreasing mip size. Locks expose
// the original little-endian layout (typically BGRA), independent of GPU
// texture storage. DDS payloads stay compressed until first lock or upload
// to a device lacking the format.
struct Pixels {
    unsigned width{}, height{}, levels{};
    D3DFORMAT format = D3DFMT_UNKNOWN;
    sg_pixel_format blocks = SG_PIXELFORMAT_NONE;
    Bytes bytes;

    unsigned levelWidth(unsigned i) const { return std::max(1u, width >> i); }
    unsigned levelHeight(unsigned i) const { return std::max(1u, height >> i); }
    unsigned pixelSize() const;
    size_t levelSize(unsigned i) const;
    size_t offset(unsigned level) const;
    void decompress();
    Bytes rgba(bool invert) const;
};

unsigned mipCount(unsigned width, unsigned height, unsigned requested);
Pixels decode(std::span<const std::uint8_t> file, unsigned requestedLevels,
              sg_pixel_format generated = SG_PIXELFORMAT_NONE);

struct ResidentImage {
    uint64_t pinnedPass{};
    bool opaque{};
    uint32_t generation{};
    sg_image image{};
    sg_view texture{}, attachment{};
    ~ResidentImage();
    ResidentImage() = default;
    ResidentImage(const ResidentImage&) = delete;
    ResidentImage& operator=(const ResidentImage&) = delete;
};

struct Image {
    Pixels pixels;
    // Keep the smaller file representation of immutable assets for device
    // recreation. The decoded chain can be released once uploaded.
    Bytes encoded;
    DWORD usage{};
    D3DPOOL pool{};
    bool host = false;
    bool modified = false;
    bool lockedForWrite = false;
    std::shared_ptr<ResidentImage> gpu;

    bool target() const { return usage & D3DUSAGE_RENDERTARGET; }
    bool depth() const { return pixels.format == D3DFMT_D24S8; }
    // Water opacity and projected shadows use the red channel as alpha.
    bool mask() const { return pixels.format == D3DFMT_A8; }
    sg_pixel_format colorFormat() const { return mask() ? SG_PIXELFORMAT_R8 : SG_PIXELFORMAT_RGBA8; }
    void restorePixels();
    void ensureResident();
    void unpackPixels();
    HRESULT lock(UINT level, D3DLOCKED_RECT* lock, const RECT* area, DWORD flags);
    HRESULT unlock(UINT level);
};
} // namespace Matrix::Render
