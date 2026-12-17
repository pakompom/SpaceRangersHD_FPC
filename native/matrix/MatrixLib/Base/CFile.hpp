// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include "CMain.hpp"
#include "Pack.hpp"
#include <string>

namespace Base {
using ENUM_FILES = void (*)(const std::wstring&, std::uintptr_t);

struct FileEnvironmentState;
// Scoped roots and mounts for the legacy CFile API. Construction validates all
// inputs before activation; destruction restores the previous environment.
// Like the game globals, environment changes and CFile lookups are confined to
// the game thread. Already-open files keep their own resources and cursors.
class BASE_API FileEnvironment {
    std::unique_ptr<FileEnvironmentState> state_;
public:
    FileEnvironment(const std::filesystem::path& data, const std::filesystem::path& write,
                    std::span<const std::filesystem::path> packages = {});
    ~FileEnvironment();
    FileEnvironment(const FileEnvironment&) = delete;
    FileEnvironment& operator=(const FileEnvironment&) = delete;
};

// Legacy game-facing adapter. OS resources and package cursors have distinct
// ownership; releasing the package mount list never invalidates an open file.
class BASE_API CFile : public CMain {
    mutable Matrix::IO::File file_;
    mutable std::unique_ptr<Matrix::Assets::Package::Stream> packed_;
    std::wstring name_;
    unsigned opens_ = 0;
    void open(Matrix::IO::OpenMode mode, std::uint32_t share);
public:
    CFile() = default;
    explicit CFile(const std::wstring& filename) { Init(filename); }
    explicit CFile(const wchar* filename) { Init(filename); }
    CFile(const wchar* filename, int len) { Init(filename, len); }
    ~CFile() = default;
    CFile(const CFile&) = delete;
    CFile& operator=(const CFile&) = delete;

    static void StaticInit();
    static std::filesystem::path DataRoot();
    static std::filesystem::path WriteRoot();
    static bool HasEnvironment() noexcept;
    static void SetDataRoot(const std::wstring& directory);
    static void SetWriteRoot(const std::wstring& directory);
    static void AddPackFile(const wchar* name);
    static void OpenPackFiles();
    static void ReleasePackFiles();
    static void FindFiles(const std::wstring& folder, const wchar* pattern, ENUM_FILES callback, std::uintptr_t user);
    static bool FileExist(std::wstring& out, const wchar* name, const wchar* extensions = nullptr, bool withParameters = false);

    void Clear();
    void Init(const wchar* filename, int len);
    void Init(const wchar* filename) { Init(std::wstring(filename)); }
    void Init(const std::wstring& filename);
    bool IsOpen() const { return opens_ != 0; }
    void Open(std::uint32_t share = 0) { open(Matrix::IO::OpenMode::ReadWrite, share); }
    void OpenRead(std::uint32_t share = Matrix::IO::ShareRead) { open(Matrix::IO::OpenMode::Read, share); }
    bool OpenReadNE(std::uint32_t share = Matrix::IO::ShareRead);
    void Create(std::uint32_t share = 0) { open(Matrix::IO::OpenMode::Create, share); }
    bool CreateNE(std::uint32_t share = 0);
    void Close();
    std::uint32_t Size() const;
    std::int64_t SizeFull() const;
    std::uint32_t Pointer() const;
    std::int64_t PointerFull() const;
    void Pointer(std::uint32_t offset, int from = 0) const { PointerFull(offset, from); }
    void PointerFull(std::int64_t offset, int from = 0) const;
    void Read(void* buffer, std::uint32_t size);
    void Write(const void* buffer, std::uint32_t size);
};
}
