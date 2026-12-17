// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include <MatrixPlatform/Input.hpp>
struct MatrixError;
struct MatrixLaunch;

namespace Matrix::Host {
inline constexpr int MinWidth = 1024, MinHeight = 600;
bool validateLaunch(const MatrixLaunch* launch, MatrixError* error) noexcept;
bool supportsCursor() noexcept;
bool setCursor(const Matrix::Input::CursorSheet* sheet, int frame) noexcept;
void screenshot() noexcept;
}
