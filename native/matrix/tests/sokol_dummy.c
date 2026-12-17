// Exercise the real render path against Sokol's validation backend in CPU tests.
#define SOKOL_DUMMY_BACKEND
#define SOKOL_TRACE_HOOKS
#define SOKOL_IMPL
#include <sokol_gfx.h>
