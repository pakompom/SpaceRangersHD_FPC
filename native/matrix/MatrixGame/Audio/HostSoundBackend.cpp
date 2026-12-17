#include "HostSoundBackend.hpp"
#include <MatrixPlatform/Text.hpp>
#include <stdexcept>

namespace Matrix::Audio {
HostSoundBackend::HostSoundBackend(Callbacks callbacks) : callbacks_(callbacks) {
    if (!callbacks.create || !callbacks.destroy || !callbacks.play ||
        !callbacks.playing || !callbacks.volume || !callbacks.pan)
        throw std::invalid_argument("Incomplete host sound callbacks");
}
SoundHandle HostSoundBackend::create(std::wstring_view path, int group, bool loop) {
    if (path.find(L'\0') != std::wstring_view::npos) throw std::invalid_argument("Embedded null in host sound path");
    const auto units = Text::toUtf16(path);
    // The historical callback accepts mutable text. Lend a private, terminated
    // copy so an accidental host write cannot mutate a configuration string.
    std::basic_string<RobotChar> text(units.begin(), units.end());
    return callbacks_.create(text.data(), group, loop ? 1 : 0);
}
void HostSoundBackend::destroy(SoundHandle sound) noexcept { if (sound) callbacks_.destroy(sound); }
bool HostSoundBackend::play(SoundHandle sound) noexcept {
    if (!sound) return false;
    callbacks_.play(sound);
    return true;
}
bool HostSoundBackend::playing(SoundHandle sound) noexcept { return sound && callbacks_.playing(sound) != 0; }
void HostSoundBackend::volume(SoundHandle sound, float value) noexcept { if (sound) callbacks_.volume(sound, value); }
void HostSoundBackend::pan(SoundHandle sound, float value) noexcept { if (sound) callbacks_.pan(sound, value); }
}
