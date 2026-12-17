#include "Test.hpp"
#include "CFile.hpp"
#include "DiagnosticFile.hpp"
#include "Tracer.hpp"
#include <chrono>
#include <fstream>

namespace {
std::string read(const std::filesystem::path& path) {
    std::ifstream input(path, std::ios::binary);
    return std::string(std::istreambuf_iterator<char>(input), {});
}
}
int main() {
    namespace fs = std::filesystem;
    const auto root = fs::temp_directory_path() / ("matrix-diagnostic-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root / "data");
    fs::create_directories(root / "output");
    const auto before = fs::current_path();
    CHECK(!Base::WriteDiagnosticFile("matrix-unscoped-diagnostic.txt", "no cwd fallback"));
    {
        Base::FileEnvironment files(root / "data", root / "output");
        CHECK(Base::WriteDiagnosticFile("trace.txt", "first\n"));
        CHECK(Base::WriteDiagnosticFile("trace.txt", "second\n", true));
        CHECK(read(root / "output" / "trace.txt") == "first\nsecond\n");
        CHECK(Base::WriteDiagnosticFile("trace.txt", "replacement"));
        CHECK(read(root / "output" / "trace.txt") == "replacement");
        CHECK(Base::WriteDiagnosticFile("Журнал-🤖.txt", "Карта"));
        CHECK(Base::WriteDiagnosticFile("empty.txt", {}));
        CHECK(fs::file_size(root / "output" / "empty.txt") == 0);
        CHECK(!Base::WriteDiagnosticFile("../escape.txt", "invalid"));
        CHECK(!Base::WriteDiagnosticFile("nested/file.txt", "invalid"));
        CHECK(!Base::WriteDiagnosticFile("nested\\file.txt", "invalid"));
        CHECK(!Base::WriteDiagnosticFile(std::string_view("null\0file", 9), "invalid"));
        fs::create_directory(root / "output" / "blocked.txt");
        CHECK(!Base::WriteDiagnosticFile("blocked.txt", "directory cannot be written"));
#ifdef ENABLE_HISTORY
        CDebugTracer::StaticInit();
        // Wrap the bounded history, then unwind all scopes and start afresh.
        // The old decrement made m_hist_end negative when it crossed zero.
        std::vector<std::unique_ptr<CDebugTracer>> frames;
        for (int i = 0; i < HISTORY_SIZE + 3; ++i)
            frames.push_back(std::make_unique<CDebugTracer>("nested", i, false));
        CDebugTracer::SaveHistory();
        CHECK(read(root / "output" / "debug_history.txt").find("nested:1026") != std::string::npos);
        while (!frames.empty()) frames.pop_back();
        { CDebugTracer next("fresh", 42, false); CDebugTracer::SaveHistory(); }
        CHECK(read(root / "output" / "debug_history.txt").find("fresh:42") != std::string::npos);
        try { CDebugTracer failure("unwound", 7, false); throw 1; } catch (int) {}
        CDebugTracer::SaveHistory();
        CHECK(read(root / "output" / "debug_history.txt").find("unwound:7") != std::string::npos);
        CDebugTracer::StaticInit();
#endif
    }
    {
        Base::FileEnvironment files(root / "data", root / "missing");
        CHECK(!Base::WriteDiagnosticFile("trace.txt", "unwritable destination"));
#ifdef ENABLE_HISTORY
        CDebugTracer::SaveHistory(); // A dump failure must not crash error handling.
#endif
    }
    CHECK(fs::is_empty(root / "data"));
    CHECK(!fs::exists(root / "missing"));
    CHECK(fs::current_path() == before);
    fs::remove_all(root);
}
