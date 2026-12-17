#pragma once
#include <filesystem>
#include <string_view>

namespace Matrix::IO {
struct UserDirectories {
    std::filesystem::path data;
    std::filesystem::path cache;
};
// Resolves locations only; callers choose when to create directories. Windows
// keeps the game's historical Documents layout. No working-directory changes.
UserDirectories userDirectories(std::string_view application);
}
