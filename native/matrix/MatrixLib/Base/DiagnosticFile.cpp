#include "DiagnosticFile.hpp"
#include "CFile.hpp"

namespace Base {
DiagnosticFile OpenDiagnosticFile(std::string_view name, bool append) noexcept {
    try {
        if (!CFile::HasEnvironment()) return {};
        const auto component = Matrix::IO::pathFromUtf8(name);
        if (component.empty() || component.has_parent_path() || component.has_root_path() ||
            name == "." || name == ".." || name.find('\\') != std::string_view::npos) return {};
        const auto path = CFile::WriteRoot() / component;
#ifdef _WIN32
        return DiagnosticFile(_wfopen(path.c_str(), append ? L"ab" : L"wb"));
#else
        return DiagnosticFile(std::fopen(path.c_str(), append ? "ab" : "wb"));
#endif
    } catch (...) { return {}; }
}
bool WriteDiagnosticFile(std::string_view name, std::string_view text, bool append) noexcept {
    auto file = OpenDiagnosticFile(name, append);
    if (!file) return false;
    if (!text.empty() && std::fwrite(text.data(), 1, text.size(), file.get()) != text.size()) return false;
    return std::fflush(file.get()) == 0;
}
}
