// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Pack.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <MatrixPlatform/Text.hpp>
#include <algorithm>
#include <array>
#include <set>
#include <unordered_map>
#include <zlib.h>

namespace Matrix::Assets {
using Binary::little;
namespace {
constexpr std::size_t recordSize = 158;
constexpr std::size_t blockSize = 65536;
[[noreturn]] void invalid(const std::string& reason) { throw std::runtime_error("Invalid package: " + reason); }
std::uint32_t read32(const IO::File& file, std::uint64_t offset) {
    std::array<std::uint8_t, 4> bytes{};
    file.readAt(offset, bytes);
    return little<std::uint32_t>(bytes);
}
void extent(std::uint64_t offset, std::uint64_t length, std::uint64_t end) {
    if (offset > end || length > end - offset) invalid("offset/size exceeds file");
}
std::string name(std::span<const std::uint8_t> bytes) {
    const auto end = std::find(bytes.begin(), bytes.end(), 0);
    if (end == bytes.end()) invalid("unterminated entry name");
    const std::string raw(bytes.begin(), end);
    return Text::toUtf8(Text::fromWindows1251(raw));
}
}
std::string normalizePath(std::string_view path) {
    if (path.find('\0') != std::string_view::npos || path.find(':') != std::string_view::npos)
        throw std::invalid_argument("Invalid asset path");
    std::string text(path), result;
    std::replace(text.begin(), text.end(), '\\', '/');
    if (!text.empty() && text.front() == '/') throw std::invalid_argument("Asset path must be relative");
    for (std::size_t begin = 0; begin < text.size();) {
        auto end = text.find('/', begin);
        if (end == std::string::npos) end = text.size();
        auto part = text.substr(begin, end - begin);
        if (part == "..") throw std::invalid_argument("Parent component in asset path");
        if (!part.empty() && part != ".") {
            if (!result.empty()) result += '/';
            result += Text::asciiLower(part);
        }
        begin = end + 1;
    }
    return result;
}
struct Package::Impl {
    IO::File file;
    std::uint64_t fileSize;
    std::vector<Entry> entries;
    std::unordered_map<std::string, std::size_t> index;
    std::set<std::uint32_t> folders;
    // The host keeps its own read/write package handle open during battles.
    // Windows requires compatible sharing even when we only request read access.
    explicit Impl(const IO::fs::path& filename)
        : file(filename, IO::OpenMode::Read, IO::ShareRead | IO::ShareWrite), fileSize(file.size()) {
        extent(0, 4, fileSize);
        folder(read32(file, 0), "", 0);
    }
    void folder(std::uint32_t offset, const std::string& parent, unsigned depth) {
        if (depth > 128 || !folders.insert(offset).second) invalid("cyclic or excessively deep directories");
        extent(offset, 12, fileSize);
        std::array<std::uint8_t, 12> header{};
        file.readAt(offset, header);
        const auto count = little<std::uint32_t>(header, 4);
        if (little<std::uint32_t>(header, 8) != recordSize) invalid("unsupported directory record size");
        extent(std::uint64_t(offset) + 12, std::uint64_t(count) * recordSize, fileSize);
        std::array<std::uint8_t, recordSize> record{};
        for (std::uint32_t i = 0; i < count; ++i) {
            file.readAt(std::uint64_t(offset) + 12 + std::uint64_t(i) * recordSize, record);
            if (little<std::uint32_t>(record, 142)) continue;
            auto realName = name(std::span(record).subspan(71, 63));
            if (realName.empty()) realName = name(std::span(record).subspan(8, 63));
            if (realName.empty() || realName == "." || realName == ".." || realName.find_first_of("/\\:") != std::string::npos)
                invalid("invalid entry name");
            const auto path = parent + realName;
            const auto type = little<std::uint32_t>(record, 134);
            const auto location = little<std::uint32_t>(record, 150);
            if (type == 3) { folder(location, path + '/', depth + 1); continue; }
            if (type > 2) invalid("unknown entry type");
            const auto stored = little<std::uint32_t>(record, 0);
            const auto size = little<std::uint32_t>(record, 4);
            if (stored < 4) invalid("missing file block header");
            extent(location, stored, fileSize);
            if (read32(file, location) != stored - 4) invalid("file block size mismatch");
            if (type != 2 && size > stored - 4) invalid("uncompressed file exceeds block");
            const auto key = normalizePath(path);
            if (!index.emplace(key, entries.size()).second) invalid("duplicate entry: " + path);
            entries.push_back({path, size, type == 2, stored, location});
        }
    }
};
Package::Package(const IO::fs::path& filename) : impl_(std::make_shared<Impl>(filename)) {}
const std::vector<Package::Entry>& Package::entries() const { return impl_->entries; }
bool Package::contains(std::string_view path) const { return impl_->index.contains(normalizePath(path)); }
std::unique_ptr<Package::Stream> Package::open(std::string_view path) const {
    const auto found = impl_->index.find(normalizePath(path));
    if (found == impl_->index.end()) return {};
    return std::unique_ptr<Stream>(new Stream(impl_, impl_->entries[found->second]));
}
std::vector<std::uint8_t> Package::read(std::string_view path) const {
    auto stream = open(path);
    if (!stream) throw std::runtime_error("Asset not found in package: " + std::string(path));
    std::vector<std::uint8_t> bytes(static_cast<std::size_t>(stream->size()));
    stream->read(bytes);
    return bytes;
}
Package::Stream::Stream(std::shared_ptr<const Impl> package, Entry entry)
    : package_(std::move(package)), entry_(std::move(entry)) {
    if (!entry_.compressed) return;
    auto offset = std::uint64_t(entry_.offset) + 4;
    const auto end = std::uint64_t(entry_.offset) + entry_.storedSize;
    for (std::uint64_t decoded = 0; decoded < entry_.size; decoded += blockSize) {
        extent(offset, 4, end);
        const auto size = read32(package_->file, offset);
        offset += 4;
        extent(offset, size, end);
        if (size < 8 || size > compressBound(blockSize) + 8) invalid("invalid compressed block size");
        blocks_.push_back({offset, size});
        offset += size;
    }
    if (offset != end) invalid("compressed block count/size mismatch");
}
void Package::Stream::seek(std::int64_t offset, IO::SeekOrigin origin) {
    std::uint64_t base;
    switch (origin) {
        case IO::SeekOrigin::Begin: base = 0; break;
        case IO::SeekOrigin::Current: base = position_; break;
        case IO::SeekOrigin::End: base = size(); break;
        default: throw std::invalid_argument("Unknown seek origin");
    }
    if (offset < 0) {
        const auto magnitude = std::uint64_t(-(offset + 1)) + 1;
        if (magnitude > base) throw std::out_of_range("Seek before asset start");
        position_ = base - magnitude;
    } else {
        if (std::uint64_t(offset) > size() - base) throw std::out_of_range("Seek beyond asset end");
        position_ = base + offset;
    }
}
void Package::Stream::read(std::span<std::uint8_t> bytes) {
    if (bytes.size() > size() - position_) throw std::runtime_error("Unexpected end of package asset");
    if (!entry_.compressed) {
        package_->file.readAt(std::uint64_t(entry_.offset) + 4 + position_, bytes);
        position_ += bytes.size();
        return;
    }
    while (!bytes.empty()) {
        const auto index = static_cast<std::size_t>(position_ / blockSize);
        if (index != decodedIndex_) {
            const auto& block = blocks_.at(index);
            std::vector<std::uint8_t> compressed(block.size);
            package_->file.readAt(block.offset, compressed);
            if (!std::equal(compressed.begin(), compressed.begin() + 4, "ZL02")) invalid("unknown compression signature");
            const auto expected = std::min<std::uint64_t>(blockSize, size() - index * blockSize);
            if (little<std::uint32_t>(compressed, 4) != expected) invalid("decoded block size mismatch");
            decoded_.resize(static_cast<std::size_t>(expected));
            uLongf length = static_cast<uLongf>(decoded_.size());
            if (uncompress(decoded_.data(), &length, compressed.data() + 8, block.size - 8) != Z_OK || length != expected)
                invalid("corrupt zlib block");
            decodedIndex_ = index;
        }
        const auto within = static_cast<std::size_t>(position_ % blockSize);
        const auto count = std::min(bytes.size(), decoded_.size() - within);
        std::copy_n(decoded_.data() + within, count, bytes.data());
        position_ += count;
        bytes = bytes.subspan(count);
    }
}
}
