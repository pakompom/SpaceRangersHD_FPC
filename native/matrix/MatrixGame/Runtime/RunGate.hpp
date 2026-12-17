#pragma once
#include <atomic>
#include <utility>

namespace Matrix::Runtime {
// The legacy host interprets +100 as an error. Keep exceptions and reentrant
// calls inside the library; cleanup belongs only to the run that acquired it.
class RunGate {
    std::atomic_flag active_ = ATOMIC_FLAG_INIT;
public:
    template<class Run, class Cleanup>
    int invoke(Run&& run, Cleanup&& cleanup) noexcept {
        if (active_.test_and_set(std::memory_order_acquire)) return 100;
        int result = 100;
        try { result = std::forward<Run>(run)(); } catch (...) {}
        try { std::forward<Cleanup>(cleanup)(); }
        catch (...) { if (result < 100) result += 100; }
        active_.clear(std::memory_order_release);
        return result;
    }
};
}
