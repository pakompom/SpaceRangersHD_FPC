#pragma once
#include <cstdio>
#include <memory>
#include <string_view>

namespace Base {
struct CloseDiagnosticFile {
    void operator()(std::FILE* file) const noexcept { std::fclose(file); }
};
using DiagnosticFile = std::unique_ptr<std::FILE, CloseDiagnosticFile>;
// Diagnostics need an active FileEnvironment and a single UTF-8 filename.
// Missing/unwritable output directories disable the dump; no fallback to cwd.
DiagnosticFile OpenDiagnosticFile(std::string_view name, bool append = false) noexcept;
bool WriteDiagnosticFile(std::string_view name, std::string_view text, bool append = false) noexcept;
}
