#include <MatrixWindow/Window.hpp>
#include <MatrixPlatform/Text.hpp>
#include "Keys.hpp"
#include <SDL3/SDL.h>
#include <stdexcept>
#include <array>
#include <string_view>

namespace Matrix::Windowing {
namespace {
[[noreturn]] void fail(const char* operation) { throw std::runtime_error(std::string(operation) + ": " + SDL_GetError()); }
void mainThread() { if (!SDL_IsMainThread()) throw std::logic_error("Window operations require the main thread"); }
void utf8(const std::string& value) {
    if (value.find('\0') != std::string::npos) throw std::invalid_argument("NUL in window text");
    (void)Text::fromUtf8(value);
}
struct VideoLease {
    VideoLease() {
#ifdef __APPLE__
        mainThread();
#else
        if (SDL_WasInit(SDL_INIT_VIDEO)) mainThread();
#endif
        if (!SDL_InitSubSystem(SDL_INIT_VIDEO)) fail("Initialize window system");
    }
    ~VideoLease() { SDL_QuitSubSystem(SDL_INIT_VIDEO); }
};
struct Properties {
    SDL_PropertiesID id = SDL_CreateProperties();
    Properties() { if (!id) fail("Create window properties"); }
    ~Properties() { SDL_DestroyProperties(id); }
    void pointer(const char* name, void* value) { if (!SDL_SetPointerProperty(id, name, value)) fail("Set window property"); }
};
Input::Key button(Uint8 value) {
    switch (value) {
        case SDL_BUTTON_LEFT: return Input::MouseLeft;
        case SDL_BUTTON_RIGHT: return Input::MouseRight;
        case SDL_BUTTON_MIDDLE: return Input::MouseMiddle;
        case SDL_BUTTON_X1: return Input::MouseX1;
        case SDL_BUTTON_X2: return Input::MouseX2;
        default: return Input::Unknown;
    }
}
}
struct Window::Impl {
    VideoLease video;
    SDL_Window* window = nullptr;
    SDL_WindowID id = 0;
    bool ownSDLWindow = false;
    bool originalText = false, originalRelative = false;
    bool changedText = false, changedRelative = false;
    Input::State keys;
    std::array<Input::Key, SDL_SCANCODE_COUNT> physical{};
    std::array<unsigned, 256> references{};
    void clearInput() { keys.clear(); physical.fill(Input::Unknown); references.fill(0); }
    void attached() {
        if (!window) fail("Create or attach window");
        id = SDL_GetWindowID(window);
        if (!id) fail("Get window identity");
        originalText = SDL_TextInputActive(window);
        originalRelative = SDL_GetWindowRelativeMouseMode(window);
    }
    ~Impl() {
        if (!window) return;
        if (changedRelative) SDL_SetWindowRelativeMouseMode(window, originalRelative);
        if (changedText) {
            if (originalText) SDL_StartTextInput(window); else SDL_StopTextInput(window);
        }
        if (ownSDLWindow) SDL_DestroyWindow(window);
    }
};
Window::Window(const Options& options) {
    utf8(options.title);
    if (options.width <= 0 || options.height <= 0) throw std::invalid_argument("Invalid window dimensions");
    impl_ = std::make_unique<Impl>();
    const auto flags = SDL_WINDOW_HIGH_PIXEL_DENSITY | (options.hidden ? SDL_WINDOW_HIDDEN : 0) |
        (options.resizable ? SDL_WINDOW_RESIZABLE : 0);
    impl_->ownSDLWindow = true;
    impl_->window = SDL_CreateWindow(options.title.c_str(), options.width, options.height, flags);
    impl_->attached();
}
Window::Window(SDL_Window* borrowed) {
    if (!borrowed || !SDL_WasInit(SDL_INIT_VIDEO)) throw std::invalid_argument("Borrowing requires a live SDL window");
    impl_ = std::make_unique<Impl>();
    impl_->window = borrowed;
    impl_->attached();
}
Window::Window(const NativeHandle& borrowed) {
    if (!borrowed.window) throw std::invalid_argument("Null native window");
    impl_ = std::make_unique<Impl>();
    const std::string_view driver(SDL_GetCurrentVideoDriver());
    Properties props;
    if (borrowed.kind == NativeKind::Cocoa && driver == "cocoa") {
        props.pointer(SDL_PROP_WINDOW_CREATE_COCOA_WINDOW_POINTER, reinterpret_cast<void*>(borrowed.window));
        if (borrowed.view) props.pointer(SDL_PROP_WINDOW_CREATE_COCOA_VIEW_POINTER, borrowed.view);
    } else if (borrowed.kind == NativeKind::Win32 && driver == "windows") {
        props.pointer(SDL_PROP_WINDOW_CREATE_WIN32_HWND_POINTER, reinterpret_cast<void*>(borrowed.window));
    } else if (borrowed.kind == NativeKind::X11 && driver == "x11") {
        if (!SDL_SetNumberProperty(props.id, SDL_PROP_WINDOW_CREATE_X11_WINDOW_NUMBER, borrowed.window)) fail("Wrap X11 window");
    } else {
        // Wayland surfaces need display/role coordination with their host.
        // Borrow the host's SDL_Window there instead of changing global SDL properties.
        throw std::invalid_argument("Native window kind is unsupported by the current video driver");
    }
    if (!SDL_SetBooleanProperty(props.id, SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true)) fail("Set external graphics ownership");
    impl_->ownSDLWindow = true; // SDL owns the wrapper, not the native window.
    impl_->window = SDL_CreateWindowWithProperties(props.id);
    impl_->attached();
}
Window::~Window() = default;
SDL_Window* Window::sdlWindow() const noexcept { return impl_->window; }
std::uint32_t Window::id() const noexcept { return impl_->id; }
const Input::State& Window::input() const noexcept { return impl_->keys; }
Metrics Window::metrics() const {
    mainThread();
    Metrics value;
    if (!SDL_GetWindowSize(impl_->window, &value.width, &value.height) ||
        !SDL_GetWindowSizeInPixels(impl_->window, &value.pixelWidth, &value.pixelHeight)) fail("Get window dimensions");
    return value;
}
NativeHandle Window::nativeHandle() const {
    mainThread();
    const auto props = SDL_GetWindowProperties(impl_->window);
    if (!props) fail("Get native window");
    const auto pointer = [&](const char* name) { return SDL_GetPointerProperty(props, name, nullptr); };
    const std::string_view driver(SDL_GetCurrentVideoDriver());
    if (driver == "cocoa") return {NativeKind::Cocoa, reinterpret_cast<std::uintptr_t>(pointer(SDL_PROP_WINDOW_COCOA_WINDOW_POINTER)), nullptr, nullptr};
    if (driver == "windows") return {NativeKind::Win32, reinterpret_cast<std::uintptr_t>(pointer(SDL_PROP_WINDOW_WIN32_HWND_POINTER))};
    if (driver == "x11") return {NativeKind::X11, static_cast<std::uintptr_t>(SDL_GetNumberProperty(props, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0)), pointer(SDL_PROP_WINDOW_X11_DISPLAY_POINTER)};
    if (driver == "wayland") return {NativeKind::Wayland, reinterpret_cast<std::uintptr_t>(pointer(SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER)), pointer(SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER)};
    return {};
}
void Window::setTitle(const std::string& title) {
    mainThread(); utf8(title);
    if (!SDL_SetWindowTitle(impl_->window, title.c_str())) fail("Set window title");
}
void Window::setSize(int width, int height) {
    mainThread();
    if (width <= 0 || height <= 0) throw std::invalid_argument("Invalid window dimensions");
    if (!SDL_SetWindowSize(impl_->window, width, height)) fail("Resize window");
}
void Window::show() { mainThread(); if (!SDL_ShowWindow(impl_->window)) fail("Show window"); }
void Window::textInput(bool enabled) {
    mainThread();
    if (!(enabled ? SDL_StartTextInput(impl_->window) : SDL_StopTextInput(impl_->window))) fail("Change text input mode");
    impl_->changedText = true;
}
void Window::relativeMouse(bool enabled) {
    mainThread();
    if (!SDL_SetWindowRelativeMouseMode(impl_->window, enabled)) fail("Change relative mouse mode");
    impl_->changedRelative = true;
}
std::optional<Event> Window::translate(const SDL_Event& event) {
    mainThread();
    if (SDL_GetWindowFromEvent(&event) != impl_->window) return std::nullopt;
    switch (event.type) {
        case SDL_EVENT_KEY_DOWN: case SDL_EVENT_KEY_UP: {
            auto key = translateKey(event.key.key, event.key.scancode);
            const bool down = event.type == SDL_EVENT_KEY_DOWN;
            const int scan = event.key.scancode;
            if (scan > SDL_SCANCODE_UNKNOWN && scan < SDL_SCANCODE_COUNT) {
                auto& previous = impl_->physical[scan];
                if (previous != Input::Unknown) key = previous; // layout may change while held
                if (key == Input::Unknown) return std::nullopt;
                if (down && previous == Input::Unknown) { previous = key; ++impl_->references[key]; }
                if (!down && previous != Input::Unknown) { --impl_->references[key]; previous = Input::Unknown; }
                impl_->keys.set(key, impl_->references[key] != 0);
            } else {
                if (key == Input::Unknown) return std::nullopt;
                impl_->keys.set(key, down);
            }
            // Multiple physical keys can share a binding (Return/keypad Enter).
            // Release that binding only when its final physical key is up.
            if (!down && impl_->keys.pressed(key)) return std::nullopt;
            return KeyEvent{key, down, event.key.repeat};
        }
        case SDL_EVENT_TEXT_INPUT: return TextEvent{event.text.text ? event.text.text : ""};
        case SDL_EVENT_TEXT_EDITING: return CompositionEvent{event.edit.text ? event.edit.text : "", event.edit.start, event.edit.length};
        case SDL_EVENT_MOUSE_MOTION: return MotionEvent{event.motion.x, event.motion.y, event.motion.xrel, event.motion.yrel};
        case SDL_EVENT_MOUSE_BUTTON_DOWN: case SDL_EVENT_MOUSE_BUTTON_UP: {
            const auto key = button(event.button.button);
            if (key == Input::Unknown) return std::nullopt;
            const bool down = event.type == SDL_EVENT_MOUSE_BUTTON_DOWN;
            impl_->keys.set(key, down);
            return ButtonEvent{key, down, event.button.clicks, event.button.x, event.button.y};
        }
        case SDL_EVENT_MOUSE_WHEEL: {
            const float direction = event.wheel.direction == SDL_MOUSEWHEEL_FLIPPED ? -1.f : 1.f;
            return WheelEvent{event.wheel.x * direction, event.wheel.y * direction, event.wheel.mouse_x, event.wheel.mouse_y};
        }
        case SDL_EVENT_WINDOW_FOCUS_LOST:
            impl_->clearInput();
            if (impl_->changedRelative) relativeMouse(false);
            return FocusEvent{false};
        case SDL_EVENT_WINDOW_FOCUS_GAINED: return FocusEvent{true};
        case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
            impl_->clearInput();
            if (impl_->changedRelative) relativeMouse(false);
            return CloseEvent{};
        case SDL_EVENT_WINDOW_RESIZED: case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
        case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED: return ResizeEvent{metrics()};
        default: return std::nullopt;
    }
}
}
