// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version

#pragma once

#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <concepts>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>
#include <numbers>
#include <type_traits>

// Portable math for the original engine's left-handed coordinate system.
// Vectors multiply matrices from the left. Translation is in row four.
// Plain floats are intentional: these types also appear in packed vertex data.
inline constexpr float D3DX_PI = std::numbers::pi_v<float>;

struct D3DXVECTOR2 {
    float x, y;
    bool operator==(const D3DXVECTOR2&) const = default;
};
struct D3DXVECTOR3 {
    float x, y, z;
    bool operator==(const D3DXVECTOR3&) const = default;
};
struct D3DXVECTOR4 {
    float x, y, z, w;
    bool operator==(const D3DXVECTOR4&) const = default;
};
struct D3DXQUATERNION { float x, y, z, w; };
struct D3DXPLANE { float a, b, c, d; };
struct D3DXMATRIX {
    float _11, _12, _13, _14;
    float _21, _22, _23, _24;
    float _31, _32, _33, _34;
    float _41, _42, _43, _44;
    bool operator==(const D3DXMATRIX&) const = default;
};
static_assert(sizeof(D3DXVECTOR2) == 8 && sizeof(D3DXVECTOR3) == 12 && sizeof(D3DXVECTOR4) == 16);
static_assert(sizeof(D3DXMATRIX) == 64 && sizeof(D3DXPLANE) == 16);

template<class T>
concept MatrixVector = std::same_as<T,D3DXVECTOR2> || std::same_as<T,D3DXVECTOR3> || std::same_as<T,D3DXVECTOR4>;

template<class V> constexpr std::enable_if_t<MatrixVector<V>, V&> operator+=(V& a, const V& b) {
    a.x += b.x;
    a.y += b.y;
    if constexpr (requires { a.z; }) a.z += b.z;
    if constexpr (requires { a.w; }) a.w += b.w;
    return a;
}
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V&> operator-=(V& a, const V& b) {
    a.x -= b.x;
    a.y -= b.y;
    if constexpr (requires { a.z; }) a.z -= b.z;
    if constexpr (requires { a.w; }) a.w -= b.w;
    return a;
}
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V&> operator*=(V& a, float scale) {
    a.x *= scale;
    a.y *= scale;
    if constexpr (requires { a.z; }) a.z *= scale;
    if constexpr (requires { a.w; }) a.w *= scale;
    return a;
}
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V&> operator/=(V& a, float scale) { return a *= 1.f / scale; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator+(V a, const V& b) { return a += b; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator-(V a, const V& b) { return a -= b; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator-(V a) { return a *= -1.f; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator*(V a, float scale) { return a *= scale; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator*(float scale, V a) { return a *= scale; }
template<class V> constexpr std::enable_if_t<MatrixVector<V>, V> operator/(V a, float scale) { return a /= scale; }

inline constexpr float D3DXVec2Dot(const D3DXVECTOR2* a, const D3DXVECTOR2* b) {
    return a->x * b->x + a->y * b->y;
}
inline constexpr float D3DXVec3Dot(const D3DXVECTOR3* a, const D3DXVECTOR3* b) {
    return a->x * b->x + a->y * b->y + a->z * b->z;
}
inline constexpr float D3DXVec2LengthSq(const D3DXVECTOR2* v) { return D3DXVec2Dot(v, v); }
inline constexpr float D3DXVec3LengthSq(const D3DXVECTOR3* v) { return D3DXVec3Dot(v, v); }
inline float D3DXVec2Length(const D3DXVECTOR2* v) { return std::sqrt(D3DXVec2LengthSq(v)); }
inline float D3DXVec3Length(const D3DXVECTOR3* v) { return std::sqrt(D3DXVec3LengthSq(v)); }

inline D3DXVECTOR2* D3DXVec2Normalize(D3DXVECTOR2* out, const D3DXVECTOR2* v) {
    const float len = D3DXVec2Length(v);
    *out = len ? *v / len : D3DXVECTOR2{};
    return out;
}
inline D3DXVECTOR3* D3DXVec3Normalize(D3DXVECTOR3* out, const D3DXVECTOR3* v) {
    const float len = D3DXVec3Length(v);
    *out = len ? *v / len : D3DXVECTOR3{};
    return out;
}
inline D3DXVECTOR3* D3DXVec3Cross(D3DXVECTOR3* out, const D3DXVECTOR3* a, const D3DXVECTOR3* b) {
    *out = {a->y * b->z - a->z * b->y, a->z * b->x - a->x * b->z, a->x * b->y - a->y * b->x};
    return out;
}

namespace Matrix::Math {
using Rows = std::array<std::array<float, 4>, 4>;

inline constexpr D3DXVECTOR4 transform(D3DXVECTOR4 v, const D3DXMATRIX& m) {
    return {
        v.x * m._11 + v.y * m._21 + v.z * m._31 + v.w * m._41,
        v.x * m._12 + v.y * m._22 + v.z * m._32 + v.w * m._42,
        v.x * m._13 + v.y * m._23 + v.z * m._33 + v.w * m._43,
        v.x * m._14 + v.y * m._24 + v.z * m._34 + v.w * m._44
    };
}
} // namespace Matrix::Math

inline constexpr D3DXMATRIX operator*(const D3DXMATRIX& a, const D3DXMATRIX& b) {
    auto rows = std::bit_cast<std::array<D3DXVECTOR4,4>>(a);
    for (auto& row : rows) row = Matrix::Math::transform(row, b);
    return std::bit_cast<D3DXMATRIX>(rows);
}
inline D3DXMATRIX& operator*=(D3DXMATRIX& a, const D3DXMATRIX& b) { return a = a * b; }

inline D3DXMATRIX* D3DXMatrixMultiply(D3DXMATRIX* out, const D3DXMATRIX* a, const D3DXMATRIX* b) {
    *out = *a * *b;
    return out;
}
inline D3DXMATRIX* D3DXMatrixTranspose(D3DXMATRIX* out, const D3DXMATRIX* m) {
    *out = {m->_11,m->_21,m->_31,m->_41, m->_12,m->_22,m->_32,m->_42,
            m->_13,m->_23,m->_33,m->_43, m->_14,m->_24,m->_34,m->_44};
    return out;
}
inline D3DXMATRIX* D3DXMatrixIdentity(D3DXMATRIX* out) {
    *out = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixTranslation(D3DXMATRIX* out, float x, float y, float z) {
    *out = {1,0,0,0, 0,1,0,0, 0,0,1,0, x,y,z,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixScaling(D3DXMATRIX* out, float x, float y, float z) {
    *out = {x,0,0,0, 0,y,0,0, 0,0,z,0, 0,0,0,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixRotationX(D3DXMATRIX* out, float angle) {
    const float c = std::cos(angle), s = std::sin(angle);
    *out = {1,0,0,0, 0,c,s,0, 0,-s,c,0, 0,0,0,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixRotationY(D3DXMATRIX* out, float angle) {
    const float c = std::cos(angle), s = std::sin(angle);
    *out = {c,0,-s,0, 0,1,0,0, s,0,c,0, 0,0,0,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixRotationZ(D3DXMATRIX* out, float angle) {
    const float c = std::cos(angle), s = std::sin(angle);
    *out = {c,s,0,0, -s,c,0,0, 0,0,1,0, 0,0,0,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixRotationYawPitchRoll(D3DXMATRIX* out, float yaw, float pitch, float roll) {
    D3DXMATRIX x, y, z;
    D3DXMatrixRotationX(&x, pitch);
    D3DXMatrixRotationY(&y, yaw);
    D3DXMatrixRotationZ(&z, roll);
    *out = z * x * y;
    return out;
}

using D3DMATRIX = D3DXMATRIX;
struct D3DVIEWPORT9 {
    std::uint32_t X, Y, Width, Height;
    float MinZ, MaxZ;
};

inline D3DXMATRIX* D3DXMatrixLookAtLH(D3DXMATRIX* out, const D3DXVECTOR3* eye,
                                      const D3DXVECTOR3* target, const D3DXVECTOR3* up) {
    D3DXVECTOR3 z = *target - *eye, x, y;
    D3DXVec3Normalize(&z, &z);
    D3DXVec3Cross(&x, up, &z);
    D3DXVec3Normalize(&x, &x);
    D3DXVec3Cross(&y, &z, &x);
    *out = {x.x,y.x,z.x,0, x.y,y.y,z.y,0, x.z,y.z,z.z,0,
            -D3DXVec3Dot(&x,eye),-D3DXVec3Dot(&y,eye),-D3DXVec3Dot(&z,eye),1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixOrthoLH(D3DXMATRIX* out, float width, float height, float zn, float zf) {
    const float z = 1.f / (zf - zn);
    *out = {2.f/width,0,0,0, 0,2.f/height,0,0, 0,0,z,0, 0,0,-zn*z,1};
    return out;
}
inline D3DXMATRIX* D3DXMatrixPerspectiveFovLH(D3DXMATRIX* out, float fov, float aspect, float zn, float zf) {
    const float y = 1.f / std::tan(fov * 0.5f), z = zf / (zf - zn);
    *out = {y/aspect,0,0,0, 0,y,0,0, 0,0,z,1, 0,0,-zn*z,0};
    return out;
}
inline D3DXMATRIX* D3DXMatrixInverse(D3DXMATRIX* out, float* det, const D3DXMATRIX* src) {
    // All transforms in the object hierarchy are affine. Invert their 3x3
    // linear part directly, then undo the translation in that basis.
    const auto& m = *src;
    if (m._14 == 0 && m._24 == 0 && m._34 == 0 && m._44 == 1) {
        const D3DXVECTOR3 a{m._11, m._12, m._13}, b{m._21, m._22, m._23}, c{m._31, m._32, m._33};
        const D3DXVECTOR3 t{m._41, m._42, m._43};
        D3DXVECTOR3 x, y, z;
        D3DXVec3Cross(&x, &b, &c);
        const float d = D3DXVec3Dot(&a, &x);
        if (det) *det = d;
        if (!d) return nullptr;
        D3DXVec3Cross(&y, &c, &a);
        D3DXVec3Cross(&z, &a, &b);
        x /= d;
        y /= d;
        z /= d;
        *out = {x.x,y.x,z.x,0, x.y,y.y,z.y,0, x.z,y.z,z.z,0,
                -D3DXVec3Dot(&x,&t),-D3DXVec3Dot(&y,&t),-D3DXVec3Dot(&z,&t),1};
        return out;
    }
    // Projective transforms require the full inverse. Partial pivoting
    // handles entries including the zero at _44 in a perspective matrix.
    auto rows = std::bit_cast<Matrix::Math::Rows>(m);
    Matrix::Math::Rows inverse{};
    for (int i = 0; i < 4; ++i) inverse[i][i] = 1;
    float d = 1.f;
    for (int i = 0; i < 4; ++i) {
        int pivot = i;
        for (int j = i + 1; j < 4; ++j)
            if (std::abs(rows[j][i]) > std::abs(rows[pivot][i])) pivot = j;
        if (!rows[pivot][i]) {
            if (det) *det = 0;
            return nullptr;
        }
        if (pivot != i) {
            std::swap(rows[i], rows[pivot]);
            std::swap(inverse[i], inverse[pivot]);
            d = -d;
        }
        d *= rows[i][i];
        const float scale = 1.f / rows[i][i];
        for (int k = 0; k < 4; ++k) {
            rows[i][k] *= scale;
            inverse[i][k] *= scale;
        }
        for (int j = 0; j < 4; ++j) {
            if (i == j) continue;
            const float factor = rows[j][i];
            for (int k = 0; k < 4; ++k) {
                rows[j][k] -= factor * rows[i][k];
                inverse[j][k] -= factor * inverse[i][k];
            }
        }
    }
    if (det) *det = d;
    *out = std::bit_cast<D3DXMATRIX>(inverse);
    return out;
}

inline D3DXVECTOR3* D3DXVec3TransformNormal(D3DXVECTOR3* out, const D3DXVECTOR3* v, const D3DXMATRIX* m) {
    const auto r = Matrix::Math::transform({v->x, v->y, v->z, 0}, *m);
    *out = {r.x, r.y, r.z};
    return out;
}
inline D3DXVECTOR3* D3DXVec3TransformCoord(D3DXVECTOR3* out, const D3DXVECTOR3* v, const D3DXMATRIX* m) {
    const auto r = Matrix::Math::transform({v->x, v->y, v->z, 1}, *m);
    *out = D3DXVECTOR3{r.x, r.y, r.z} / r.w;
    return out;
}
inline D3DXVECTOR2* D3DXVec2TransformCoord(D3DXVECTOR2* out, const D3DXVECTOR2* v, const D3DXMATRIX* m) {
    const auto r = Matrix::Math::transform({v->x, v->y, 0, 1}, *m);
    *out = D3DXVECTOR2{r.x, r.y} / r.w;
    return out;
}
namespace Matrix::Math {
template<class V, class Transform>
inline V* transformArray(V* out, std::size_t outStride, const V* in, std::size_t inStride,
                         const D3DXMATRIX* m, std::size_t count, Transform transform) {
    auto* dst = reinterpret_cast<std::byte*>(out);
    auto* src = reinterpret_cast<const std::byte*>(in);
    // In-place transforms of interleaved vertices are common in the engine.
    for (std::size_t i = 0; i < count; ++i) {
        V v;
        std::memcpy(&v, src + i * inStride, sizeof v);
        transform(&v, &v, m);
        std::memcpy(dst + i * outStride, &v, sizeof v);
    }
    return out;
}
} // namespace Matrix::Math

inline D3DXVECTOR2* D3DXVec2TransformCoordArray(D3DXVECTOR2* out, std::size_t outStride, const D3DXVECTOR2* in,
                                               std::size_t inStride, const D3DXMATRIX* m, std::size_t count) {
    return Matrix::Math::transformArray(out, outStride, in, inStride, m, count, D3DXVec2TransformCoord);
}
inline D3DXVECTOR3* D3DXVec3TransformCoordArray(D3DXVECTOR3* out, std::size_t outStride, const D3DXVECTOR3* in,
                                               std::size_t inStride, const D3DXMATRIX* m, std::size_t count) {
    return Matrix::Math::transformArray(out, outStride, in, inStride, m, count, D3DXVec3TransformCoord);
}
inline D3DXVECTOR3* D3DXVec3Project(D3DXVECTOR3* out, const D3DXVECTOR3* v, const D3DVIEWPORT9* viewport,
                                   const D3DXMATRIX* projection, const D3DXMATRIX* view, const D3DXMATRIX* world) {
    D3DXMATRIX m;
    D3DXMatrixIdentity(&m);
    if (world) m = *world;
    if (view) m *= *view;
    if (projection) m *= *projection;
    D3DXVec3TransformCoord(out, v, &m);
    if (viewport) {
        out->x = viewport->X + (1.f + out->x) * viewport->Width * 0.5f;
        out->y = viewport->Y + (1.f - out->y) * viewport->Height * 0.5f;
        out->z = viewport->MinZ + out->z * (viewport->MaxZ - viewport->MinZ);
    }
    return out;
}
inline float D3DXPlaneDotCoord(const D3DXPLANE* p, const D3DXVECTOR3* v) {
    return p->a*v->x + p->b*v->y + p->c*v->z + p->d;
}
inline D3DXPLANE* D3DXPlaneFromPointNormal(D3DXPLANE* out, const D3DXVECTOR3* p, const D3DXVECTOR3* n) {
    *out = {n->x, n->y, n->z, -D3DXVec3Dot(p, n)};
    return out;
}
inline D3DXPLANE* D3DXPlaneFromPoints(D3DXPLANE* out, const D3DXVECTOR3* a, const D3DXVECTOR3* b, const D3DXVECTOR3* c) {
    const auto ab = *b - *a, ac = *c - *a;
    D3DXVECTOR3 n;
    D3DXVec3Cross(&n, &ab, &ac);
    D3DXVec3Normalize(&n, &n);
    return D3DXPlaneFromPointNormal(out, a, &n);
}
inline D3DXPLANE* D3DXPlaneNormalize(D3DXPLANE* out, const D3DXPLANE* p) {
    const D3DXVECTOR3 n{p->a, p->b, p->c};
    const float len = D3DXVec3Length(&n);
    *out = len ? D3DXPLANE{p->a/len, p->b/len, p->c/len, p->d/len} : D3DXPLANE{};
    return out;
}
inline D3DXPLANE* D3DXPlaneTransform(D3DXPLANE* out, const D3DXPLANE* p, const D3DXMATRIX* inverseTranspose) {
    const auto r = Matrix::Math::transform({p->a, p->b, p->c, p->d}, *inverseTranspose);
    *out = {r.x, r.y, r.z, r.w};
    return out;
}
inline D3DXVECTOR3* D3DXPlaneIntersectLine(D3DXVECTOR3* out, const D3DXPLANE* p, const D3DXVECTOR3* a,
                                          const D3DXVECTOR3* b) {
    const auto dir = *b - *a;
    const float denominator = p->a*dir.x + p->b*dir.y + p->c*dir.z;
    if (!denominator) return nullptr;
    *out = *a - dir * (D3DXPlaneDotCoord(p, a) / denominator);
    return out;
}

inline bool D3DXBoxBoundProbe(const D3DXVECTOR3* low, const D3DXVECTOR3* high, const D3DXVECTOR3* origin,
                              const D3DXVECTOR3* direction) {
    float begin = 0.f, end = std::numeric_limits<float>::infinity();
    const auto intersects = [&](float lo, float hi, float point, float delta) {
        if (!delta) return lo <= point && point <= hi;
        float a = (lo - point)/delta, b = (hi - point)/delta;
        if (a > b) std::swap(a, b);
        begin = std::max(begin, a);
        end = std::min(end, b);
        return begin <= end;
    };
    return intersects(low->x, high->x, origin->x, direction->x)
        && intersects(low->y, high->y, origin->y, direction->y)
        && intersects(low->z, high->z, origin->z, direction->z);
}

inline D3DXQUATERNION* D3DXQuaternionMultiply(D3DXQUATERNION* out, const D3DXQUATERNION* a, const D3DXQUATERNION* b) {
    // Rotation a followed by b corresponds to the Hamilton product b*a.
    *out = {
        b->w*a->x + b->x*a->w + b->y*a->z - b->z*a->y,
        b->w*a->y - b->x*a->z + b->y*a->w + b->z*a->x,
        b->w*a->z + b->x*a->y - b->y*a->x + b->z*a->w,
        b->w*a->w - b->x*a->x - b->y*a->y - b->z*a->z
    };
    return out;
}
inline D3DXMATRIX* D3DXMatrixAffineTransformation(D3DXMATRIX* out, float scale, const D3DXVECTOR3* center,
                                                 const D3DXQUATERNION* rotation, const D3DXVECTOR3* translation) {
    D3DXMatrixScaling(out, scale, scale, scale);
    if (rotation) {
        const auto [x,y,z,w] = *rotation;
        const D3DXMATRIX r{
            1-2*(y*y+z*z), 2*(x*y+z*w), 2*(x*z-y*w), 0,
            2*(x*y-z*w), 1-2*(x*x+z*z), 2*(y*z+x*w), 0,
            2*(x*z+y*w), 2*(y*z-x*w), 1-2*(x*x+y*y), 0,
            0,0,0,1
        };
        *out *= r;
        if (center) {
            D3DXVECTOR3 offset;
            D3DXVec3TransformNormal(&offset, center, &r);
            out->_41 = center->x - offset.x;
            out->_42 = center->y - offset.y;
            out->_43 = center->z - offset.z;
        }
    }
    if (translation) {
        out->_41 += translation->x;
        out->_42 += translation->y;
        out->_43 += translation->z;
    }
    return out;
}
