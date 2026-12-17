#include "Test.hpp"
#include "random.hpp"
#include <array>
#include <cstdlib>
#include <limits>

int main() {
    // Published MSVC rand sequence for seed 1. No native CRT is used as an oracle.
    constexpr std::array expected{41, 18467, 6334, 26500, 19169, 15724, 11478, 29358, 26962, 24464};
    MatrixRandom::Generator independent(1);
    MatrixRandom::seed(1);
    for (const int value : expected) {
        CHECK(independent.next() == value);
        CHECK(MatrixRandom::Rnd() == value);
    }
    MatrixRandom::seed(1);
    MatrixRandom::MapGenerator map(MatrixRandom::Rnd()); // seed 41, first draw consumed at construction
    CHECK(map.next() == 844066973);
    for (int i = 0; i < 13; ++i) FSRND(.2f); // unrelated effects on the CRT stream
    CHECK(map.next() == 2104143582);
    CHECK(map.unit() == 1727984331.0 * 0x1p-31);
    CHECK(map.between(5, -2) == -2 + 1811309542 % 8);
    CHECK(map.next() == 2098792975);
    MatrixRandom::MapGenerator zero(0);
    CHECK(zero.next() == 2147483646);

    MatrixRandom::seed(1);
    CHECK(FRND(.3f) == float(double(expected[0]) * (1.0 / 32767) * .3f));
    CHECK(FSRND(.2f) == float(double(expected[1]) * (1.0 / 32767) * .4f) - .2f);
    CHECK(RND(.25, .75) == .25 + double(expected[2]) * (1.0 / 32767) * .5);
    CHECK(IRND(3) == 2);
    CHECK(IRND(5) == 3); // truncating the upper bound to 4 would select 2
    CHECK(MatrixRandom::Rnd() == expected[5]);

    // An embedded game must neither reseed nor consume its host's libc stream.
    std::srand(1729);
    const int hostNext = std::rand();
    std::srand(1729);
    MatrixRandom::seed(51);
    for (int i = 0; i < 100; ++i) MatrixRandom::Rnd();
    CHECK(std::rand() == hostNext);
    MatrixRandom::seed(1);
    for (const int value : expected) { std::rand(); CHECK(MatrixRandom::Rnd() == value); }
    MatrixRandom::seed(1);
    bool upperHalf = false;
    for (int i = 0; i < 1000; ++i) {
        const double value = MatrixRandom::RndFloat();
        CHECK(value >= 0 && value <= 1);
        upperHalf |= value > .5;
    }
    CHECK(upperHalf); // A 31-bit divisor collapsed MSVC values toward zero.
    MatrixRandom::seed(1);
    CHECK(MatrixRandom::RndFloat(.25, .75) > .25);
    for (int i = 0; i < 1000; ++i) {
        const auto reversed = MatrixRandom::Rnd(8, -3);
        CHECK(reversed >= -3 && reversed <= 8);
        const auto extreme = MatrixRandom::Rnd(std::numeric_limits<int>::min(), std::numeric_limits<int>::max());
        CHECK(extreme >= std::numeric_limits<int>::min());
        const auto index = IRND(17);
        CHECK(index >= 0 && index < 17);
        CHECK(IRND(1) == 0 && IRND(0) == 0);
        const auto scale = FSRND(std::numeric_limits<int>::max());
        CHECK(scale >= -float(std::numeric_limits<int>::max()) && scale <= float(std::numeric_limits<int>::max()));
    }
    MatrixRandom::seed(1);
    const double value = RND(0, 1);
    CHECK(value == double(expected.front()) * (1.0 / 32767));
}
