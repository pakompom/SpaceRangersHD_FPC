#include <MatrixWindow/Window.hpp>
#include <MatrixPlatform/Export.hpp>
#include <SDL3/SDL.h>

// Test-only ABI: no game entry point or simulated renderer is exported here.
extern "C" MATRIX_EXPORT int MATRIX_ENTRY MatrixExerciseHostWindow(SDL_Window* host) noexcept {
    try {
        Matrix::Windowing::Window window(host);
        window.textInput(!SDL_TextInputActive(host));
        SDL_Event event{}; event.type = SDL_EVENT_KEY_DOWN;
        event.key.windowID = window.id(); event.key.scancode = SDL_SCANCODE_W; event.key.key = SDLK_W;
        auto translated = window.translate(event);
        return translated && window.input().pressed(Matrix::Input::W) ? 0 : 2;
    } catch (...) { return 1; }
}
