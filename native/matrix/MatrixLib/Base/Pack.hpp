// MatrixGame package reader. Disk fields are 32-bit little-endian on every host.
#pragma once
#include <MatrixPlatform/File.hpp>
#include <memory>
#include <string>
#include <vector>

namespace Matrix::Assets {
// Legacy asset paths accept either separator, are relative, and compare in ASCII
// case-insensitive order. No process working-directory changes are involved.
std::string normalizePath(std::string_view path);

class Package {
    struct Impl;
public:
    struct Entry {
        std::string path;
        std::uint32_t size;
        bool compressed;
        std::uint32_t storedSize;
        std::uint32_t offset;
    };
    class Stream {
    public:
        std::uint64_t size() const { return entry_.size; }
        std::uint64_t tell() const { return position_; }
        void seek(std::int64_t offset, IO::SeekOrigin origin = IO::SeekOrigin::Begin);
        void read(std::span<std::uint8_t> bytes);
    private:
        friend class Package;
        Stream(std::shared_ptr<const Impl> package, Entry entry);
        std::shared_ptr<const Impl> package_;
        Entry entry_;
        std::uint64_t position_ = 0;
        struct Block { std::uint64_t offset; std::uint32_t size; };
        std::vector<Block> blocks_;
        std::vector<std::uint8_t> decoded_;
        std::size_t decodedIndex_ = std::size_t(-1);
    };
    explicit Package(const IO::fs::path& filename);
    const std::vector<Entry>& entries() const;
    bool contains(std::string_view path) const;
    std::unique_ptr<Stream> open(std::string_view path) const;
    std::vector<std::uint8_t> read(std::string_view path) const;
private:
    std::shared_ptr<const Impl> impl_;
};
}
