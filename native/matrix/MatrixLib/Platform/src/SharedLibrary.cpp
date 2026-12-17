#include <MatrixPlatform/SharedLibrary.hpp>
#include <stdexcept>
#include <system_error>
#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

namespace Matrix::IO {
SharedLibrary::SharedLibrary(const std::filesystem::path& path) {
    const auto absolute = std::filesystem::absolute(path);
#ifdef _WIN32
    handle_ = LoadLibraryW(absolute.c_str());
    if (!handle_) throw std::system_error(GetLastError(), std::system_category(), "Load library");
#else
    handle_ = dlopen(absolute.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (!handle_) throw std::runtime_error(dlerror());
#endif
}
SharedLibrary::~SharedLibrary() {
#ifdef _WIN32
    if (handle_) FreeLibrary(static_cast<HMODULE>(handle_));
#else
    if (handle_) dlclose(handle_);
#endif
}
void* SharedLibrary::symbol(const char* name) const {
#ifdef _WIN32
    auto address = GetProcAddress(static_cast<HMODULE>(handle_), name);
    if (!address) throw std::system_error(GetLastError(), std::system_category(), "Load symbol");
    return reinterpret_cast<void*>(address);
#else
    dlerror();
    auto address = dlsym(handle_, name);
    if (const auto* error = dlerror()) throw std::runtime_error(error);
    return address;
#endif
}
}
