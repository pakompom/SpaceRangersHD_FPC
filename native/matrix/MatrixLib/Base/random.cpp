#include "random.hpp"
#include <algorithm>
#include <cmath>

namespace MatrixRandom {
namespace { Generator game; }
int Generator::next() noexcept {
    // The 32-bit recurrence and output bits used by the original Windows CRT.
    // See the Microsoft UCRT stdlib/rand.cpp implementation.
    state_ = state_ * 214013u + 2531011u;
    return static_cast<int>((state_ >> 16) & maximum);
}
MapGenerator::MapGenerator(int seed) noexcept : state_(seed) {
    // The original map constructor consumed one Rnd(0, 1) before first use.
    next();
}

int MapGenerator::next() noexcept {
    state_ = 16807 * (state_ % 127773) - 2836 * (state_ / 127773);
    if (state_ <= 0)
        state_ += 2147483647;
    return state_ - 1;
}

int MapGenerator::between(int first, int last) noexcept {
    const std::int64_t low = std::min(first, last), high = std::max(first, last);
    return static_cast<int>(low + next() % (high - low + 1));
}

double MapGenerator::unit() noexcept {
    // The shipped game scales the 31-bit map result by 2^-31.
    return double(next()) * 0x1p-31;
}

void seed(unsigned int value) { game.seed(value); }
int Rnd() { return game.next(); }
double RndFloat() { return double(Rnd()) / Generator::maximum; }
int Rnd(int first, int last) {
    const std::int64_t low = std::min(first, last), high = std::max(first, last);
    return static_cast<int>(low + Rnd() % (high - low + 1));
}
double RndFloat(double first, double last) { return first + RndFloat() * (last - first); }
}

double RND(double from, double to) {
    // Preserve the original macro's fractional ranges and one draw per call.
    return double(MatrixRandom::Rnd()) * (1.0 / MatrixRandom::Generator::maximum) * std::abs(to - from) + from;
}

float FRND(double x) { return static_cast<float>(RND(0, x)); }
float FSRND(double x) { return FRND(2.0 * x) - static_cast<float>(x); }

int IRND(int n) {
    // The original rounded a continuous interval ending just below n - 0.5.
    return static_cast<int>(std::nearbyint(RND(0, n > 0 ? double(n) - 0.55 : 0.0)));
}
