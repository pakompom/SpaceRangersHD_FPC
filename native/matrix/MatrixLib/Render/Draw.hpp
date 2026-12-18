// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include "HostedTypes.hpp"
#include "MatrixMath.hpp"
#include <MatrixPlatform/RenderTarget.h>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <span>

// Material vocabulary used by the original terrain, model, UI and effects
// code. Keep the names here, but use compact indices for the state cache.
// None of these types is part of the host ABI or a serialized file layout.
using D3DCOLOR = DWORD;
constexpr D3DCOLOR D3DCOLOR_XRGB(unsigned r, unsigned g, unsigned b) {
    return 0xff000000u | ((r & 255) << 16) | ((g & 255) << 8) | (b & 255);
}
constexpr HRESULT D3D_OK = S_OK;
enum D3DFORMAT {
    D3DFMT_UNKNOWN, D3DFMT_A8R8G8B8, D3DFMT_X8R8G8B8, D3DFMT_R8G8B8, D3DFMT_A4R4G4B4,
    D3DFMT_X1R5G5B5, D3DFMT_R5G6B5, D3DFMT_A8R3G3B2, D3DFMT_A8, D3DFMT_L8,
    D3DFMT_A8L8, D3DFMT_DXT1, D3DFMT_INDEX16, D3DFMT_INDEX32, D3DFMT_D24S8
};
enum D3DPOOL { D3DPOOL_DEFAULT, D3DPOOL_MANAGED, D3DPOOL_SYSTEMMEM };
enum D3DPRIMITIVETYPE {
    D3DPT_POINTLIST = 1, D3DPT_LINELIST, D3DPT_LINESTRIP, D3DPT_TRIANGLELIST, D3DPT_TRIANGLESTRIP, D3DPT_TRIANGLEFAN
};
enum D3DRENDERSTATETYPE {
    D3DRS_ZENABLE, D3DRS_ZWRITEENABLE, D3DRS_ZFUNC, D3DRS_CULLMODE, D3DRS_FILLMODE,
    D3DRS_ALPHABLENDENABLE, D3DRS_SRCBLEND, D3DRS_DESTBLEND, D3DRS_COLORWRITEENABLE,
    D3DRS_ALPHATESTENABLE, D3DRS_ALPHAFUNC, D3DRS_ALPHAREF, D3DRS_TEXTUREFACTOR,
    D3DRS_STENCILENABLE, D3DRS_STENCILFUNC, D3DRS_STENCILFAIL, D3DRS_STENCILZFAIL,
    D3DRS_STENCILPASS, D3DRS_STENCILREF, D3DRS_STENCILMASK, D3DRS_STENCILWRITEMASK,
    D3DRS_TWOSIDEDSTENCILMODE, D3DRS_CCW_STENCILFUNC, D3DRS_CCW_STENCILFAIL,
    D3DRS_CCW_STENCILZFAIL, D3DRS_CCW_STENCILPASS, D3DRS_SHADEMODE,
    D3DRS_FOGENABLE, D3DRS_FOGTABLEMODE, D3DRS_FOGVERTEXMODE, D3DRS_FOGCOLOR, D3DRS_FOGSTART,
    D3DRS_FOGEND, D3DRS_LIGHTING, D3DRS_NORMALIZENORMALS, D3DRS_AMBIENT,
    D3DRS_SPECULARMATERIALSOURCE, D3DRS_MULTISAMPLEANTIALIAS, RenderStateCount
};
enum D3DSAMPLERSTATETYPE {
    D3DSAMP_ADDRESSU, D3DSAMP_ADDRESSV, D3DSAMP_MINFILTER, D3DSAMP_MAGFILTER,
    D3DSAMP_MIPFILTER, D3DSAMP_MAXANISOTROPY, D3DSAMP_MIPMAPLODBIAS, SamplerStateCount
};
enum D3DTEXTURESTAGESTATETYPE {
    D3DTSS_COLOROP, D3DTSS_COLORARG1, D3DTSS_COLORARG2, D3DTSS_ALPHAOP, D3DTSS_ALPHAARG1, D3DTSS_ALPHAARG2,
    D3DTSS_RESULTARG, D3DTSS_TEXCOORDINDEX, D3DTSS_TEXTURETRANSFORMFLAGS, StageStateCount
};
enum D3DTRANSFORMSTATETYPE {
    D3DTS_WORLD, D3DTS_VIEW, D3DTS_PROJECTION, D3DTS_TEXTURE0, D3DTS_TEXTURE1, D3DTS_TEXTURE2,
    D3DTS_TEXTURE3, D3DTS_TEXTURE4, D3DTS_TEXTURE5, D3DTS_TEXTURE6, D3DTS_TEXTURE7, TransformCount
};
// Battle.glsl consumes these IDs directly in combine() and arg().
enum D3DTEXTUREOP {
    D3DTOP_DISABLE = 1, D3DTOP_SELECTARG1 = 2, D3DTOP_SELECTARG2 = 3, D3DTOP_MODULATE = 4,
    D3DTOP_MODULATE2X = 5, D3DTOP_ADD = 6, D3DTOP_SUBTRACT = 7, D3DTOP_BLENDTEXTUREALPHA = 8,
    D3DTOP_BLENDCURRENTALPHA = 9, D3DTOP_BLENDFACTORALPHA = 10
};
enum : DWORD { D3DTA_DIFFUSE = 0, D3DTA_CURRENT = 1, D3DTA_TEXTURE = 2, D3DTA_TFACTOR = 3,
               D3DTA_TEMP = 4, D3DTA_COMPLEMENT = 16 };
enum : DWORD { D3DTSS_TCI_PASSTHRU, D3DTSS_TCI_CAMERASPACENORMAL = 0x10000, D3DTSS_TCI_CAMERASPACEREFLECTIONVECTOR = 0x30000 };
enum : DWORD { D3DTTFF_DISABLE, D3DTTFF_COUNT2 = 2, D3DTTFF_COUNT3 };
enum : DWORD { D3DCMP_EQUAL, D3DCMP_NOTEQUAL, D3DCMP_LESSEQUAL, D3DCMP_GREATEREQUAL, D3DCMP_ALWAYS };
enum : DWORD { D3DBLEND_ZERO, D3DBLEND_ONE, D3DBLEND_SRCALPHA, D3DBLEND_INVSRCALPHA, D3DBLEND_SRCCOLOR,
               D3DBLEND_DESTALPHA, D3DBLEND_INVDESTALPHA };
enum : DWORD { D3DCULL_NONE, D3DCULL_CW, D3DCULL_CCW };
enum : DWORD { D3DSTENCILOP_KEEP, D3DSTENCILOP_ZERO, D3DSTENCILOP_REPLACE, D3DSTENCILOP_INCR, D3DSTENCILOP_DECR };
enum : DWORD { D3DTADDRESS_WRAP, D3DTADDRESS_CLAMP };
enum : DWORD { D3DTEXF_NONE, D3DTEXF_POINT, D3DTEXF_LINEAR, D3DTEXF_ANISOTROPIC };
enum : DWORD { D3DCLEAR_TARGET = 1, D3DCLEAR_ZBUFFER = 2, D3DCLEAR_STENCIL = 4 };
enum : DWORD { D3DFVF_XYZ = 2, D3DFVF_XYZRHW = 4, D3DFVF_XYZB1 = 6, D3DFVF_NORMAL = 16,
               D3DFVF_DIFFUSE = 64, D3DFVF_TEX1 = 256, D3DFVF_TEX2 = 512 };
constexpr DWORD D3DFVF_TEXCOORDSIZE3(int i) { return 1u << (16 + 2 * i); }
enum : DWORD { D3DUSAGE_WRITEONLY = 1, D3DUSAGE_DYNAMIC = 2, D3DUSAGE_RENDERTARGET = 4, D3DUSAGE_POINTS = 8 };
enum : DWORD { D3DLOCK_DISCARD = 1, D3DLOCK_NOOVERWRITE = 2, D3DLOCK_READONLY = 4 };
enum : DWORD { D3DX_FILTER_NONE, D3DX_FILTER_BOX, D3DX_FILTER_TRIANGLE, D3DX_FILTER_DITHER = 4 };
enum : DWORD { D3DFOG_NONE, D3DFOG_LINEAR };
enum : DWORD { D3DSHADE_FLAT, D3DSHADE_GOURAUD };
enum : DWORD { D3DFILL_SOLID, D3DFILL_WIREFRAME };
enum : DWORD { D3DZB_FALSE, D3DZB_TRUE };
constexpr DWORD D3DLIGHT_DIRECTIONAL = 1, D3DMULTISAMPLE_NONE = 0, D3DMCS_MATERIAL = 0,
    D3DADAPTER_DEFAULT = 0, D3DPRASTERCAPS_WFOG = 1, D3DSTENCILCAPS_TWOSIDED = 1;

struct D3DRECT { LONG x1, y1, x2, y2; };
struct D3DLOCKED_RECT { int Pitch; void* pBits; };
struct D3DSURFACE_DESC {
    D3DFORMAT Format;
    D3DPOOL Pool;
    UINT Width, Height;
    DWORD MultiSampleType, MultiSampleQuality, Usage;
};
struct D3DCOLORVALUE { float r, g, b, a; };
struct D3DMATERIAL9 { D3DCOLORVALUE Diffuse, Ambient, Specular, Emissive; float Power; };
struct D3DLIGHT9 {
    DWORD Type;
    D3DCOLORVALUE Diffuse, Specular, Ambient;
    D3DXVECTOR3 Direction;
};
struct D3DCAPS9 {
    int MaxSimultaneousTextures = 6;
    int MaxAnisotropy = 16;
    DWORD StencilCaps = D3DSTENCILCAPS_TWOSIDED;
    DWORD RasterCaps = 0;
};
struct D3DPRESENT_PARAMETERS { BOOL Windowed = TRUE; DWORD MultiSampleType = D3DMULTISAMPLE_NONE; };
struct D3DDISPLAYMODE { D3DFORMAT Format = D3DFMT_X8R8G8B8; };

namespace Matrix::Render {
// IDs shared with surface_fs in Battle.glsl. Stage edits cancel the shortcut.
enum class SurfaceMode {
    None = 0, Mask = 1, Water = 2, Shore = 3, Reflection = 4, TintedReflection = 5,
    Macro = 6, MacroGloss = 7, TerrainGloss = 8, Glow = 9
};
struct Modulation;
// Keep receiver UVs local until the fragment shader clamps them to their
// atlas tile. A standalone shadow occupies the full unit square.
struct ProjectedVertex {
    D3DXVECTOR3 v;
    float tu, tv;
    float extent = 1, x = 0, y = 0;
    static constexpr DWORD FVF = D3DFVF_XYZ | D3DFVF_TEX2 | D3DFVF_TEXCOORDSIZE3(0);
};

struct PropInstance {
    D3DMATRIX worldView;
    DWORD color;
};
// Borrow the instance list only while issuing the shared model draw.
class PropBatch {
    std::span<const PropInstance>& current;
    std::span<const PropInstance> previous;
public:
    explicit PropBatch(std::span<const PropInstance> instances);
    ~PropBatch() { current = previous; }
    PropBatch(const PropBatch&) = delete;
    PropBatch& operator=(const PropBatch&) = delete;
};

class Device;
class Texture;
class Surface;
class Buffer;
struct Image;

void initialize(int width, int height, const MatrixRenderTarget* target = nullptr);
void resize(int width, int height);
// A new graphics device invalidates procedurally rendered images.
bool beginFrame(const MatrixRenderTarget& target);
void endFrame();
void shutdown() noexcept;
void overlayStrip(const D3DXVECTOR4* vertices, unsigned count, DWORD color);

class Resource {
    unsigned refs_ = 1;
protected:
    Resource() = default;
    virtual ~Resource() = default;
public:
    Resource(const Resource&) = delete;
    Resource& operator=(const Resource&) = delete;
    void AddRef() { ++refs_; }
    void Release() { if (--refs_ == 0) delete this; }
};

class Texture final : public Resource {
public:
    explicit Texture(std::shared_ptr<Image> image);
    ~Texture() override;
    UINT GetLevelCount() const;
    HRESULT GetLevelDesc(UINT level, D3DSURFACE_DESC* desc) const;
    HRESULT GetSurfaceLevel(UINT level, Surface** surface);
    HRESULT LockRect(UINT level, D3DLOCKED_RECT* lock, const RECT* area, DWORD flags);
    HRESULT UnlockRect(UINT level);
    HRESULT AddDirtyRect(const RECT* area);
    void PreLoad();
    const std::shared_ptr<Image>& image() const { return image_; }
private:
    std::shared_ptr<Image> image_;
};

class Surface final : public Resource {
public:
    Surface(std::shared_ptr<Image> image, UINT level);
    HRESULT GetDesc(D3DSURFACE_DESC* desc) const;
    HRESULT LockRect(D3DLOCKED_RECT* lock, const RECT* area, DWORD flags);
    HRESULT UnlockRect();
    const std::shared_ptr<Image>& image() const { return image_; }
    UINT level() const { return level_; }
private:
    std::shared_ptr<Image> image_;
    UINT level_;
};

struct Geometry;
class Buffer final : public Resource {
public:
    explicit Buffer(std::shared_ptr<Geometry> geometry);
    HRESULT Lock(UINT offset, UINT length, void** memory, DWORD flags);
    HRESULT Unlock();
    const std::shared_ptr<Geometry>& geometry() const { return geometry_; }
private:
    std::shared_ptr<Geometry> geometry_;
};

class Device {
public:
    HRESULT SetRenderState(D3DRENDERSTATETYPE state, DWORD value);
    HRESULT SetSamplerState(DWORD stage, D3DSAMPLERSTATETYPE state, DWORD value);
    HRESULT SetTextureStageState(DWORD stage, D3DTEXTURESTAGESTATETYPE state, DWORD value);
    void SetSurfaceMode(SurfaceMode mode);
    void SetModulation(Modulation mode);
    HRESULT SetTexture(DWORD stage, Texture* texture);
    HRESULT SetTransform(D3DTRANSFORMSTATETYPE type, const D3DMATRIX* matrix);
    HRESULT GetTransform(D3DTRANSFORMSTATETYPE type, D3DMATRIX* matrix);
    HRESULT SetMaterial(const D3DMATERIAL9* material);
    HRESULT SetLight(DWORD index, const D3DLIGHT9* light);
    HRESULT LightEnable(DWORD index, BOOL enabled);
    HRESULT SetViewport(const D3DVIEWPORT9* viewport);
    HRESULT GetViewport(D3DVIEWPORT9* viewport);
    HRESULT SetFVF(DWORD format);
    HRESULT SetIndices(Buffer* indices);
    HRESULT SetStreamSource(UINT stream, Buffer* vertices, UINT offset, UINT stride);
    HRESULT CreateVertexBuffer(UINT bytes, DWORD usage, DWORD format, D3DPOOL pool, Buffer** vertices, void*);
    HRESULT CreateIndexBuffer(UINT bytes, DWORD usage, D3DFORMAT format, D3DPOOL pool, Buffer** indices, void*);
    HRESULT CreateTexture(UINT width, UINT height, UINT levels, DWORD usage, D3DFORMAT format,
                          D3DPOOL pool, Texture** texture, void*);
    HRESULT UpdateTexture(Texture* from, Texture* to);
    HRESULT CreateDepthStencilSurface(UINT width, UINT height, D3DFORMAT format, DWORD samples, DWORD quality,
                                      BOOL discard, Surface** surface, void*);
    HRESULT CreateRenderTarget(UINT width, UINT height, D3DFORMAT format, DWORD samples, DWORD quality,
                               BOOL lockable, Surface** surface, void*);
    HRESULT GetRenderTarget(DWORD index, Surface** surface);
    HRESULT GetDepthStencilSurface(Surface** surface);
    HRESULT SetRenderTarget(DWORD index, Surface* surface);
    HRESULT SetDepthStencilSurface(Surface* surface);
    HRESULT ColorFill(Surface* surface, const RECT* area, D3DCOLOR color);
    HRESULT BeginScene();
    HRESULT EndScene();
    HRESULT Clear(DWORD count, const D3DRECT* rects, DWORD flags, D3DCOLOR color, float z, DWORD stencil);
    bool OpaqueModelPass() const;
    void DrawShadowRays(INT base, UINT count, const WORD* indices, const D3DXVECTOR4& ray, const D3DXVECTOR4& plane);
    bool MergeMaskPass() const;
    HRESULT DrawPrimitive(D3DPRIMITIVETYPE type, UINT start, UINT primitives);
    HRESULT DrawIndexedPrimitive(D3DPRIMITIVETYPE type, INT base, UINT first, UINT count, UINT start, UINT primitives);
    HRESULT DrawTransientIndices(D3DPRIMITIVETYPE type, INT base, UINT primitives, const WORD* indices);
    HRESULT DrawPrimitiveUP(D3DPRIMITIVETYPE type, UINT primitives, const void* vertices, UINT stride);
    // Transient vertices with the index buffer already bound by SetIndices.
    HRESULT DrawIndexedTransient(D3DPRIMITIVETYPE type, UINT count, UINT primitives, const void* vertices, UINT stride);
    HRESULT DrawIndexedPrimitiveUP(D3DPRIMITIVETYPE type, UINT first, UINT count, UINT primitives,
                                   const void* indices, D3DFORMAT format, const void* vertices, UINT stride);
    HRESULT GetDisplayMode(UINT index, D3DDISPLAYMODE* mode);
    HRESULT GetAdapterDisplayMode(UINT index, D3DDISPLAYMODE* mode) { return GetDisplayMode(index, mode); }
    UINT GetAvailableTextureMem() const;
};
} // namespace Matrix::Render

using IDirect3D9 = Matrix::Render::Device;
using IDirect3DDevice9 = Matrix::Render::Device;
using IDirect3DVertexBuffer9 = Matrix::Render::Buffer;
using IDirect3DIndexBuffer9 = Matrix::Render::Buffer;
using IDirect3DTexture9 = Matrix::Render::Texture;
using LPDIRECT3DTEXTURE9 = IDirect3DTexture9*;
using IDirect3DSurface9 = Matrix::Render::Surface;

HRESULT D3DXCreateTextureFromFileInMemoryEx(IDirect3DDevice9*, const void* source, UINT bytes, UINT width, UINT height,
                                           UINT levels, DWORD usage, D3DFORMAT format, D3DPOOL pool, DWORD filter,
                                           DWORD mipFilter, D3DCOLOR key, void*, void*, IDirect3DTexture9** texture);
HRESULT D3DXLoadSurfaceFromSurface(IDirect3DSurface9* to, void*, const RECT*, IDirect3DSurface9* from, void*,
                                   const RECT*, DWORD, D3DCOLOR);
inline HRESULT D3DXCreateTexture(IDirect3DDevice9* device, UINT width, UINT height, UINT levels,
                                 DWORD usage, D3DFORMAT format, D3DPOOL pool, IDirect3DTexture9** texture) {
    return device->CreateTexture(width, height, levels, usage, format, pool, texture, nullptr);
}
