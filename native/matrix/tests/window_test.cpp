#include "Test.hpp"
#include <MatrixWindow/Window.hpp>
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <thread>

using namespace Matrix::Windowing;
using K = Matrix::Input::Key;
SDL_Event key(Window& w, bool down, SDL_Scancode scan, SDL_Keycode symbol, bool repeat = false) {
    SDL_Event e{}; e.type = down ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
    e.key.windowID = w.id(); e.key.scancode = scan; e.key.key = symbol; e.key.repeat = repeat;
    return e;
}
int main(int, char**) {
    CHECK(SDL_InitSubSystem(SDL_INIT_VIDEO)); // simulate a host that already uses SDL
    const auto initial = SDL_WasInit(0);
    for (int iteration = 0; iteration < 2; ++iteration) {
        Window first(Options{"Matrix window test", 320, 240, true});
        Window second(Options{"Other host window", 320, 240, true});
        const auto size = first.metrics();
        CHECK(size.width == 320 && size.height == 240 && size.pixelWidth > 0);
        CHECK(size.scaleX() > 0 && size.scaleY() > 0);
        const auto native = first.nativeHandle();
#ifdef __APPLE__
        CHECK(native.kind == NativeKind::Cocoa && native.window);
#endif
        first.setTitle("Матрица 🤖");
        CHECK(std::string(SDL_GetWindowTitle(first.sdlWindow())) == "Матрица 🤖");
        first.setSize(400, 300); CHECK(SDL_SyncWindow(first.sdlWindow()));
        CHECK(first.metrics().width == 400 && first.metrics().height == 300);
        auto event = key(first, true, SDL_SCANCODE_A, SDLK_Q); // logical Latin layout
        CHECK(!second.translate(event));
        CHECK(std::get<KeyEvent>(*first.translate(event)).key == K::Q);
        event = key(first, false, SDL_SCANCODE_A, SDLK_A); // layout changed while held
        CHECK(std::get<KeyEvent>(*first.translate(event)).key == K::Q && !first.input().pressed(K::Q));
        first.translate(key(first, true, SDL_SCANCODE_W, 0x0446)); // Cyrillic: control-position fallback
        CHECK(first.input().pressed(K::W));
        first.translate(key(first, true, SDL_SCANCODE_LSHIFT, SDLK_LSHIFT));
        first.translate(key(first, true, SDL_SCANCODE_RSHIFT, SDLK_RSHIFT));
        first.translate(key(first, false, SDL_SCANCODE_LSHIFT, SDLK_LSHIFT));
        CHECK(first.input().pressed(K::Shift));
        first.translate(key(first, true, SDL_SCANCODE_RETURN, SDLK_RETURN));
        first.translate(key(first, true, SDL_SCANCODE_RETURN, SDLK_RETURN, true));
        first.translate(key(first, true, SDL_SCANCODE_KP_ENTER, SDLK_KP_ENTER));
        CHECK(!first.translate(key(first, false, SDL_SCANCODE_RETURN, SDLK_RETURN)));
        CHECK(first.input().pressed(K::Enter));
        first.translate(key(first, false, SDL_SCANCODE_KP_ENTER, SDLK_KP_ENTER));
        CHECK(!first.input().pressed(K::Enter));
        event = {}; event.type = SDL_EVENT_TEXT_INPUT; event.text.windowID = first.id(); event.text.text = "Привет 🤖";
        CHECK(std::get<TextEvent>(*first.translate(event)).utf8 == "Привет 🤖");
        event = {}; event.type = SDL_EVENT_MOUSE_BUTTON_DOWN; event.button.windowID = first.id();
        event.button.button = SDL_BUTTON_LEFT; event.button.clicks = 2;
        CHECK(std::get<ButtonEvent>(*first.translate(event)).clicks == 2 && first.input().pressed(K::MouseLeft));
        event = {}; event.type = SDL_EVENT_MOUSE_WHEEL; event.wheel.windowID = first.id();
        event.wheel.y = .25f; event.wheel.direction = SDL_MOUSEWHEEL_FLIPPED;
        CHECK(std::get<WheelEvent>(*first.translate(event)).y == -.25f);
        event = {}; event.type = SDL_EVENT_WINDOW_FOCUS_LOST; event.window.windowID = first.id();
        CHECK(!std::get<FocusEvent>(*first.translate(event)).focused);
        CHECK(!first.input().pressed(K::W) && !first.input().pressed(K::Shift) && !first.input().pressed(K::MouseLeft));
        // A library must not claim a process-wide quit on behalf of its host.
        event = {}; event.type = SDL_EVENT_QUIT; CHECK(!first.translate(event));
        bool rejected = false;
        std::thread worker([&] { try { first.metrics(); } catch (const std::logic_error&) { rejected = true; } });
        worker.join(); CHECK(rejected);
        auto* hostWindow = first.sdlWindow();
        CHECK(!SDL_TextInputActive(hostWindow));
        {
            Window borrowed(hostWindow); borrowed.textInput(true);
            CHECK(SDL_TextInputActive(hostWindow));
        }
        CHECK(SDL_GetWindowFromID(first.id()) == hostWindow && !SDL_TextInputActive(hostWindow));
        CHECK(SDL_StartTextInput(hostWindow));
        { Window borrowed(hostWindow); borrowed.textInput(false); }
        CHECK(SDL_TextInputActive(hostWindow));
        CHECK(SDL_StopTextInput(hostWindow));
        event = {}; event.type = SDL_EVENT_WINDOW_CLOSE_REQUESTED; event.window.windowID = first.id();
        CHECK(std::holds_alternative<CloseEvent>(*first.translate(event)));
        CHECK(SDL_GetWindowFromID(first.id()) == hostWindow); // close is a request, ownership decides destruction
    }
    CHECK(SDL_WasInit(0) == initial);
    SDL_QuitSubSystem(SDL_INIT_VIDEO);
    CHECK(SDL_WasInit(SDL_INIT_VIDEO) == 0);
}
