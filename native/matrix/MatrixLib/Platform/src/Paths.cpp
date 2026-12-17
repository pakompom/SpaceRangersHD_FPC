#include <MatrixPlatform/Paths.hpp>
#include <MatrixPlatform/File.hpp>
#include <cstdlib>
#include <stdexcept>
#ifdef _WIN32
#include <windows.h>
#include <shlobj.h>
#include <memory>
#include <system_error>
#else
#include <pwd.h>
#include <unistd.h>
#include <vector>
#include <cerrno>
#endif

namespace Matrix::IO {
#ifndef _WIN32
namespace {
std::filesystem::path environmentPath(const char* name) {
    const char* value = std::getenv(name);
    if (!value || !*value) return {};
    const auto path = pathFromUtf8(value);
    return path.is_absolute() ? path : std::filesystem::path{};
}
std::filesystem::path homeDirectory() {
    if (auto home = environmentPath("HOME"); !home.empty()) return home;
    // Hosts launched without a shell need not have HOME in their environment.
    std::vector<char> buffer(4096);
    struct passwd record{};
    struct passwd* found = nullptr;
    int error;
    while ((error = getpwuid_r(getuid(), &record, buffer.data(), buffer.size(), &found)) == ERANGE)
        buffer.resize(buffer.size() * 2);
    if (error || !found || !record.pw_dir) throw std::runtime_error("Cannot resolve user home directory");
    return pathFromUtf8(record.pw_dir);
}
}
#endif
UserDirectories userDirectories(std::string_view application) {
    const auto component = pathFromUtf8(application);
    if (component.empty() || component.has_root_path() || component.has_parent_path() ||
        application == "." || application == ".." || application.find('\\') != std::string_view::npos)
        throw std::invalid_argument("Application name must be a single directory component");
#ifdef _WIN32
    PWSTR raw = nullptr;
    const HRESULT result = SHGetKnownFolderPath(FOLDERID_Documents, KF_FLAG_DONT_VERIFY, nullptr, &raw);
    const std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> owner(raw, CoTaskMemFree);
    if (FAILED(result)) throw std::system_error(static_cast<int>(result), std::system_category(), "Resolve Documents");
    const auto data = std::filesystem::path(raw) / component;
    return {data, data / "Cache"};
#elif defined(__APPLE__)
    const auto library = homeDirectory() / "Library";
    return {library / "Application Support" / component, library / "Caches" / component};
#else
    const auto home = homeDirectory();
    auto data = environmentPath("XDG_DATA_HOME");
    auto cache = environmentPath("XDG_CACHE_HOME");
    if (data.empty()) data = home / ".local" / "share";
    if (cache.empty()) cache = home / ".cache";
    return {data / component, cache / component};
#endif
}
}
