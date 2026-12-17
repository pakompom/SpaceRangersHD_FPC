#include "Test.hpp"
#include <MatrixWindow/Window.hpp>
#include <MatrixPlatform/SharedLibrary.hpp>
#include <MatrixPlatform/Export.hpp>
#include <MatrixPlatform/File.hpp>
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

int main(int argc, char** argv) {
    CHECK(argc == 2);
    Matrix::Windowing::Window host(Matrix::Windowing::Options{"Library host", 320, 240, true});
    auto* window = host.sdlWindow();
    CHECK(SDL_StartTextInput(window));
    const auto sentinelType = SDL_RegisterEvents(1);
    CHECK(sentinelType != 0);
    SDL_Event sentinel{}; sentinel.type = sentinelType; sentinel.user.code = 42;
    CHECK(SDL_PushEvent(&sentinel));
    for (int iteration = 0; iteration < 2; ++iteration) {
        {
            Matrix::IO::SharedLibrary library(Matrix::IO::pathFromUtf8(argv[1]));
            using Entry = int (MATRIX_ENTRY*)(SDL_Window*);
            auto exercise = library.function<Entry>("MatrixExerciseHostWindow");
            CHECK(exercise(nullptr) == 1); // exceptions stay inside the module
            CHECK(exercise(window) == 0);
        }
        CHECK(SDL_GetWindowFromID(host.id()) == window);
        CHECK(SDL_TextInputActive(window));
        CHECK(SDL_WasInit(SDL_INIT_VIDEO));
        CHECK(SDL_HasEvent(sentinelType)); // module did not drain the host's queue
    }
    CHECK(SDL_PeepEvents(&sentinel, 1, SDL_GETEVENT, sentinelType, sentinelType) == 1 && sentinel.user.code == 42);
    host.setSize(360, 240); CHECK(SDL_SyncWindow(window));
    CHECK(host.metrics().width == 360);
}
