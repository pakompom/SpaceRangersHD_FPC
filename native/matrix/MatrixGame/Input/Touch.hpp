// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include <MatrixPlatform/Input.hpp>
#include "BaseDef.hpp"
#include "MatrixMath.hpp"

class CMatrixMapStatic;
enum EKeyAction : int;

namespace Input {
using Matrix::Input::Event;

class TouchControls {
    using Point = Base::CPoint;
    enum Role { Free, Consumed, Hud, Minimap, World, Pan, Marquee, Place, Camera, Drive, Aim };
    struct Finger {
        Role role = Free;
        std::int64_t device = 0, id = 0;
        Point start{0, 0}, pos{0, 0};
        std::uint32_t down = 0, age = 0;
        bool moved = false;
    } fingers[2];
    float dp = 1, groundZ = 0, turn = 0, throttle = 0;
    float zoom = 1, yaw = 0, pitch = 0;
    D3DXVECTOR2 glide{};
    std::uint32_t lastDrag = 0;
    bool pilot = false, doubleTap = false;
    Point lastTap{0, 0};
    std::uint32_t lastTime = 0;
    CMatrixMapStatic* lock = nullptr; // identity only, matched against the visible list each tick

    void begin(Finger& finger, Finger& other);
    void syncMode();
    void transform();
    void pan(Point from, Point to, std::uint32_t time);
    void steer(Finger& finger);
    void aim(const Finger& finger);
    void tap(Point p, std::uint32_t time);
    void release(Finger& finger, Finger& other, std::uint32_t time);

public:
    explicit TouchControls(float scale);
    bool active;
    float scale() const noexcept { return dp; }
    void contact(const Event& event);
    void update(int elapsedMs);
    void reset();
    bool back();
    bool inspecting() const noexcept;
    float strength(EKeyAction action) const noexcept;
    void draw() const;
};
}
