#include "Test.hpp"
#include "stupid_logger.hpp"
#include <MatrixPlatform/File.hpp>
#include <algorithm>
#include <sstream>
#include <thread>
#include <vector>

namespace {
class BrokenBuffer : public std::streambuf {
    std::streamsize xsputn(const char*, std::streamsize) override { throw std::runtime_error("Broken output"); }
};
}
int main() {
    namespace fs = std::filesystem;
    const auto root = fs::temp_directory_path() / ("matrix-log-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root);
    logger::stupid<logger::level::trace> log;
    log.error("Silent until attached");
    CHECK(fs::is_empty(root));
    const auto path = root / Matrix::IO::pathFromUtf8("журнал-🤖.log");
    CHECK(log.open(path));
    log.add_ticks(42);
    log.info("Карта {}")("🤖");
    { auto first = log.warning("Moved exactly once"); auto moved = std::move(first); }
    log.error("Unmatched {")(1); // Runtime format errors cannot escape.
    CHECK(log.failures() == 1);
    CHECK(!log.open(root / "missing" / "log.txt"));
    log.error("Previous destination retained");
    log.close();
    log.fatal("Must not appear");
    CHECK(log.open(path));
    log.info("Append after reopen");
    log.close();
    std::ifstream input(path, std::ios::binary);
    const std::string content(std::istreambuf_iterator<char>(input), {});
    CHECK(content.find("Z |00042| INFO| Карта 🤖") != std::string::npos);
    const auto moved = content.find("Moved exactly once");
    CHECK(moved != std::string::npos && content.find("Moved exactly once", moved + 1) == std::string::npos);
    CHECK(content.find("Unmatched {") != std::string::npos);
    CHECK(content.find("Previous destination retained") != std::string::npos);
    CHECK(content.find("Must not appear") == std::string::npos);
    CHECK(content.find("Append after reopen") != std::string::npos);
    input.close();

    BrokenBuffer broken;
    std::ostream output(&broken);
    output.exceptions(std::ios::badbit | std::ios::failbit);
    logger::stupid<logger::level::trace> failed(output);
    // A logging destructor must also remain safe during exception unwinding.
    try { auto line = failed.fatal("Failure during cleanup"); throw 1; } catch (int) {}
    CHECK(failed.failures() == 1);

    std::ostringstream concurrent;
    logger::stupid<logger::level::warning> shared(concurrent);
    shared.debug("Filtered {}")(1);
    std::vector<std::thread> writers;
    for (int thread = 0; thread < 4; ++thread) writers.emplace_back([&, thread] {
        for (int i = 0; i < 100; ++i) shared.error("worker {} message {} end")(thread, i);
    });
    for (auto& thread : writers) thread.join();
    const auto lines = concurrent.str();
    CHECK(std::count(lines.begin(), lines.end(), '\n') == 400);
    CHECK(lines.find("Filtered") == std::string::npos);
    CHECK(shared.failures() == 0);
    fs::remove_all(root);
}
