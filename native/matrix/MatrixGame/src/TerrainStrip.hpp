// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version. See LICENSE.
#pragma once

#include <cstdint>
#include <vector>

// Terrain effects sample a rectangular grid, then clip cells against their footprint.
struct TerrainSample {
    int index = -1;
    bool outside = false;
};

// Emit each referenced sample once, in first-use order. A new run repeats
// the previous end and the next start to join strips without changing winding.
template <class Sample, class Emit, class Include>
std::vector<std::uint16_t> BuildTerrainStrip(std::vector<Sample> &grid, int width, Emit emit, Include include,
                                            std::vector<std::uint16_t> indices = {}) {
    indices.clear();
    indices.reserve(grid.size() * 2);
    int count = 0;
    auto vertex = [&](Sample &sample) {
        if (sample.index < 0) {
            sample.index = count++;
            emit(sample);
        }
        return std::uint16_t(sample.index);
    };

    const int height = int(grid.size()) / width;
    for (int y = 0; y + 1 < height; ++y) {
        bool continuing = false;
        for (int x = 0; x + 1 < width; ++x) {
            auto *p = &grid[y * width + x];
            if ((p[0].outside && p[1].outside && p[width].outside && p[width + 1].outside) || !include(x, y)) {
                continuing = false;
                continue;
            }
            if (!continuing) {
                const auto bottom = vertex(p[width]);
                if (!indices.empty()) {
                    indices.push_back(indices.back());
                    indices.push_back(bottom);
                }
                indices.push_back(bottom);
                indices.push_back(vertex(p[0]));
                continuing = true;
            }
            indices.push_back(vertex(p[width + 1]));
            indices.push_back(vertex(p[1]));
        }
    }
    return indices;
}
