// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include <MatrixPlatform/Input.hpp>
#include <SDL.h>
#include <memory>
#include <vector>

struct MatrixViewport;

namespace Matrix::SDL2 {
bool translate(const SDL_Event& event, const MatrixViewport& view, int logicalWidth, int logicalHeight,
               Matrix::Input::Event& out);

class Cursors {
    using Cursor = std::unique_ptr<SDL_Cursor, decltype(&SDL_FreeCursor)>;
    std::vector<Cursor> frames_;
    SDL_Cursor* original_{};
    int frame_ = -1;

public:
    ~Cursors();
    int set(const Matrix::Input::CursorSheet* sheet, int frame);
    bool reapply() const noexcept;
};
} // namespace Matrix::SDL2
