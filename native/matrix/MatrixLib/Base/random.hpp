#pragma once
#include <cstdint>

namespace MatrixRandom {
// Explicit MSVC CRT integer sequence, independent of libc and the embedding
// host's random state. This is the game's legacy generator, not a security API.
class Generator {
    std::uint32_t state_;
public:
    static constexpr int maximum = 32767;
    explicit constexpr Generator(std::uint32_t seed = 1) noexcept : state_(seed) {}
    void seed(std::uint32_t seed) noexcept { state_ = seed; }
    int next() noexcept;
};
// The map owns a separate Park-Miller sequence. Its seed is one draw from
// the game stream. Further effects and rendering draws do not advance it.
class MapGenerator {
    std::int32_t state_;
public:
    explicit MapGenerator(int seed) noexcept;
    int next() noexcept;
    int between(int first, int last) noexcept;
    double unit() noexcept;
};

// The game-facing stream belongs to this library and is used on the game thread.
void seed(unsigned int val);
int Rnd();
double RndFloat();
int Rnd(int zmin, int zmax);
double RndFloat(double zmin, double zmax);
}

double RND(double from, double to);
float FRND(double x);
float FSRND(double x);
int IRND(int n);
