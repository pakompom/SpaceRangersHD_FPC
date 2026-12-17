#pragma once

#include <atomic>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <locale>
#include <memory>
#include <mutex>
#include <ostream>
#include <source_location>
#include <sstream>
#include <string>
#include <string_view>
#include <utility>

namespace logger {
enum class level : uint8_t { fatal, error, warning, info, debug, trace, nolog };

// Default construction is silent and performs no IO. Opening a destination is
// explicit, and neither formatting nor output failures may escape into the game.
// Entries must not outlive their logger; a borrowed stream must outlive its use.
template <level threshold>
class stupid {
    std::mutex mutex_;
    std::unique_ptr<std::ofstream> file_;
    std::ostream* out_ = nullptr;
    std::atomic<bool> enabled_{false};
    std::atomic<std::size_t> tick_{0}, failures_{0};

    static constexpr std::string_view label(level value) noexcept {
        constexpr std::string_view labels[]{"FATAL", "ERROR", " WARN", " INFO", "DEBUG", "TRACE", "NOLOG"};
        return labels[static_cast<unsigned>(value)];
    }
    void write(level value, std::string_view text, std::size_t tick, std::source_location caller) noexcept {
        try {
            // UTC, independent of the host's locale, timezone, and C runtime.
            const auto now = std::chrono::floor<std::chrono::milliseconds>(std::chrono::system_clock::now());
            const auto day = std::chrono::floor<std::chrono::days>(now);
            const std::chrono::year_month_day date(day);
            const std::chrono::hh_mm_ss time(now - day);
            std::ostringstream line;
            line.imbue(std::locale::classic());
            line << std::setfill('0') << std::setw(4) << int(date.year())
                 << '-' << std::setw(2) << unsigned(date.month())
                 << '-' << std::setw(2) << unsigned(date.day())
                 << ' ' << std::setw(2) << time.hours().count()
                 << ':' << std::setw(2) << time.minutes().count()
                 << ':' << std::setw(2) << time.seconds().count()
                 << '.' << std::setw(3) << time.subseconds().count()
                 << "Z |" << std::setw(5) << tick << '|' << label(value)
                 << "| " << text << " | " << caller.file_name() << ':' << caller.line() << '\n';
            const std::lock_guard lock(mutex_);
            if (!out_) return;
            *out_ << line.str();
            out_->flush();
            if (!*out_) ++failures_;
        } catch (...) { ++failures_; }
    }

public:
    template <level value>
    class entry {
        friend class stupid;
        stupid* owner_ = nullptr;
        std::source_location caller_;
        std::string text_;
        std::size_t tick_ = 0;
        entry(stupid& owner, std::string_view text, std::source_location caller) noexcept {
            if constexpr (value <= threshold && value != level::nolog) {
                if (!owner.enabled_) return;
                try {
                    text_ = text;
                    caller_ = caller;
                    tick_ = owner.tick_;
                    owner_ = &owner;
                } catch (...) { ++owner.failures_; }
            }
        }
    public:
        entry(const entry&) = delete;
        entry& operator=(const entry&) = delete;
        entry(entry&& other) noexcept : owner_(std::exchange(other.owner_, nullptr)),
            caller_(other.caller_), text_(std::move(other.text_)), tick_(other.tick_) {}
        ~entry() noexcept { if (owner_) owner_->write(value, text_, tick_, caller_); }
        template <typename... Args> void operator()(Args&&... args) noexcept {
            if (!owner_) return;
            try {
                // Only positional {} substitutions are used. Avoid std::format,
                // which requires a newer libc++ runtime on macOS and iOS.
                std::string_view remaining(text_);
                std::ostringstream output;
                output.imbue(std::locale::classic());
                const auto append = [&](const auto& arg) {
                    const auto pos = remaining.find_first_of("{}");
                    if (pos == remaining.npos || remaining.substr(pos, 2) != "{}") return false;
                    output << remaining.substr(0, pos) << arg;
                    remaining.remove_prefix(pos + 2);
                    return true;
                };
                if (!(append(args) && ...) || remaining.find_first_of("{}") != remaining.npos) {
                    ++owner_->failures_;
                    return;
                }
                output << remaining;
                text_ = output.str();
            }
            catch (...) { ++owner_->failures_; } // Retain the original message on format failure.
        }
    };

    stupid() noexcept = default;
    explicit stupid(std::ostream& out) noexcept : out_(&out), enabled_(true) {}
    stupid(const stupid&) = delete;
    stupid& operator=(const stupid&) = delete;

    // Failure leaves the previous sink intact. Directory creation belongs to
    // startup, not the logger; paths use native Unicode filesystem semantics.
    bool open(const std::filesystem::path& path) noexcept {
        try {
            auto file = std::make_unique<std::ofstream>(path, std::ios::app | std::ios::binary);
            if (!*file) { ++failures_; return false; }
            const std::lock_guard lock(mutex_);
            file_ = std::move(file);
            out_ = file_.get();
            enabled_ = true;
            tick_ = 0;
            return true;
        } catch (...) { ++failures_; return false; }
    }
    void close() noexcept {
        try {
            const std::lock_guard lock(mutex_);
            enabled_ = false;
            out_ = nullptr;
            file_.reset();
        } catch (...) { ++failures_; }
    }
    void add_ticks(std::size_t ticks) noexcept { tick_ += ticks; }
    std::size_t failures() const noexcept { return failures_.load(); }

    auto fatal(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::fatal>(*this, text, caller); }
    auto error(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::error>(*this, text, caller); }
    auto warning(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::warning>(*this, text, caller); }
    auto info(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::info>(*this, text, caller); }
    auto debug(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::debug>(*this, text, caller); }
    auto trace(std::string_view text, std::source_location caller = std::source_location::current()) noexcept { return entry<level::trace>(*this, text, caller); }
};
}

#ifdef _DEBUG
using logger_type = logger::stupid<logger::level::trace>;
#else
using logger_type = logger::stupid<logger::level::warning>;
#endif
extern logger_type lgr;
