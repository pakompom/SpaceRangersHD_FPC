// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "CFile.hpp"
#include "CException.hpp"
#include <MatrixPlatform/Text.hpp>
#include <algorithm>
#include <limits>

namespace Base {
namespace {
namespace IO = Matrix::IO;
namespace fs = std::filesystem;
using Matrix::Text::toUtf8;
using Matrix::Text::fromUtf8;
struct Mounts {
    fs::path data;
    fs::path write;
    std::vector<fs::path> pending;
    std::vector<Matrix::Assets::Package> packages;
};
}
struct FileEnvironmentState {
    Mounts mounts;
    FileEnvironmentState* previous = nullptr;
};
namespace {
FileEnvironmentState* activeEnvironment = nullptr;
Mounts& mounts() {
    if (activeEnvironment) return activeEnvironment->mounts;
    static Mounts value{fs::current_path(), fs::current_path(), {}, {}};
    return value;
}
fs::path native(std::wstring_view name) {
    auto text = toUtf8(name);
    std::replace(text.begin(), text.end(), '\\', '/');
    return IO::pathFromUtf8(text);
}
fs::path under(const fs::path& root, const fs::path& path) { return path.is_absolute() ? path : root / path; }
template <class F> decltype(auto) translated(F&& f) {
    try { return f(); }
    catch (const std::exception& e) { ERROR_S(fromUtf8(e.what())); }
}
fs::path dataRoot(const fs::path& directory) {
    if (directory.empty()) throw std::invalid_argument("Empty asset root");
    auto path = IO::resolveExisting(fs::absolute(directory));
    if (path.empty() || !fs::is_directory(path)) throw std::runtime_error("Asset root is not a directory");
    return path;
}
fs::path writeRoot(const fs::path& directory) {
    if (directory.empty()) throw std::invalid_argument("Empty write root");
    return fs::absolute(directory).lexically_normal();
}
void loadPackages(Mounts& target) {
    std::vector<Matrix::Assets::Package> loaded;
    for (const auto& path : target.pending) {
        const auto resolved = IO::resolveExisting(path);
        if (resolved.empty()) throw std::runtime_error("Package not found: " + IO::pathToUtf8(path));
        loaded.emplace_back(resolved);
    }
    target.packages = std::move(loaded);
}
std::uint32_t narrow(std::int64_t value) {
    if (value < 0 || std::uint64_t(value) > std::numeric_limits<std::uint32_t>::max())
        ERROR_S(L"File offset exceeds legacy 32-bit API; use the Full method");
    return static_cast<std::uint32_t>(value);
}
bool wildcard(std::string_view pattern, std::string_view name) {
    std::size_t p = 0, n = 0, star = std::string_view::npos, retry = 0;
    if (pattern == "*.*") pattern = "*";
    while (n < name.size()) {
        if (p < pattern.size() && (pattern[p] == '?' || pattern[p] == name[n])) { ++p; ++n; }
        else if (p < pattern.size() && pattern[p] == '*') { star = p++; retry = n; }
        else if (star != std::string_view::npos) { p = star + 1; n = ++retry; }
        else return false;
    }
    while (p < pattern.size() && pattern[p] == '*') ++p;
    return p == pattern.size();
}
}
FileEnvironment::FileEnvironment(const fs::path& data, const fs::path& write, std::span<const fs::path> packages) {
    translated([&] {
        auto state = std::make_unique<FileEnvironmentState>();
        state->mounts.data = dataRoot(data);
        state->mounts.write = writeRoot(write);
        for (const auto& path : packages) state->mounts.pending.push_back(under(state->mounts.data, path));
        loadPackages(state->mounts);
        state->previous = activeEnvironment;
        state_ = std::move(state);
        activeEnvironment = state_.get();
    });
}
FileEnvironment::~FileEnvironment() {
    // Unlink even if an owner releases an outer scope before an inner one.
    auto** link = &activeEnvironment;
    while (*link && *link != state_.get()) link = &(*link)->previous;
    if (*link) *link = state_->previous;
}
void CFile::StaticInit() { ReleasePackFiles(); }
fs::path CFile::DataRoot() { return mounts().data; }
fs::path CFile::WriteRoot() { return mounts().write; }
bool CFile::HasEnvironment() noexcept { return activeEnvironment != nullptr; }
void CFile::SetDataRoot(const std::wstring& directory) {
    translated([&] { mounts().data = dataRoot(native(directory)); });
}
void CFile::SetWriteRoot(const std::wstring& directory) {
    translated([&] { mounts().write = writeRoot(native(directory)); });
}
void CFile::AddPackFile(const wchar* name) { translated([&] { mounts().pending.push_back(under(mounts().data, native(name))); }); }
void CFile::OpenPackFiles() {
    translated([&] { loadPackages(mounts()); });
}
void CFile::ReleasePackFiles() { mounts().packages.clear(); mounts().pending.clear(); }
void CFile::Clear() { file_.close(); packed_.reset(); opens_ = 0; name_.clear(); }
void CFile::Init(const wchar* filename, int len) {
    if (len < 0 || !filename) ERROR_S(L"Invalid file name");
    Init(std::wstring(filename, static_cast<std::size_t>(len)));
}
void CFile::Init(const std::wstring& filename) {
    Clear();
    name_ = filename.substr(0, filename.find(L'?'));
}
void CFile::open(IO::OpenMode mode, std::uint32_t share) {
    if (opens_) { ++opens_; return; }
    translated([&] {
        const auto path = native(name_);
        const auto& root = mode == IO::OpenMode::Read ? mounts().data : mounts().write;
        const auto requested = under(root, path);
        const auto resolved = IO::resolveExisting(requested);
        if (mode == IO::OpenMode::Read && resolved.empty() && !path.is_absolute()) {
            for (const auto& package : mounts().packages) {
                auto stream = package.open(toUtf8(name_));
                if (stream) { packed_ = std::move(stream); opens_ = 1; return; }
            }
        }
        file_ = IO::File(resolved.empty() ? requested : resolved, mode, share);
        opens_ = 1;
    });
}
bool CFile::OpenReadNE(std::uint32_t share) { try { OpenRead(share); return true; } catch (const CException&) { return false; } }
bool CFile::CreateNE(std::uint32_t share) { try { Create(share); return true; } catch (const CException&) { return false; } }
void CFile::Close() {
    if (!opens_ || --opens_) return;
    file_.close(); packed_.reset();
}
std::int64_t CFile::SizeFull() const { return translated([&] { return static_cast<std::int64_t>(packed_ ? packed_->size() : file_.size()); }); }
std::uint32_t CFile::Size() const { return narrow(SizeFull()); }
std::int64_t CFile::PointerFull() const { return translated([&] { return static_cast<std::int64_t>(packed_ ? packed_->tell() : file_.tell()); }); }
std::uint32_t CFile::Pointer() const { return narrow(PointerFull()); }
void CFile::PointerFull(std::int64_t offset, int from) const {
    translated([&] {
        auto origin = static_cast<IO::SeekOrigin>(from);
        if (packed_) packed_->seek(offset, origin); else file_.seek(offset, origin);
    });
}
void CFile::Read(void* buffer, std::uint32_t size) {
    if (!buffer && size) ERROR_S(L"Null read buffer");
    translated([&] {
        auto bytes = std::span(static_cast<std::uint8_t*>(buffer), size);
        if (packed_) packed_->read(bytes); else file_.read(bytes);
    });
}
void CFile::Write(const void* buffer, std::uint32_t size) {
    if (!buffer && size) ERROR_S(L"Null write buffer");
    translated([&] { file_.write(std::span(static_cast<const std::uint8_t*>(buffer), size)); });
}
bool CFile::FileExist(std::wstring& out, const wchar* filename, const wchar* extensions, bool withParameters) {
    return translated([&] {
        const std::wstring full(filename);
        const auto split = full.find(L'?');
        const auto path = full.substr(0, split);
        const auto parameters = withParameters && split != std::wstring::npos ? full.substr(split) : L"";
        std::vector<std::wstring> candidates{path};
        if (extensions) {
            std::wstring exts(extensions);
            for (std::size_t begin = 0; begin < exts.size();) {
                auto end = exts.find(L'~', begin);
                if (end == std::wstring::npos) end = exts.size();
                if (end > begin) candidates.push_back(path + L'.' + exts.substr(begin, end - begin));
                begin = end + 1;
            }
        }
        // Texture extensions share a directory. When it only exists in a
        // package, avoid repeating a case-insensitive disk scan for each one.
        const auto file = native(path);
        if (candidates.size() == 1 || !IO::resolveExisting(under(mounts().data, file).parent_path()).empty()) {
            for (const auto& candidate : candidates) {
                const auto found = IO::resolveExisting(under(mounts().data, native(candidate)));
                if (!found.empty() && fs::is_regular_file(found)) { out = candidate + parameters; return true; }
            }
        }
        if (file.is_absolute()) return false;
        for (const auto& candidate : candidates) for (const auto& package : mounts().packages) {
            if (package.contains(toUtf8(candidate))) { out = candidate + parameters; return true; }
        }
        return false;
    });
}
void CFile::FindFiles(const std::wstring& folder, const wchar* pattern, ENUM_FILES callback, std::uintptr_t user) {
    translated([&] {
        const auto root = IO::resolveExisting(under(mounts().data, native(folder)));
        if (root.empty()) return;
        const auto match = Matrix::Text::asciiLower(toUtf8(pattern));
        std::vector<fs::path> files;
        for (const auto& entry : fs::recursive_directory_iterator(root)) {
            if (entry.is_regular_file() && wildcard(match, Matrix::Text::asciiLower(IO::pathToUtf8(entry.path().filename()))))
                files.push_back(entry.path());
        }
        std::sort(files.begin(), files.end());
        for (const auto& file : files) callback(fromUtf8(IO::pathToUtf8(file)), user);
    });
}
}
