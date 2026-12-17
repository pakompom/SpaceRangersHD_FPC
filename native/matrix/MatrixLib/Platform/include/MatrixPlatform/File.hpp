#pragma once
#include <cstdint>
#include <filesystem>
#include <memory>
#include <span>
#include <string_view>

namespace Matrix::IO {
namespace fs = std::filesystem;
fs::path pathFromUtf8(std::string_view text);
std::string pathToUtf8(const fs::path& path);
// Resolve legacy backslashes and ASCII case differences component by component.
// Exact names take precedence; ambiguous fallback matches are errors.
fs::path resolveExisting(const fs::path& path);

enum class OpenMode { Read, ReadWrite, Create };
enum class SeekOrigin { Begin = 0, Current = 1, End = 2 };
// Share bits intentionally retain FILE_SHARE_* values for the legacy adapter.
inline constexpr std::uint32_t ShareRead = 1, ShareWrite = 2, ShareDelete = 4;

class File {
public:
    File();
    File(const fs::path& path, OpenMode mode, std::uint32_t share = ShareRead);
    ~File();
    File(File&&) noexcept;
    File& operator=(File&&) noexcept;
    File(const File&) = delete;
    File& operator=(const File&) = delete;
    bool isOpen() const noexcept;
    void close() noexcept;
    std::uint64_t size() const;
    std::uint64_t tell() const;
    void seek(std::int64_t offset, SeekOrigin origin = SeekOrigin::Begin);
    void read(std::span<std::uint8_t> bytes);
    void readAt(std::uint64_t offset, std::span<std::uint8_t> bytes) const;
    void write(std::span<const std::uint8_t> bytes);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
}
