unit GameGPU;

{$MODE DELPHI}

interface

uses
  SDL2;

// FPC's native Windows linker imports DLL symbols directly. WebAssembly
// resolves the same functions from the host's static objects.
const
{$IFDEF WASI}
  GameGpuLibrary = 'env';
{$ELSEIF Defined(MSWINDOWS)}
  GameGpuLibrary = 'sr_gpu.dll';
{$ELSE}
  GameGpuLibrary = 'sr_gpu';
{$ENDIF}

// The C boundary uses 32-bit integers on every target. SDL owns the window,
// while the device and both render targets live in native/gpu.
function GpuWindowFlags: Integer; cdecl; external GameGpuLibrary name 'sr_gpu_window_flags';
function GpuBackend: PAnsiChar; cdecl; external GameGpuLibrary name 'sr_gpu_backend';
function GpuOpen(Window: PSDL_Window; VSync: Integer): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_open';
procedure GpuClose; cdecl; external GameGpuLibrary name 'sr_gpu_close';
function GpuVSync(Enabled: Integer): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_vsync';
function GpuReset: Integer; cdecl; external GameGpuLibrary name 'sr_gpu_reset';
function GpuLimit: Integer; cdecl; external GameGpuLibrary name 'sr_gpu_limit';
function GpuSamples(Requested: Integer): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_samples';
function GpuBlank: Integer; cdecl; external GameGpuLibrary name 'sr_gpu_blank';

function GpuResize(W, H, Preserve: Integer): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_resize';
procedure GpuClear(Color: Cardinal); cdecl; external GameGpuLibrary name 'sr_gpu_clear';
function GpuUpload(
    var Handle: Pointer;
    Format, W, H: Integer;
    Data: Pointer;
    Pitch: Integer
): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_upload';
procedure GpuDestroy(Handle: Pointer); cdecl; external GameGpuLibrary name 'sr_gpu_destroy';
function GpuTriangles(
    Vertices: Pointer;
    Count: Integer;
    Clip: PSDL_Rect;
    Texture: Pointer;
    Linear: Integer
): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_triangles';
function GpuPresent(
    constref Destination: TSDL_Rect;
    Gamma: PByte;
    Scene: Integer
): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_present';
function GpuCapture(ARGB: Pointer; W, H, Scene: Integer): Integer; cdecl; external GameGpuLibrary name 'sr_gpu_capture';
function GpuSceneTarget(W, H, Samples: Integer): Pointer; cdecl; external GameGpuLibrary name 'sr_gpu_scene_target';
procedure GpuReleaseScene; cdecl; external GameGpuLibrary name 'sr_gpu_release_scene';

implementation

end.
