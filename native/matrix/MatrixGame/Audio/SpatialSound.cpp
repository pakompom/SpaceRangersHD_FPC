// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version; see LICENSE.
#include "SpatialSound.hpp"
#include <algorithm>
#include <cmath>

namespace Matrix::Audio {
bool finite(Position p) noexcept { return std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z); }
Levels spatialLevels(const Listener& listener, Position sound, const SoundDefinition& definition) noexcept {
    if (!finite(sound) || !finite(listener.center) || !finite(listener.right) ||
        !std::isfinite(definition.attenuation) || definition.attenuation < 0) return {};
    const Position direction{sound.x - listener.center.x, sound.y - listener.center.y, sound.z - listener.center.z};
    const float distance = std::sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z);
    if (!std::isfinite(distance)) return {};
    const float inverse = distance != 0 ? 1.0f / distance : 0;
    const float dot = std::clamp((listener.right.x * direction.x + listener.right.y * direction.y + listener.right.z * direction.z) * inverse, -1.0f, 1.0f);
    const float attenuation = std::max(0.0f, distance - 200) * definition.attenuation;
    const float gain = std::max(0.0f, 1 - attenuation);
    return {gain * (definition.volume1 - definition.volume0) + definition.volume0,
            ((dot + 1) / 2) * (definition.pan1 - definition.pan0) + definition.pan0};
}
std::uint32_t soundPositionKey(Position p) noexcept {
    if (!finite(p)) return 0;
    // Clamp before conversion, avoiding float-to-int overflow for bad positions.
    int x = static_cast<int>(std::round(std::clamp(p.x / soundCellSize, -4095.0f, 4095.0f)));
    int y = static_cast<int>(std::round(std::clamp(p.y / soundCellSize, -4095.0f, 4095.0f)));
    const auto z = static_cast<std::uint32_t>(std::round(std::clamp(p.z / soundCellSize, 0.0f, 63.0f)));
    std::uint32_t key = 0;
    if (x < 0) { x = -x; key |= 0x020000; }
    if (y < 0) { y = -y; key |= 0x02000000; }
    return key | (x & 31) | ((x & 4064) << 5) | ((y & 31) << 5) | ((y & 4064) << 13) | (z << 26);
}
Position soundCellPosition(std::uint32_t key) noexcept {
    int x = (key & 0x1F) | ((key & 0x1FC00) >> 5);
    int y = ((key & 0x3E0) >> 5) | ((key & 0x1FC0000) >> 13);
    if (key & 0x020000) x = -x;
    if (key & 0x02000000) y = -y;
    return {x * soundCellSize, y * soundCellSize, (key >> 26) * soundCellSize};
}
}
