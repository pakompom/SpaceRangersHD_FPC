#pragma once
#include <MatrixPlatform/Export.hpp>
#include <cstdint>

// Test-module API only, intentionally distinct from GetRobotInterface.
struct ResourceCounts { std::uint32_t data, interface; };
using StartResources = int (MATRIX_ENTRY*)(const char* dataRoot, const char* writeRoot,
    const char16_t* language, int failureStage, ResourceCounts* counts);
