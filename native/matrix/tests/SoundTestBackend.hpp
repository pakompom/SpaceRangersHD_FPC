#pragma once
#include "SoundBackend.hpp"
#include <map>
#include <vector>
#include <string>
#include <utility>

struct SoundTestBackend final : Matrix::Audio::SoundBackend {
    struct Record { std::wstring path; int group; bool loop; bool playing = false; float volume = 0, pan = 0; };
    std::map<Matrix::Audio::SoundHandle, Record> records;
    std::vector<Matrix::Audio::SoundHandle> destroyed;
    Matrix::Audio::SoundHandle next = sizeof(void*) == 8 ? static_cast<std::uintptr_t>(0x1234567800000001ULL) : 1;
    bool failCreate = false, failPlay = false;
    bool badHandle = false;
    Matrix::Audio::SoundHandle create(std::wstring_view path, int group, bool loop) override {
        if (failCreate) return 0;
        const auto handle = next++;
        records.emplace(handle, Record{std::wstring(path), group, loop});
        return handle;
    }
    void destroy(Matrix::Audio::SoundHandle sound) noexcept override {
        if (!sound || records.erase(sound) != 1) badHandle = true;
        destroyed.push_back(sound);
    }
    bool play(Matrix::Audio::SoundHandle sound) noexcept override {
        const auto it = records.find(sound);
        if (it == records.end()) { badHandle = true; return false; }
        it->second.playing = !failPlay;
        return !failPlay;
    }
    bool playing(Matrix::Audio::SoundHandle sound) noexcept override {
        const auto it = records.find(sound);
        if (it == records.end()) { badHandle = true; return false; }
        return it->second.playing;
    }
    void volume(Matrix::Audio::SoundHandle sound, float value) noexcept override {
        const auto it = records.find(sound);
        if (it == records.end()) badHandle = true; else it->second.volume = value;
    }
    void pan(Matrix::Audio::SoundHandle sound, float value) noexcept override {
        const auto it = records.find(sound);
        if (it == records.end()) badHandle = true; else it->second.pan = value;
    }
};
