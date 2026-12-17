#pragma once
#include <chrono>
#include <optional>

namespace Matrix::Runtime {
class FrameClock {
public:
    using Clock = std::chrono::steady_clock;
    using Time = Clock::time_point;
    int step(Time now, bool active, bool fast = false) noexcept {
        using namespace std::chrono;
        const auto previous = previous_;
        previous_ = now;
        const bool resume = active && !active_;
        active_ = active;
        if (!previous || !active || resume || now < *previous) { remainder_ = {}; return 0; }
        const int rate = fast ? 4 : 1;
        const auto elapsed = now - *previous;
        if (elapsed >= milliseconds(100) / rate) { remainder_ = {}; return 100; }
        const auto total = elapsed * rate + remainder_;
        const auto whole = duration_cast<milliseconds>(total);
        remainder_ = total - whole;
        return static_cast<int>(whole.count());
    }
private:
    std::optional<Time> previous_;
    Clock::duration remainder_{};
    bool active_ = false;
};
}
