#include "Test.hpp"
#include "Form.hpp"
#include "CException.hpp"
#include "RunGate.hpp"
#include "FrameClock.hpp"
#include <stdexcept>

struct Form final : CForm {
    int enters = 0, leaves = 0;
    bool failEnter = false, failLeave = false;
    void Enter() override { ++enters; if (failEnter) throw std::runtime_error("enter"); }
    void Leave() override { ++leaves; if (failLeave) throw std::runtime_error("leave"); }
    void Draw() override {}
    void Takt(int) override {}
    void MouseMove(int, int) override {}
    void MouseKey(ButtonStatus, int, int, int) override {}
    void Keyboard(bool, uint8_t) override {}
    void SystemEvent(ESysEvent) override {}
};
int main() {
    CForm::StaticInit();
    {
        Form first, second;
        FormChange(&first); FormChange(&first); CHECK(first.enters == 1);
        FormChange(&second); CHECK(first.leaves == 1 && second.enters == 1);
        second.failLeave = true;
        rejects<std::runtime_error>([&] { FormChange(&first); });
        CHECK(g_FormCur == nullptr);
        first.failEnter = true;
        rejects<std::runtime_error>([&] { FormChange(&first); });
        CHECK(g_FormCur == nullptr && first.leaves == 2);
        first.failEnter = false; FormChange(&first);
        rejects<Base::CException>([] { CForm::StaticInit(); });
    }
    CHECK(!g_FormCur && !g_FormFirst && !g_FormLast);
    CForm::StaticInit();

    Matrix::Runtime::RunGate gate;
    int cleanup = 0;
    CHECK(gate.invoke([] { return 3; }, [&] { ++cleanup; }) == 3);
    CHECK(gate.invoke([]() -> int { throw 7; }, [&] { ++cleanup; }) == 100);
    CHECK(gate.invoke([] { return 3; }, [] { throw 8; }) == 103);
    CHECK(cleanup == 2);
    CHECK(gate.invoke([&] {
        CHECK(gate.invoke([] { return 3; }, [&] { ++cleanup; }) == 100);
        return 4;
    }, [&] { ++cleanup; }) == 4);
    CHECK(cleanup == 3);
    CHECK(gate.invoke([] { return 0; }, [] {}) == 0);

    using namespace std::chrono;
    Matrix::Runtime::FrameClock clock;
    auto now = Matrix::Runtime::FrameClock::Time{};
    CHECK(clock.step(now, true) == 0);
    CHECK(clock.step(now += microseconds(16667), true) == 16);
    CHECK(clock.step(now += microseconds(16667), true) == 17);
    CHECK(clock.step(now += microseconds(16666), true) == 17);
    CHECK(clock.step(now += seconds(10), false) == 0);
    CHECK(clock.step(now += seconds(10), true) == 0); // resume discards paused time
    CHECK(clock.step(now += milliseconds(10), true, true) == 40);
    CHECK(clock.step(now += seconds(1), true) == 100); // original maximum simulation step
}
