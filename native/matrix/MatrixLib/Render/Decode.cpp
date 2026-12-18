// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Image.hpp"
#include "CBitmap.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <array>
#include <bit>
#include <csetjmp>
#include <cstdio>
#include <cstring>
#ifdef __EMSCRIPTEN__
#define HAVE_BOOLEAN 1
using boolean = int;
#endif
#include <jpeglib.h>

namespace Matrix::Render {
namespace {
using Binary::little;
using Byte = std::uint8_t;
using Source = std::span<const Byte>;
using Color = std::array<Byte, 4>; // BGRA
constexpr auto bc1 = SG_PIXELFORMAT_BC1_RGBA;
constexpr auto bc2 = SG_PIXELFORMAT_BC2_RGBA;
constexpr auto bc3 = SG_PIXELFORMAT_BC3_RGBA;

void checkSize(unsigned width, unsigned height) {
    if (!width || !height || width > 16384 || height > 16384 || width * height > 64 * 1024 * 1024)
        throw std::runtime_error("Invalid texture dimensions");
}

Byte expand(unsigned bits, unsigned value) {
    return Byte((value * 255 + ((1u << bits) - 1) / 2) / ((1u << bits) - 1));
}
Color rgb565(unsigned value) {
    return {expand(5, value & 31), expand(6, (value >> 5) & 63), expand(5, value >> 11), 255};
}

void decodeBlock(Source src, sg_pixel_format format, Byte* dest, unsigned w, unsigned h, unsigned pitch) {
    const auto rgb = src.last(8);
    const auto a = little<std::uint16_t>(rgb);
    const auto b = little<std::uint16_t>(rgb, 2);
    Color color[4] = {rgb565(a), rgb565(b), {0, 0, 0, 255}, {}};
    if (format == bc1 && a <= b) {
        for (int c = 0; c < 3; ++c) color[2][c] = Byte((color[0][c] + color[1][c]) / 2);
    } else {
        for (int c = 0; c < 3; ++c) {
            color[2][c] = Byte((2 * color[0][c] + color[1][c]) / 3);
            color[3][c] = Byte((color[0][c] + 2 * color[1][c]) / 3);
        }
        color[3][3] = 255;
    }
    const auto indices = little<std::uint32_t>(rgb, 4);
    Byte alpha[8]{src[0], src[1], 0, 0, 0, 0, 0, 255};
    auto alphas = little<std::uint64_t>(src);
    if (format == bc3) {
        const int steps = alpha[0] > alpha[1] ? 7 : 5;
        for (int i = 1; i < steps; ++i)
            alpha[i + 1] = Byte(((steps - i) * alpha[0] + i * alpha[1]) / steps);
        alphas >>= 16;
    }
    for (unsigned y = 0; y < h; ++y) {
        for (unsigned x = 0; x < w; ++x) {
            const unsigned i = y * 4 + x;
            auto pixel = color[(indices >> (2 * i)) & 3];
            if (format == bc2) pixel[3] = Byte(((alphas >> (4 * i)) & 15) * 17);
            if (format == bc3) pixel[3] = alpha[(alphas >> (3 * i)) & 7];
            std::memcpy(dest + y * pitch + x * 4, pixel.data(), 4);
        }
    }
}

void generateMips(Pixels& p, unsigned from) {
    if (from >= p.levels) return;
    p.bytes.resize(p.offset(p.levels));
    for (unsigned level = from; level < p.levels; ++level) {
        const auto w = p.levelWidth(level), h = p.levelHeight(level);
        const auto srcW = p.levelWidth(level - 1), srcH = p.levelHeight(level - 1);
        auto* in = p.bytes.data() + p.offset(level - 1);
        auto* out = p.bytes.data() + p.offset(level);
        for (unsigned y = 0; y < h; ++y) {
            const auto* row0 = in + (y * 2) * srcW * 4;
            const auto* row1 = row0 + (srcH == 1 ? 0 : srcW * 4);
            for (unsigned x = 0; x < w; ++x) {
                for (int c = 0; c < 4; ++c) {
                    const auto a = 8 * x + c, b = srcW == 1 ? a : a + 4;
                    *out++ = Byte((row0[a] + row0[b] + row1[a] + row1[b] + 2) / 4);
                }
            }
        }
    }
}

// Opaque terrain (BC1) and explicit-alpha DDS (BC2) share the same four
// RGB colors per block. Approximate the longest axis with two farthest
// point searches, then fit both endpoints to the assigned colors.
using Block = std::array<Color, 16>;

unsigned pack565(Color c) {
    return ((c[2] * 31 + 127) / 255 << 11) |
           ((c[1] * 63 + 127) / 255 << 5) | ((c[0] * 31 + 127) / 255);
}

int dot(Color a, Color b, Color origin) {
    int sum = 0;
    for (int i = 0; i < 3; ++i) sum += (a[i] - origin[i]) * (b[i] - origin[i]);
    return sum;
}

// Project onto the line joining the endpoints and round to thirds.
int weight(Color p, Color a, Color b) {
    const int d = dot(b, b, a), n = 6 * dot(p, b, a);
    return (n > d) + (n > 3 * d) + (n > 5 * d);
}

std::uint64_t colorBlock(const Block& block) {
    const auto farthest = [&](Color from) {
        int best = -1;
        Color result{};
        for (auto c : block) {
            const int d = dot(c, c, from);
            if (d > best) { best = d; result = c; }
        }
        return result;
    };
    Color a = farthest(block[0]);
    Color b = farthest(a);
    // Solve the 2x2 least squares system for each color channel. Weights
    // are in thirds, so the target on the right hand side is 3 * color.
    int aa = 0, ab = 0, bb = 0;
    int va[3]{}, vb[3]{};
    for (auto p : block) {
        const int y = weight(p, a, b), x = 3 - y;
        aa += x * x;
        ab += x * y;
        bb += y * y;
        for (int i = 0; i < 3; ++i) {
            va[i] += x * p[i];
            vb[i] += y * p[i];
        }
    }
    const int det = aa * bb - ab * ab;
    if (det) {
        const auto channel = [det](int v) { return Byte(std::clamp((3 * v + det / 2) / det, 0, 255)); };
        for (int i = 0; i < 3; ++i) {
            a[i] = channel(bb * va[i] - ab * vb[i]);
            b[i] = channel(aa * vb[i] - ab * va[i]);
        }
    }
    unsigned hi = pack565(a), lo = pack565(b);
    if (hi < lo) std::swap(hi, lo); // BC1 uses three colors and transparency if reversed
    a = rgb565(hi);
    b = rgb565(lo);
    constexpr unsigned codes[]{0, 2, 3, 1};
    std::uint32_t indices = 0;
    for (unsigned i = 0; i < 16; ++i)
        indices |= codes[weight(block[i], a, b)] << (2 * i);
    return hi | (lo << 16) | (std::uint64_t(indices) << 32);
}

void compress(Pixels& p, sg_pixel_format format, unsigned first, Source prefix) {
    Pixels out{p.width, p.height, p.levels, p.format, format, {}};
    out.bytes.resize(out.offset(out.levels));
    std::copy(prefix.begin(), prefix.end(), out.bytes.begin());
    size_t pos = prefix.size();
    for (unsigned level = first; level < p.levels; ++level) {
        const unsigned w = p.levelWidth(level), h = p.levelHeight(level);
        const auto* src = p.bytes.data() + p.offset(level);
        for (unsigned y = 0; y < h; y += 4) {
            for (unsigned x = 0; x < w; x += 4) {
                Block block;
                for (unsigned i = 0; i < 16; ++i) {
                    unsigned u = std::min(x + i % 4, w - 1), v = std::min(y + i / 4, h - 1);
                    std::memcpy(block[i].data(), src + 4 * (v * w + u), 4);
                }
                if (format == bc2) {
                    std::uint64_t alpha = 0;
                    for (unsigned i = 0; i < 16; ++i)
                        alpha |= std::uint64_t((block[i][3] + 8) / 17) << (4 * i);
                    Binary::putLittle(out.bytes, pos, alpha);
                    pos += 8;
                }
                Binary::putLittle(out.bytes, pos, colorBlock(block));
                pos += 8;
            }
        }
    }
    p = std::move(out);
}

Pixels newPixels(unsigned w, unsigned h, unsigned levels) {
    return {w, h, mipCount(w, h, levels), D3DFMT_A8R8G8B8, SG_PIXELFORMAT_NONE, {}};
}
Pixels fromDds(Source file, unsigned levels, sg_pixel_format generated) {
    auto field = [&](size_t i) { return little<std::uint32_t>(file, i); };
    if (file.size() < 128 || field(4) != 124 || field(76) != 32)
        throw std::runtime_error("Invalid DDS header");
    auto p = newPixels(field(16), field(12), levels);
    if (p.width % 4 || p.height % 4) generated = SG_PIXELFORMAT_NONE;
    const unsigned stored = std::min(p.levels, std::max(field(28), 1u));
    auto src = file.subspan(128);
    if (field(80) & 4) {
        switch (field(84)) {
            case 0x31545844: p.blocks = bc1; break; // DXT1
            case 0x33545844: p.blocks = bc2; break; // DXT3
            case 0x35545844: p.blocks = bc3; break; // DXT5
            default: throw std::runtime_error("Unsupported DDS FourCC");
        }
        const auto size = p.offset(stored);
        if (src.size() < size) throw std::runtime_error("Truncated compressed DDS");
        p.bytes.assign(src.begin(), src.begin() + size);
        if (stored == p.levels) return p;
        const auto blocks = p.blocks;
        p.levels = stored;
        p.decompress();
        p.levels = mipCount(p.width, p.height, levels);
        generateMips(p, stored);
        // Preserve the artist-supplied blocks exactly. Only the missing
        // BC2 mip levels need to be compressed after box filtering.
        if (generated == bc2 && blocks == bc2)
            compress(p, bc2, stored, src.first(size));
    } else {
        const auto bits = field(88);
        if (bits != 8 && bits != 16 && bits != 24 && bits != 32)
            throw std::runtime_error("Unsupported DDS pixel format");
        const auto size = p.offset(stored);
        if (src.size() < size / 4 * (bits / 8)) throw std::runtime_error("Truncated DDS");
        p.bytes.resize(p.offset(p.levels));
        const std::uint32_t masks[]{field(100), field(96), field(92), field(104)};
        const bool gray = (field(80) & 0x20000) != 0;
        for (size_t i = 0; i < size; i += 4) {
            std::uint32_t raw = 0;
            for (unsigned j = 0; j < bits; j += 8) raw |= unsigned(src[j / 8]) << j;
            src = src.subspan(bits / 8);
            for (int c = 0; c < 4; ++c) {
                const auto mask = masks[gray && c < 3 ? 2 : c];
                p.bytes[i + c] = mask ? Byte((std::uint64_t(raw & mask) * 255 + mask / 2) / mask) : 255;
            }
        }
        generateMips(p, stored);
        if (generated == bc1 && bits == 24) compress(p, bc1, 0, {});
    }
    return p;
}

Pixels fromPng(Source file, unsigned levels) {
    CBitmap bitmap;
    if (file.size() > INT32_MAX || !bitmap.LoadFromPNG(const_cast<Byte*>(file.data()), int(file.size())))
        throw std::runtime_error("Invalid PNG texture");
    auto p = newPixels(bitmap.SizeX(), bitmap.SizeY(), levels);
    p.bytes.resize(p.offset(p.levels));
    auto* out = p.bytes.data();
    const auto stride = bitmap.BytePP();
    for (unsigned y = 0; y < p.height; ++y) {
        const auto* in = bitmap.Data() + y * bitmap.Pitch();
        for (unsigned x = 0; x < p.width; ++x) {
            *out++ = stride > 1 ? in[2] : in[0];
            *out++ = stride > 1 ? in[1] : in[0];
            *out++ = in[0];
            *out++ = stride == 4 ? in[3] : 255;
            in += stride;
        }
    }
    generateMips(p, 1);
    return p;
}

// libjpeg reports errors via longjmp. Keep all mutable state outside the
// protected stack frame; the caller owns the decoder and output storage.
struct Jpeg {
    jpeg_decompress_struct decoder{};
    jpeg_error_mgr errors{};
    std::jmp_buf jump{};
    Bytes row;
    Pixels pixels;
    ~Jpeg() { jpeg_destroy_decompress(&decoder); }
    bool read(Source file, unsigned levels) {
        decoder.err = jpeg_std_error(&errors);
        errors.error_exit = [](j_common_ptr c) {
            std::longjmp(static_cast<Jpeg*>(c->client_data)->jump, 1);
        };
        decoder.client_data = this;
        if (setjmp(jump)) return false;
        jpeg_create_decompress(&decoder);
        jpeg_mem_src(&decoder, file.data(), file.size());
        jpeg_read_header(&decoder, TRUE);
        decoder.out_color_space = JCS_RGB;
        pixels = newPixels(decoder.image_width, decoder.image_height, levels);
        jpeg_start_decompress(&decoder);
        row.resize(pixels.width * 3);
        pixels.bytes.resize(pixels.offset(pixels.levels));
        while (decoder.output_scanline < decoder.output_height) {
            auto* out = pixels.bytes.data() + decoder.output_scanline * pixels.width * 4;
            auto* line = row.data();
            if (jpeg_read_scanlines(&decoder, &line, 1) != 1) return false;
            for (unsigned i = 0; i < row.size(); i += 3) {
                *out++ = row[i + 2];
                *out++ = row[i + 1];
                *out++ = row[i];
                *out++ = 255;
            }
        }
        return jpeg_finish_decompress(&decoder);
    }
};
} // namespace

unsigned mipCount(unsigned width, unsigned height, unsigned requested) {
    checkSize(width, height);
    const auto limit = std::bit_width(std::max(width, height));
    return requested ? std::min<unsigned>(limit, requested) : limit;
}

unsigned Pixels::pixelSize() const {
    switch (format) {
        case D3DFMT_L8: case D3DFMT_A8: return 1;
        case D3DFMT_A8L8: case D3DFMT_A4R4G4B4: case D3DFMT_X1R5G5B5:
        case D3DFMT_A8R3G3B2: case D3DFMT_R5G6B5: return 2;
        case D3DFMT_R8G8B8: return 3;
        default: return 4;
    }
}

size_t Pixels::levelSize(unsigned i) const {
    const auto w = levelWidth(i), h = levelHeight(i);
    if (blocks != SG_PIXELFORMAT_NONE)
        return size_t((w + 3) / 4) * ((h + 3) / 4) * (blocks == bc1 ? 8 : 16);
    return size_t(w) * h * pixelSize();
}
size_t Pixels::offset(unsigned level) const {
    size_t size = 0;
    for (unsigned i = 0; i < level; ++i) size += levelSize(i);
    return size;
}

void Pixels::decompress() {
    if (blocks == SG_PIXELFORMAT_NONE) return;
    Source src(bytes);
    const auto step = blocks == bc1 ? 8u : 16u;
    Bytes output;
    for (unsigned level = 0; level < levels; ++level) {
        const auto w = levelWidth(level), h = levelHeight(level);
        const size_t start = output.size();
        output.resize(start + size_t(w) * h * 4);
        auto* row = output.data() + start;
        for (unsigned y = 0; y < h; y += 4) {
            for (unsigned x = 0; x < w; x += 4) {
                if (src.size() < step) throw std::runtime_error("Truncated DDS block");
                decodeBlock(src.first(step), blocks, row + (y * w + x) * 4,
                            std::min(4u, w - x), std::min(4u, h - y), w * 4);
                src = src.subspan(step);
            }
        }
    }
    bytes.swap(output);
    blocks = SG_PIXELFORMAT_NONE;
}

Bytes Pixels::rgba(bool invert) const {
    if (blocks != SG_PIXELFORMAT_NONE) throw std::logic_error("Expected decoded texture");
    const size_t size = offset(levels);
    if (bytes.size() < size) throw std::runtime_error("Truncated Matrix texture");
    const auto step = pixelSize();
    Bytes out(size / step * 4);
    auto* dst = out.data();
    for (unsigned i = 0; i < levels; ++i) {
        const auto w = levelWidth(i), h = levelHeight(i);
        const auto* data = bytes.data() + offset(i);
        for (unsigned y = 0; y < h; ++y) {
            auto* src = data + (invert ? h - 1 - y : y) * w * step;
            if (format == D3DFMT_A8R8G8B8 || format == D3DFMT_X8R8G8B8) {
                for (unsigned x = 0; x < w; ++x, src += 4, dst += 4) {
                    dst[0] = src[2];
                    dst[1] = src[1];
                    dst[2] = src[0];
                    dst[3] = format == D3DFMT_A8R8G8B8 ? src[3] : 255;
                }
                continue;
            }
            for (unsigned x = 0; x < w; ++x, src += step) {
                Color c{};
                switch (format) {
                    case D3DFMT_L8: c = {src[0],src[0],src[0],255}; break;
                    case D3DFMT_A8: c = {255,255,255,src[0]}; break;
                    case D3DFMT_A8L8: c = {src[0],src[0],src[0],src[1]}; break;
                    case D3DFMT_A4R4G4B4:
                        c = {Byte((src[0]&15)*17),Byte((src[0]>>4)*17),Byte((src[1]&15)*17),Byte((src[1]>>4)*17)};
                        break;
                    case D3DFMT_X1R5G5B5:
                        c = {expand(5,src[0]&31),expand(5,(src[0]>>5)|((src[1]&3)<<3)),expand(5,(src[1]>>2)&31),255};
                        break;
                    case D3DFMT_R5G6B5: c = rgb565(src[0] | (src[1] << 8)); break;
                    case D3DFMT_A8R3G3B2:
                        c = {expand(2,src[0]&3),expand(3,(src[0]>>2)&7),expand(3,src[0]>>5),src[1]};
                        break;
                    default: c = {src[0], src[1], src[2], 255}; break;
                }
                *dst++ = c[2]; *dst++ = c[1]; *dst++ = c[0]; *dst++ = c[3];
            }
        }
    }
    return out;
}

Pixels decode(Source file, unsigned requestedLevels, sg_pixel_format generated) {
    if (file.size() >= 4 && !std::memcmp(file.data(), "DDS ", 4))
        return fromDds(file, requestedLevels, generated);
    if (file.size() >= 8 && !std::memcmp(file.data(), "\x89PNG\r\n\x1a\n", 8))
        return fromPng(file, requestedLevels);
    if (file.size() >= 2 && file[0] == 255 && file[1] == 216) {
        Jpeg decoder;
        if (!decoder.read(file, requestedLevels)) throw std::runtime_error("Invalid JPEG texture");
        generateMips(decoder.pixels, 1);
        return std::move(decoder.pixels);
    }
    throw std::runtime_error("Unknown texture format");
}
} // namespace Matrix::Render
