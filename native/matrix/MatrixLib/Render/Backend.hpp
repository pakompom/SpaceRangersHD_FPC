// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include "Image.hpp"
#include "Material.hpp"
#include <array>
#include <exception>

namespace Matrix::Render {
constexpr unsigned MaxStages = 8;
using Stage = std::array<DWORD, StageStateCount>;
using Sampler = std::array<DWORD, SamplerStateCount>;
struct BufferStorage {
    sg_buffer handle{};
    uint32_t generation{};
    uint64_t pinnedPass{};
    ~BufferStorage();
};

struct Geometry {
    Bytes bytes;
    std::shared_ptr<BufferStorage> gpu;
    bool index{}, wide{}, dynamic{};
    size_t written{};
    size_t lockEnd{};
    unsigned revision{};
    uint64_t streamPass{};
    unsigned streamRevision{};
    int streamStart{}, streamOffset{};
};

struct DrawState {
    std::array<DWORD, RenderStateCount> render{};
    std::array<Sampler, MaxStages> samplers{};
    std::array<Stage, MaxStages> stages{};
    MaterialPlan plan{};
    std::span<const PropInstance> props;
    std::array<D3DMATRIX, TransformCount> matrix{};
    D3DMATERIAL9 material{};
    D3DLIGHT9 light{};
    D3DXVECTOR3 viewLight{};
    bool lightEnabled{};

    void updateLightDirection() {
        D3DXVec3TransformNormal(&viewLight, &light.Direction, &matrix[D3DTS_VIEW]);
        D3DXVec3Normalize(&viewLight, &viewLight);
    }
    DWORD fvf{};
    D3DVIEWPORT9 viewport{};
    UINT vertexOffset{}, stride{};
    std::shared_ptr<Geometry> vertices, indices;
    std::array<std::shared_ptr<Image>, MaxStages> textures;
};

struct Batch {
    D3DPRIMITIVETYPE primitive;
    UINT first, count;
    INT base;
    UINT stride;
    const void* vertices;
    const void* indices;
    D3DFORMAT indexFormat;
    UINT vertexCount{}; // Explicit size of an indexed draw's transient vertex array.
    const D3DXVECTOR4* shadow{};
};

struct Frame {
    MatrixRenderTarget host{};
    std::shared_ptr<Image> color;
    std::shared_ptr<Image> depth;
    DrawState state{};
};

Frame& frame();
uint32_t generation() noexcept;
bool hardware() noexcept;
bool inverted() noexcept;
MatrixRenderQueue* renderQueue() noexcept;

// Resource creation can be requested while preparing the next frame.
// Keep the device on its owner thread and propagate allocation failures.
template<class F> void onDevice(F fn) {
    if (auto* queue = renderQueue()) {
        struct Call {
            F& fn;
            std::exception_ptr error;
        } call{fn, {}};
        queue->invoke([](void* data) {
            auto& call = *static_cast<Call*>(data);
            try { call.fn(); }
            catch (...) { call.error = std::current_exception(); }
        }, &call);
        if (call.error) std::rethrow_exception(call.error);
    } else {
        fn();
    }
}

void resetBackend() noexcept;
void flush(bool endScene = false);
void clear(DWORD flags, DWORD color, float z, DWORD stencil);
void enqueue(const DrawState& state, const Batch& draw);
void uploadTarget(Image& image);
} // namespace Matrix::Render
