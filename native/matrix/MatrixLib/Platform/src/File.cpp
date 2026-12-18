#include <MatrixPlatform/File.hpp>
#include <MatrixPlatform/Text.hpp>
#include <algorithm>
#include <limits>
#include <mutex>
#include <stdexcept>
#include <system_error>
#include <utility>
#ifdef _WIN32
#include <windows.h>
#else
#include <cerrno>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace Matrix::IO {
namespace {
[[noreturn]] void fail(const char* operation) {
#ifdef _WIN32
    throw std::system_error(static_cast<int>(GetLastError()), std::system_category(), operation);
#else
    throw std::system_error(errno, std::generic_category(), operation);
#endif
}
constexpr auto maxOffset = std::uint64_t(std::numeric_limits<std::int64_t>::max());
void range(std::uint64_t offset, std::uint64_t bytes) {
    if (offset > maxOffset || bytes > maxOffset - offset) throw std::out_of_range("File offset overflow");
}
}

fs::path pathFromUtf8(std::string_view text) {
    if (text.find('\0') != std::string_view::npos) throw std::invalid_argument("NUL in file path");
    const auto wide = Text::fromUtf8(text);
#ifdef _WIN32
    return fs::path(wide);
#else
    return fs::path(text);
#endif
}
std::string pathToUtf8(const fs::path& path) {
    const auto text = path.generic_u8string();
    return std::string(reinterpret_cast<const char*>(text.data()), text.size());
}
fs::path resolveExisting(const fs::path& path) {
    auto text = pathToUtf8(path);
    std::replace(text.begin(), text.end(), '\\', '/');
    const auto normalized = pathFromUtf8(text).lexically_normal();
    // Resolve only the missing suffix. Exact paths and existing directory
    // prefixes need no directory enumeration or per-component stat calls.
    if (fs::exists(normalized)) return normalized;
    auto result = normalized.parent_path();
    while (result.has_relative_path() && !fs::exists(result)) result = result.parent_path();
    const auto suffix = result.empty() ? normalized : normalized.lexically_relative(result);
    for (const auto& part : suffix) {
        const auto direct = result / part;
        if (fs::exists(direct)) { result = direct; continue; }
        fs::path match;
        const auto folded = Text::asciiLower(pathToUtf8(part));
        const auto parent = result.empty() ? fs::path(".") : result;
        if (!fs::is_directory(parent)) return {};
        for (const auto& entry : fs::directory_iterator(parent)) {
            if (Text::asciiLower(pathToUtf8(entry.path().filename())) == folded) {
                if (!match.empty()) throw std::runtime_error("Ambiguous asset path: " + text);
                match = entry.path();
            }
        }
        if (match.empty()) return {};
        result = match;
    }
    return fs::exists(result) ? result : fs::path{};
}

struct File::Impl {
#ifdef _WIN32
    HANDLE handle = INVALID_HANDLE_VALUE;
    mutable std::mutex mutex;
    ~Impl() { if (handle != INVALID_HANDLE_VALUE) CloseHandle(handle); }
#else
    int handle = -1;
    ~Impl() { if (handle != -1) ::close(handle); }
#endif
    std::uint64_t position = 0;
    bool writable = false;
};

File::File() = default;
File::~File() = default;
File::File(File&&) noexcept = default;
File& File::operator=(File&&) noexcept = default;
File::File(const fs::path& path, OpenMode mode, std::uint32_t share) : impl_(std::make_unique<Impl>()) {
    // Reject embedded NUL before passing a native path to an OS API.
    if (path.native().find(typename fs::path::value_type{}) != fs::path::string_type::npos)
        throw std::invalid_argument("NUL in file path");
    impl_->writable = mode != OpenMode::Read;
#ifdef _WIN32
    impl_->handle = CreateFileW(path.c_str(), GENERIC_READ | (impl_->writable ? GENERIC_WRITE : 0),
        share, nullptr, mode == OpenMode::Create ? CREATE_ALWAYS : OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (impl_->handle == INVALID_HANDLE_VALUE) fail("Open file");
#else
    (void)share; // POSIX has no mandatory Windows share-mode equivalent.
    int flags = (impl_->writable ? O_RDWR : O_RDONLY) | O_CLOEXEC;
    if (mode == OpenMode::Create) flags |= O_CREAT | O_TRUNC;
    impl_->handle = ::open(path.c_str(), flags, 0666);
    if (impl_->handle == -1) fail("Open file");
#endif
}
bool File::isOpen() const noexcept { return bool(impl_); }
void File::close() noexcept { impl_.reset(); }
std::uint64_t File::size() const {
    if (!impl_) throw std::logic_error("File is closed");
#ifdef _WIN32
    LARGE_INTEGER value;
    if (!GetFileSizeEx(impl_->handle, &value)) fail("File size");
    return static_cast<std::uint64_t>(value.QuadPart);
#else
    struct stat value{};
    if (fstat(impl_->handle, &value) != 0) fail("File size");
    return static_cast<std::uint64_t>(value.st_size);
#endif
}
std::uint64_t File::tell() const {
    if (!impl_) throw std::logic_error("File is closed");
    return impl_->position;
}
void File::seek(std::int64_t offset, SeekOrigin origin) {
    std::uint64_t base;
    switch (origin) {
        case SeekOrigin::Begin: base = 0; break;
        case SeekOrigin::Current: base = tell(); break;
        case SeekOrigin::End: base = size(); break;
        default: throw std::invalid_argument("Unknown seek origin");
    }
    if (!impl_) throw std::logic_error("File is closed");
    if (offset < 0) {
        const auto magnitude = std::uint64_t(-(offset + 1)) + 1;
        if (magnitude > base) throw std::out_of_range("Seek before start of file");
        impl_->position = base - magnitude;
    } else {
        range(base, static_cast<std::uint64_t>(offset));
        impl_->position = base + offset;
    }
}
void File::readAt(std::uint64_t offset, std::span<std::uint8_t> bytes) const {
    if (!impl_) throw std::logic_error("File is closed");
    range(offset, bytes.size());
#ifdef _WIN32
    // Only this internal OS cursor is shared. Public file cursors remain separate.
    std::lock_guard lock(impl_->mutex);
    LARGE_INTEGER position; position.QuadPart = static_cast<LONGLONG>(offset);
    if (!SetFilePointerEx(impl_->handle, position, nullptr, FILE_BEGIN)) fail("Seek file");
#endif
    while (!bytes.empty()) {
        const auto chunk = std::min<std::size_t>(bytes.size(), 1u << 30);
#ifdef _WIN32
        DWORD got = 0;
        if (!ReadFile(impl_->handle, bytes.data(), static_cast<DWORD>(chunk), &got, nullptr)) fail("Read file");
#else
        const auto got = pread(impl_->handle, bytes.data(), chunk, static_cast<off_t>(offset));
        if (got < 0) { if (errno == EINTR) continue; fail("Read file"); }
#endif
        if (!got) throw std::runtime_error("Unexpected end of file");
        offset += got;
        bytes = bytes.subspan(static_cast<std::size_t>(got));
    }
}
void File::read(std::span<std::uint8_t> bytes) {
    readAt(tell(), bytes);
    impl_->position += bytes.size();
}
void File::write(std::span<const std::uint8_t> bytes) {
    if (!impl_ || !impl_->writable) throw std::logic_error("File is not writable");
    range(impl_->position, bytes.size());
#ifdef _WIN32
    std::lock_guard lock(impl_->mutex);
    LARGE_INTEGER position; position.QuadPart = static_cast<LONGLONG>(impl_->position);
    if (!SetFilePointerEx(impl_->handle, position, nullptr, FILE_BEGIN)) fail("Seek file");
#endif
    while (!bytes.empty()) {
        const auto chunk = std::min<std::size_t>(bytes.size(), 1u << 30);
#ifdef _WIN32
        DWORD wrote = 0;
        if (!WriteFile(impl_->handle, bytes.data(), static_cast<DWORD>(chunk), &wrote, nullptr)) fail("Write file");
#else
        const auto wrote = pwrite(impl_->handle, bytes.data(), chunk, static_cast<off_t>(impl_->position));
        if (wrote < 0) { if (errno == EINTR) continue; fail("Write file"); }
#endif
        if (!wrote) throw std::runtime_error("File write made no progress");
        impl_->position += wrote;
        bytes = bytes.subspan(static_cast<std::size_t>(wrote));
    }
}
}
