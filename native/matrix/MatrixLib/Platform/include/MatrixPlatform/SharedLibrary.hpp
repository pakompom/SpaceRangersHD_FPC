#pragma once
#include <filesystem>
#include <string>
#include <type_traits>

namespace Matrix::IO {
class SharedLibrary {
    void* handle_ = nullptr;
    void* symbol(const char* name) const;
public:
    explicit SharedLibrary(const std::filesystem::path& path);
    ~SharedLibrary();
    SharedLibrary(const SharedLibrary&) = delete;
    SharedLibrary& operator=(const SharedLibrary&) = delete;
    // Function pointers and plugin-owned objects must not outlive this owner.
    template <class Function> Function function(const char* name) const {
        static_assert(std::is_pointer_v<Function> && std::is_function_v<std::remove_pointer_t<Function>>);
        return reinterpret_cast<Function>(symbol(name));
    }
};
}
