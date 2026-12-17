#pragma once
#include <MatrixPlatform/Input.hpp>
#include <memory>
#include <optional>
#include <string>
#include <variant>

struct SDL_Window;
union SDL_Event;

namespace Matrix::Windowing {
struct Metrics {
    int width{}, height{}, pixelWidth{}, pixelHeight{};
    float scaleX() const noexcept { return width > 0 ? float(pixelWidth) / width : 1; }
    float scaleY() const noexcept { return height > 0 ? float(pixelHeight) / height : 1; }
};
struct KeyEvent { Input::Key key; bool down, repeat; };
struct TextEvent { std::string utf8; };
struct CompositionEvent { std::string utf8; int start, length; }; // ranges in Unicode characters
struct MotionEvent { float x, y, dx, dy; }; // window coordinates, before pixel scaling
struct ButtonEvent { Input::Key button; bool down; unsigned clicks; float x, y; };
struct WheelEvent { float x, y, mouseX, mouseY; }; // fractional wheel steps, normalized direction
struct FocusEvent { bool focused; };
struct ResizeEvent { Metrics size; };
struct CloseEvent {};
using Event = std::variant<KeyEvent, TextEvent, CompositionEvent, MotionEvent, ButtonEvent,
                           WheelEvent, FocusEvent, ResizeEvent, CloseEvent>;

struct Options {
    std::string title = "Matrix Game";
    int width = 960, height = 640;
    bool hidden = false;
    bool resizable = true;
};
enum class NativeKind { Unknown, Cocoa, Win32, X11, Wayland };
struct NativeHandle {
    NativeKind kind = NativeKind::Unknown;
    std::uintptr_t window = 0; // NSWindow*, HWND, XID, or wl_surface*
    void* display = nullptr;
    void* view = nullptr; // optional Cocoa NSView*
};

// Main-thread-only. Each instance owns one reference to SDL's video subsystem;
// it never calls SDL_Quit, installs an event filter, or drains the host queue.
// Borrowed/native host windows must outlive this object. Input mode changes are
// restored on detach; only an Options-created window owns its native window.
class Window {
public:
    explicit Window(const Options& options);
    explicit Window(SDL_Window* borrowed);
    explicit Window(const NativeHandle& borrowed);
    ~Window();
    Window(const Window&) = delete;
    Window& operator=(const Window&) = delete;
    Window(Window&&) = delete;
    Window& operator=(Window&&) = delete;
    SDL_Window* sdlWindow() const noexcept;
    std::uint32_t id() const noexcept;
    Metrics metrics() const;
    NativeHandle nativeHandle() const;
    const Input::State& input() const noexcept;
    void setTitle(const std::string& utf8);
    void setSize(int width, int height);
    void show();
    void textInput(bool enabled);
    void relativeMouse(bool enabled);
    // Called by the application's/host's event loop. Unrelated window events
    // and process-wide quit events are left to that caller.
    std::optional<Event> translate(const SDL_Event& event);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
}
