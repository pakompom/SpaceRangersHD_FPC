#include "Test.hpp"
#include "FormEvents.hpp"
#include "KeyState.hpp"

struct Form final : CForm {
    int x = 0, y = 0, wheel = 0, clicks = 0, lastKey = 0;
    ButtonStatus status = B_UP;
    bool active = false;
    void Enter() override {}
    void Leave() override {}
    void Draw() override {}
    void Takt(int) override {}
    void MouseMove(int nx, int ny) override { x = nx; y = ny; }
    void MouseKey(ButtonStatus state, int key, int nx, int ny) override {
        x = nx; y = ny; status = state;
        if (state == B_WHEEL) wheel += key; else ++clicks;
    }
    void Keyboard(bool, uint8_t key) override { lastKey = key; }
    void SystemEvent(ESysEvent event) override { active = event == SYSEV_ACTIVATED; }
};
int main() {
    using namespace Matrix::Windowing;
    using K = Matrix::Input::Key;
    Form form; Matrix::Runtime::FormEvents events;
    Metrics retina{320, 240, 640, 480};
    CHECK(events.dispatch(form, MotionEvent{11.5f, -4, 0, 0}, retina));
    CHECK(form.x == 23 && form.y == -8);
    CHECK(events.dispatch(form, ButtonEvent{K::MouseLeft, true, 2, 12, 7}, retina));
    CHECK(form.status == B_DOUBLE && form.x == 24 && form.y == 14 && Input::isVKeyPressed(K::MouseLeft));
    events.dispatch(form, KeyEvent{K::LeftControl, true, false}, retina);
    CHECK(form.lastKey == K::LeftControl && Input::isVKeyPressed(K::Control));
    for (int i = 0; i < 3; ++i) events.dispatch(form, WheelEvent{0, .25f, 12, 7}, retina);
    CHECK(form.wheel == 0);
    events.dispatch(form, WheelEvent{0, .25f, 12, 7}, retina);
    CHECK(form.wheel == 1 && form.x == 24 && form.y == 14);
    events.dispatch(form, FocusEvent{false}, retina);
    CHECK(!Input::isVKeyPressed(K::Control) && !Input::isVKeyPressed(K::MouseLeft));
    events.dispatch(form, FocusEvent{true}, retina); CHECK(form.active);
    CHECK(!events.dispatch(form, TextEvent{"Привет"}, retina));
    CHECK(!events.dispatch(form, CloseEvent{}, retina)); // ownership remains with the host
}
