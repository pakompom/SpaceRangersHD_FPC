#pragma once
#include "SoundCatalog.hpp"

namespace Matrix::Audio {
struct Position { float x = 0, y = 0, z = 0; };
struct Listener { Position center; Position right{1, 0, 0}; };
struct Levels { float volume = 0, pan = 0; };
inline constexpr float soundCellSize = 40;
// Original linear attenuation: full volume through 200 world units, with
// config-defined endpoints for both gain and stereo pan.
Levels spatialLevels(const Listener& listener, Position sound, const SoundDefinition& definition) noexcept;
bool finite(Position position) noexcept;
std::uint32_t soundPositionKey(Position position) noexcept;
Position soundCellPosition(std::uint32_t key) noexcept;
}
