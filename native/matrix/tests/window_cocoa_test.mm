#include "Test.hpp"
#include <MatrixWindow/Window.hpp>
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#import <Cocoa/Cocoa.h>

@interface MatrixTestDelegate : NSObject <NSWindowDelegate, NSApplicationDelegate>
@end
@implementation MatrixTestDelegate
@end

int main(int, char**) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        MatrixTestDelegate* delegate = [MatrixTestDelegate new];
        [NSApp setDelegate:delegate];
        NSWindow* host = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 240)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
        [host setReleasedWhenClosed:NO];
        [host setTitle:@"Native host window"];
        [host setDelegate:delegate];
        NSView* originalView = [host contentView];
        for (int iteration = 0; iteration < 2; ++iteration) {
            std::uint32_t id;
            {
                Matrix::Windowing::NativeHandle handle;
                handle.kind = Matrix::Windowing::NativeKind::Cocoa;
                handle.window = reinterpret_cast<std::uintptr_t>((__bridge void*)host);
                Matrix::Windowing::Window borrowed(handle);
                id = borrowed.id();
                CHECK(borrowed.nativeHandle().window == handle.window);
                CHECK(SDL_GetWindowFlags(borrowed.sdlWindow()) & SDL_WINDOW_EXTERNAL);
                borrowed.textInput(true);
                CHECK([host contentView] == originalView);
            }
            CHECK(SDL_GetWindowFromID(id) == nullptr);
            CHECK([host contentView] == originalView && [originalView window] == host);
            CHECK([host delegate] == delegate && [NSApp delegate] == delegate);
            CHECK([[host title] isEqualToString:@"Native host window"]);
            [host setContentSize:NSMakeSize(400, 300)];
            CHECK([originalView frame].size.width == 400);
        }
        [host close];
        [NSApp setDelegate:nil];
    }
}
