#include "MatrixMath.hpp"
#include "Test.hpp"

namespace {
bool near(float a, float b) { return std::abs(a - b) < 1e-5f; }

void checkIdentity(D3DXMATRIX m) {
    auto rows = std::bit_cast<Matrix::Math::Rows>(m);
    for (int i = 0; i != 4; ++i)
        for (int j = 0; j != 4; ++j)
            CHECK(near(rows[i][j], i == j ? 1.f : 0.f));
}
}

int main() {
    // Match the camera's left-handed projection, including the Y flip,
    // viewport origin and depth range at the near and far planes.
    D3DXMATRIX view, projection, inverse;
    D3DXVECTOR3 eye{10, 10, 10}, target{10, 10, 11}, up{0, 1, 0};
    D3DXMatrixLookAtLH(&view, &eye, &target, &up);
    D3DXMatrixPerspectiveFovLH(&projection, D3DX_PI / 2, 2, 1, 100);
    D3DVIEWPORT9 vp{20, 50, 640, 320, .1f, .9f};
    D3DXVECTOR3 point{8, 11, 11};
    D3DXVec3Project(&point, &point, &vp, &projection, &view, nullptr);
    CHECK(near(point.x, 20) && near(point.y, 50) && near(point.z, .1f));
    point = {10, 10, 110};
    D3DXVec3Project(&point, &point, &vp, &projection, &view, nullptr);
    CHECK(near(point.x, 340) && near(point.y, 210) && near(point.z, .9f));
    CHECK(D3DXMatrixInverse(&inverse, nullptr, &projection));
    checkIdentity(projection * inverse);

    D3DXMATRIX scale, rotate, translate;
    D3DXMatrixScaling(&scale, 2, 3, 4);
    D3DXMatrixRotationYawPitchRoll(&rotate, .1f, .25f, -.3f);
    D3DXMatrixTranslation(&translate, 2, 4, 6);
    auto transform = scale * rotate * translate;
    inverse = transform;
    float determinant = 0;
    CHECK(D3DXMatrixInverse(&inverse, &determinant, &inverse));
    CHECK(near(determinant, 24));
    checkIdentity(transform * inverse);
    checkIdentity(inverse * transform);
    const D3DXMATRIX singular{};
    CHECK(!D3DXMatrixInverse(&inverse, &determinant, &singular) && !determinant);

    struct Vertex { D3DXVECTOR3 pos; int tag; };
    Vertex vertices[] = {{{1,0,0}, 7}, {{0,1,0}, 11}};
    D3DXMatrixRotationZ(&rotate, D3DX_PI / 2);
    transform = rotate * translate;
    D3DXVec3TransformCoordArray(&vertices[0].pos, sizeof(Vertex), &vertices[0].pos, sizeof(Vertex), &transform, 2);
    CHECK(vertices[0].tag == 7 && near(vertices[0].pos.y, 5));
    CHECK(vertices[1].tag == 11 && near(vertices[1].pos.x, 1));

    D3DXVECTOR3 zero{}, x{1,0,0}, y{0,1,0}, z{0,0,1};
    D3DXPLANE plane;
    D3DXPlaneFromPoints(&plane, &zero, &x, &y);
    CHECK(near(D3DXPlaneDotCoord(&plane, &z), 1));
    CHECK(!D3DXPlaneIntersectLine(&point, &plane, &x, &y));
    CHECK(D3DXPlaneIntersectLine(&point, &plane, &z, &x));
    CHECK(point == x);
    D3DXVec3Normalize(&point, &zero);
    CHECK(point == zero);
    D3DXVECTOR3 high{1,1,1}, outside{2,0,0};
    CHECK(!D3DXBoxBoundProbe(&zero, &high, &outside, &z));
    CHECK(!D3DXBoxBoundProbe(&zero, &high, &outside, &x));
    x = -x;
    CHECK(D3DXBoxBoundProbe(&zero, &high, &outside, &x));
}
