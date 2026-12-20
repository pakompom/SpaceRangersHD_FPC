unit GameGraphics;

{$MODE delphi}
{$POINTERMATH ON}

interface

uses
  Types,
  GameWindow,
  SDL2;

type
  TGameGamma = array[0..255] of Byte;

  TGameDisplayMode = record
    Width, Height: Cardinal;
  end;
  TGameDisplayModes = array of TGameDisplayMode;

  // One deadline for all screens sharing the display. A zero rate leaves
  // presentation to the host (vsync or browser) or explicitly uncapped.
  TFramePacer = record
  private
    FFrequency, FDeadline, FRemainder: QWord;
    FRate: Cardinal;
  public
    procedure Configure(Frequency: QWord; Rate: Cardinal);
    function TryBegin(Now: QWord): Boolean;
    function WaitMs(Now: QWord): Cardinal;
  end;

  // Matches sr_format. The streaming variant keeps the same alpha and byte order.
  TGamePixelFormat = (pfRGB565, pfXRGB8888, pfARGB8888, pfStreamARGB8888);
  TGamePixels = record
    Bits: Pointer;
    Pitch: Integer;
  end;

  // Shared by the asset cache and controls. CPU pixels survive renderer loss.
  IGameImage = interface
    function GetWidth: Integer;
    function GetHeight: Integer;
    function GetPitch: Integer;
    function GetFormat: TGamePixelFormat;
    procedure Lock(out Data: TGamePixels; ReadOnly: Boolean = False);
    procedure Unlock;
    function PrepareTexture: Pointer;
    property Width: Integer read GetWidth;
    property Height: Integer read GetHeight;
    property Pitch: Integer read GetPitch;
    property Format: TGamePixelFormat read GetFormat;
  end;

  TScreenVertexGR = packed record
    X, Y: Single;
    Color: Cardinal;
    U, V: Single;
  end;
  // gpImage is a full texture on an axis-aligned quad, optionally mirrored.
  TGamePrimitive = (gpPoints, gpLineStrip, gpTriangles, gpQuad, gpImage);

  TGameGraphicsTransform = record
    ScaleX, ScaleY, OffsetX, OffsetY: Single;
    PixelAligned: Boolean;
  end;

  TGameRenderer = class
  private
    type
      TGammaPass = record
        Mode: Integer;
        Value, Alpha: Byte;
      end;
  private
    FWidth, FHeight, RasterWidth, RasterHeight: Integer;
    RasterScaleX, RasterScaleY: Single;
    TargetGeneration, DisplayGeneration: LongInt;
    Screen, GammaTexture: PSDL_Texture;
    Accelerated: Boolean;
    Gamma: TGameGamma;
    GammaPasses: array of TGammaPass;
    GammaPixels: array of Cardinal;
    SoftwareGamma: Boolean;
    procedure ResizeScreen;
    procedure BindScreen;
    function RasterTransform: TGameGraphicsTransform;
    function AdjustedScreen: PSDL_Texture;
  public
    constructor Create(Width, Height: Integer);
    destructor Destroy; override;
    procedure Reset(Width, Height: Integer);
    procedure PrepareTarget;
    procedure BeginFrame;
    procedure Clear(Color: Cardinal);
    procedure Draw(
        Primitive: TGamePrimitive;
        const Vertices: array of TScreenVertexGR;
        ClipRect: PRect;
        const Texture: IGameImage = nil;
        LinearFilter: Boolean = True
    );
    procedure Present;
    procedure SetBrightnessContrast(Brightness, Contrast: Single);
    function CreateTexture(Width, Height: Integer; Format: TGamePixelFormat): IGameImage;
    function CaptureScreen(NativeResolution: Boolean): IGameImage;
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
  end;

function GetGameDesktopMode(out Mode: TGameDisplayMode): Boolean;
function GetGameDisplayModes: TGameDisplayModes;
function GetGameTextureLimits: TPoint;
function GameSampleCount(Requested: Integer): Integer;

{$IFDEF MATRIX_HOSTED}
// A depth-backed scene shares the device and presentation path with the
// 2D screen. Input and presentation use the same display snapshot.
type
  TGameScene = record
  private
    Gamma: TGameGamma;
    LastBrightness, LastContrast: Single;
    PreviousVSync: Boolean;
  public
    Presentation: TGamePresentation;
    function BeginFrame(W, H, Samples: Integer; VSync: Boolean): Pointer;
    procedure Present(Brightness, Contrast: Single);
    function Capture: IGameImage;
    procedure Close;
  end;

var
  GameScene: TGameScene;
{$ENDIF}

const
  GameGraphicsIdentityTransform: TGameGraphicsTransform = (ScaleX: 1; ScaleY: 1; OffsetX: 0; OffsetY: 0; PixelAligned: False);
var
  GameGraphicsTransform: TGameGraphicsTransform;

implementation

uses
{$IFDEF MATRIX_HOSTED}
  GameGPU,
{$ENDIF}
  GameDiagnostics,
  GameSDLDiagnostics,
  Classes,
  Math,
  SysUtils;

type
  TGameImage = class(TInterfacedObject, IGameImage)
  private
    Width, Height, Pitch: Integer;
    Format: TGamePixelFormat;
    Pixels: Pointer;
    Handle: Pointer;
{$IFDEF MATRIX_HOSTED}
    NativeHandle: Boolean;
{$ENDIF}
    Generation: LongInt;
    Dirty, Locked: Boolean;
    function GetWidth: Integer;
    function GetHeight: Integer;
    function GetPitch: Integer;
    function GetFormat: TGamePixelFormat;
    procedure Lock(out Data: TGamePixels; ReadOnly: Boolean);
    procedure Unlock;
    function PrepareTexture: Pointer;
  public
    constructor Create(W, H: Integer; PixelFormat: TGamePixelFormat);
    destructor Destroy; override;
  end;

var
  RetiredTextures: TThreadList;
{$IFDEF MATRIX_HOSTED}
  RetiredGameImages: TThreadList;
{$ENDIF}

procedure TFramePacer.Configure(Frequency: QWord; Rate: Cardinal);
begin
  FFrequency := Frequency;
  FRate := Min(Frequency, QWord(Rate));
  FDeadline := 0;
  FRemainder := 0;
end;

function TFramePacer.TryBegin(Now: QWord): Boolean;
begin
  if FRate = 0 then
    Exit(True);
  if Now < FDeadline then
    Exit(False);
  // Carry fractional ticks and ordinary wake-up lateness into the next
  // interval. After a missed frame, start fresh instead of presenting a burst.
  if (FDeadline = 0) or (Now - FDeadline >= FFrequency div FRate) then
  begin
    FDeadline := Now;
    FRemainder := 0;
  end;
  Inc(FRemainder, FFrequency);
  Inc(FDeadline, FRemainder div FRate);
  FRemainder := FRemainder mod FRate;
  Result := True;
end;

function TFramePacer.WaitMs(Now: QWord): Cardinal;
begin
  if Now >= FDeadline then
    Exit(0);
  // SDL waits in whole milliseconds. Round up, then recheck after any event.
  Result := ((FDeadline - Now) * 1000 + FFrequency - 1) div FFrequency;
end;

procedure CollectTextures;

  procedure Collect(Queue: TThreadList; Native: Boolean);
  var
    Items: TList;
    Index: Integer;
  begin
    Items := Queue.LockList;
    try
      for Index := 0 to Items.Count - 1 do
{$IFDEF MATRIX_HOSTED}
        if Native then
          GpuDestroy(Items[Index])
        else
{$ENDIF}
          SDL_DestroyTexture(Items[Index]);
      Items.Clear;
    finally
      Queue.UnlockList;
    end;
  end;

begin
  Collect(RetiredTextures, False);
{$IFDEF MATRIX_HOSTED}
  Collect(RetiredGameImages, True);
{$ENDIF}
end;

function ColorValue(Color: Cardinal): TSDL_Color;
begin
  Result.R := Color shr 16;
  Result.G := Color shr 8;
  Result.B := Color;
  Result.A := Color shr 24;
end;

procedure RestoreTextureBinding(Texture: PSDL_Texture; PreserveFailure: Boolean);
begin
  try
    CheckGameSDL(SDL_GL_UnbindTexture(Texture), 'SDL_GL_UnbindTexture');
  except
    if not PreserveFailure then
      raise;
    LogCurrentGameException('video', 'Secondary failure restoring OpenGL texture binding');
  end;
end;

procedure SetTextureSampling(Texture: PSDL_Texture; Mode: Integer);
var
  Previous: Integer;
  Info: TSDL_RendererInfo;
  OpenGL, Completed: Boolean;
begin
  CheckGameSDL(SDL_GetTextureScaleMode(Texture, Previous), 'SDL_GetTextureScaleMode');
  if Previous = Mode then
    Exit;
  CheckGameSDL(SDL_GetRendererInfo(GameSDLRenderer, Info), 'SDL_GetRendererInfo');
  OpenGL := Pos('opengl', string(Info.Name)) = 1;
  // Sampling is texture state. SDL's GL bind flushes pending uses of this
  // texture and activates its context, leaving unrelated draws batched.
  if OpenGL then
    CheckGameSDL(SDL_GL_BindTexture(Texture, nil, nil), 'SDL_GL_BindTexture')
  else
    CheckGameSDL(SDL_RenderFlush(GameSDLRenderer), 'SDL_RenderFlush');
  Completed := False;
  try
    CheckGameSDL(SDL_SetTextureScaleMode(Texture, Mode), 'SDL_SetTextureScaleMode');
    Completed := True;
  finally
    if OpenGL then
      RestoreTextureBinding(Texture, not Completed);
  end;
end;

procedure CheckSize(W, H: Integer);
begin
  if (W <= 0) or (H <= 0) or (W > 16384) or (H > 16384) then
    raise Exception.CreateFmt('Invalid image dimensions %dx%d', [W, H]);
end;

constructor TGameImage.Create(W, H: Integer; PixelFormat: TGamePixelFormat);
begin
  inherited Create;
  CheckSize(W, H);
  Width := W;
  Height := H;
  Format := PixelFormat;
  if Format = pfRGB565 then
    Pitch := (W * 2 + 3) and not 3
  else
    Pitch := W * 4;
  Pixels := AllocMem(SizeUInt(Pitch) * H);
end;

destructor TGameImage.Destroy;
begin
  // Cache eviction may run on a worker. Retire handles on the render thread.
  if Handle <> nil then
{$IFDEF MATRIX_HOSTED}
    if NativeHandle then
      RetiredGameImages.Add(Handle)
    else
{$ENDIF}
      RetiredTextures.Add(Handle);
  FreeMem(Pixels);
  inherited Destroy;
end;

function TGameImage.GetWidth: Integer;
begin
  Result := Width;
end;

function TGameImage.GetHeight: Integer;
begin
  Result := Height;
end;

function TGameImage.GetPitch: Integer;
begin
  Result := Pitch;
end;

function TGameImage.GetFormat: TGamePixelFormat;
begin
  Result := Format;
end;

procedure TGameImage.Lock(out Data: TGamePixels; ReadOnly: Boolean);
begin
  if Locked then
    raise Exception.Create('Image pixels already locked');
  Data.Bits := Pixels;
  Data.Pitch := Pitch;
  Locked := True;
  Dirty := Dirty or not ReadOnly;
end;

procedure TGameImage.Unlock;
begin
  if not Locked then
    raise Exception.Create('Image pixels already unlocked');
  Locked := False;
end;

function TGameImage.PrepareTexture: Pointer;
const
  // Video's unused high byte must not become transparency.
  Formats: array[TGamePixelFormat] of Cardinal =
      (SDL_PIXELFORMAT_RGB565, SDL_PIXELFORMAT_XRGB8888, SDL_PIXELFORMAT_ARGB8888, SDL_PIXELFORMAT_ARGB8888);
begin
  if Locked then
    raise Exception.Create('Cannot draw an image while editing its pixels');
{$IFDEF MATRIX_HOSTED}
  if NativeHandle <> GameGpuActive then
  begin
    if NativeHandle then
      GpuDestroy(Handle);
    // SDL_DestroyRenderer owns any remaining textures from its device.
    Handle := nil;
    NativeHandle := GameGpuActive;
  end;
  if NativeHandle then
  begin
    if Dirty or (Handle = nil) or (Generation <> GameGpuGeneration) then
    begin
      CheckGameSDL(GpuUpload(Handle, Ord(Format), Width, Height, Pixels, Pitch), 'Uploading game image');
      Generation := GameGpuGeneration;
      Dirty := False;
    end;
    Exit(Handle);
  end;
{$ENDIF}
  if (Handle = nil) or (Generation <> GameTextureGeneration) then
  begin
    SDL_DestroyTexture(Handle);
    Handle := SDL_CreateTexture(GameSDLRenderer, Formats[Format], SDL_TEXTUREACCESS_STATIC, Width, Height);
    if Handle = nil then
      RaiseGameSDLError(SysUtils.Format('SDL_CreateTexture(image %dx%d, format=$%s)', [Width, Height, IntToHex(Formats[Format], 8)]));
    Generation := GameTextureGeneration;
    Dirty := True;
    CheckGameSDL(SDL_SetTextureBlendMode(Handle, SDL_BLENDMODE_BLEND), 'SDL_SetTextureBlendMode');
  end;
  if Dirty then
  begin
    CheckGameSDL(SDL_UpdateTexture(Handle, nil, Pixels, Pitch), 'SDL_UpdateTexture');
    Dirty := False;
  end;
  Result := Handle;
end;

function TGameRenderer.CreateTexture(Width, Height: Integer; Format: TGamePixelFormat): IGameImage;
begin
  Result := TGameImage.Create(Width, Height, Format);
end;

constructor TGameRenderer.Create(Width, Height: Integer);
var
  I: Integer;
begin
  inherited Create;
  for I := 0 to High(Gamma) do
    Gamma[I] := I;
  Reset(Width, Height);
end;

destructor TGameRenderer.Destroy;
begin
  SDL_DestroyTexture(GammaTexture);
  SDL_DestroyTexture(Screen);
  CollectTextures;
  inherited Destroy;
end;

procedure TGameRenderer.Reset(Width, Height: Integer);
begin
  CheckSize(Width, Height);
  GameGraphicsTransform := GameGraphicsIdentityTransform;
  FWidth := Width;
  FHeight := Height;
  RasterWidth := 0;
  RasterHeight := 0;
  SDL_DestroyTexture(Screen);
  Screen := nil;
  ResizeScreen;
end;

procedure TGameRenderer.BindScreen;
begin
  CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, Screen), 'SDL_SetRenderTarget(screen)');
  CheckGameSDL(SDL_RenderSetLogicalSize(GameSDLRenderer, 0, 0), 'SDL_RenderSetLogicalSize');
end;

procedure TGameRenderer.ResizeScreen;
var
  W, H: Integer;
  Viewport: TRect;
  Info: TSDL_RendererInfo;
  Scale: Double;
  Previous: PSDL_Texture;
  Allocated: Boolean;
  Generation: LongInt;

  function AllocateScreen: Boolean;
  begin
{$IFDEF MATRIX_HOSTED}
    if GameGpuActive then
      Exit(GpuResize(W, H, Ord((RasterWidth > 0) and (TargetGeneration = GameTargetGeneration))) = 0);
{$ENDIF}
    Screen := SDL_CreateTexture(GameSDLRenderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET, W, H);
    Result := Screen <> nil;
  end;

begin
  // Keep any reset or resize that arrives during allocation pending.
  Generation := GameTargetGeneration;
  DisplayGeneration := GameDisplayGeneration;
  W := FWidth;
  H := FHeight;
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
  begin
    PrepareGameDevice;
    Accelerated := True;
    Info.MaxTextureWidth := GpuLimit;
    Info.MaxTextureHeight := Info.MaxTextureWidth;
  end
  else
{$ENDIF}
  begin
    CheckGameSDL(SDL_GetRendererInfo(GameSDLRenderer, Info), 'SDL_GetRendererInfo');
    Accelerated := Info.Flags and SDL_RENDERER_ACCELERATED <> 0;
  end;
  if GameWindowUsesNativeRaster and Accelerated then
  begin
    // Match the input viewport, subject to the driver's limits and 64 MiB.
    Viewport := GetGamePresentationRect(W, H);
    W := Viewport.Right - Viewport.Left;
    H := Viewport.Bottom - Viewport.Top;
    Scale := Min(1.0, Sqrt((16.0 * 1024 * 1024) / (Double(W) * H)));
    if Info.MaxTextureWidth > 0 then
      Scale := Min(Scale, Info.MaxTextureWidth / W);
    if Info.MaxTextureHeight > 0 then
      Scale := Min(Scale, Info.MaxTextureHeight / H);
    W := Max(1, Floor(W * Scale));
    H := Max(1, Floor(H * Scale));
  end;
  if (W = RasterWidth) and (H = RasterHeight) and (TargetGeneration = GameTargetGeneration) then
    Exit;
  Previous := Screen;
  Allocated := AllocateScreen;
  if not Allocated and ((W > FWidth) or (H > FHeight)) then
  begin
    LogGameMessage(gllWarning, 'video', 'Cannot allocate native screen, using logical resolution: ' + GameSDLErrorMessage);
    W := FWidth;
    H := FHeight;
    Allocated := AllocateScreen;
  end;
  if not Allocated then
  begin
    Screen := Previous;
    RaiseGameSDLError(Format('Allocating screen %dx%d', [W, H]));
  end;
  RasterWidth := W;
  RasterHeight := H;
  RasterScaleX := W / FWidth;
  RasterScaleY := H / FHeight;
  TargetGeneration := Generation;
  if GameGpuActive then
    Exit;
  SDL_DestroyTexture(GammaTexture);
  GammaTexture := nil;
  try
    BindScreen;
    if Previous = nil then
      Clear(0)
    else
    begin
      // Incremental draws can follow a resize before the next full repaint.
      CheckGameSDL(SDL_SetTextureBlendMode(Previous, SDL_BLENDMODE_NONE), 'SDL_SetTextureBlendMode');
      SetTextureSampling(Previous, SDL_ScaleModeLinear);
      CheckGameSDL(SDL_RenderCopy(GameSDLRenderer, Previous, nil, nil), 'SDL_RenderCopy(resize)');
    end;
  finally
    SDL_DestroyTexture(Previous);
  end;
end;

procedure TGameRenderer.PrepareTarget;
begin
  // Device loss can happen inside Present. Never rebind a lost target.
  if TargetGeneration <> GameTargetGeneration then
  begin
    if not GameGpuActive then
    begin
      CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, nil), 'SDL_SetRenderTarget(reset)');
      SDL_DestroyTexture(Screen);
      Screen := nil;
    end;
    ResizeScreen;
  end;
end;

procedure TGameRenderer.BeginFrame;
begin
  PrepareTarget;
  if GameWindowUsesNativeRaster and (DisplayGeneration <> GameDisplayGeneration) then
    ResizeScreen;
end;

procedure TGameRenderer.Clear(Color: Cardinal);
begin
  PrepareTarget;
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
  begin
    GpuClear(Color);
    Exit;
  end;
{$ENDIF}
  CheckGameSDL(
      SDL_SetRenderDrawColor(GameSDLRenderer, Byte(Color shr 16), Byte(Color shr 8), Byte(Color), Byte(Color shr 24)),
      'SDL_SetRenderDrawColor'
  );
  CheckGameSDL(SDL_RenderClear(GameSDLRenderer), 'SDL_RenderClear');
end;

{$IFDEF MATRIX_HOSTED}
function CaptureGameTarget(W, H: Integer; Scene: Boolean): IGameImage;
var
  Snapshot: TGameImage;
begin
  Snapshot := TGameImage.Create(W, H, pfARGB8888);
  Result := Snapshot;
  CheckGameSDL(GpuCapture(Snapshot.Pixels, W, H, Ord(Scene)), 'Capturing game screen');
end;
{$ENDIF}

function TGameRenderer.CaptureScreen(NativeResolution: Boolean): IGameImage;
var
  W, H: Integer;
  Readback: PSDL_Texture;
  Snapshot: TGameImage;
  Pixel: PCardinal;
  I: Integer;
begin
  PrepareTarget;
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
  begin
    if NativeResolution then
      Exit(CaptureGameTarget(RasterWidth, RasterHeight, False));
    Exit(CaptureGameTarget(FWidth, FHeight, False));
  end;
{$ENDIF}
  W := RasterWidth;
  H := RasterHeight;
  Readback := nil;
  if not NativeResolution and ((W <> FWidth) or (H <> FHeight)) then
  begin
    W := FWidth;
    H := FHeight;
    Readback := SDL_CreateTexture(GameSDLRenderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET, W, H);
    if Readback = nil then
      RaiseGameSDLError(Format('SDL_CreateTexture(readback %dx%d)', [W, H]));
  end;
  try
    if Readback <> nil then
    begin
      CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, Readback), 'SDL_SetRenderTarget(readback)');
      CheckGameSDL(SDL_RenderSetClipRect(GameSDLRenderer, nil), 'SDL_RenderSetClipRect');
      CheckGameSDL(SDL_SetTextureBlendMode(Screen, SDL_BLENDMODE_NONE), 'SDL_SetTextureBlendMode');
      SetTextureSampling(Screen, SDL_ScaleModeLinear);
      CheckGameSDL(SDL_RenderCopy(GameSDLRenderer, Screen, nil, nil), 'SDL_RenderCopy(readback)');
    end;
    Snapshot := TGameImage.Create(W, H, pfARGB8888);
    Result := Snapshot;
    CheckGameSDL(
        SDL_RenderReadPixels(GameSDLRenderer, nil, SDL_PIXELFORMAT_ARGB8888, Snapshot.Pixels, Snapshot.Pitch),
        'SDL_RenderReadPixels'
    );
  finally
    if Readback <> nil then
      try
        BindScreen;
      finally
        SDL_DestroyTexture(Readback);
      end;
  end;
  Pixel := Snapshot.Pixels;
  for I := 1 to W * H do
  begin
    Pixel^ := Pixel^ or $FF000000;
    Inc(Pixel);
  end;
end;

function TGameRenderer.RasterTransform: TGameGraphicsTransform;
begin
  Result.ScaleX := RasterScaleX * GameGraphicsTransform.ScaleX;
  Result.ScaleY := RasterScaleY * GameGraphicsTransform.ScaleY;
  Result.OffsetX := GameGraphicsTransform.OffsetX * RasterScaleX;
  Result.OffsetY := GameGraphicsTransform.OffsetY * RasterScaleY;
  // Never adjust the rendering transform independently of hit testing. Nearest
  // sampling is valid only when this supplied mapping is already pixel-aligned.
  Result.PixelAligned :=
      GameGraphicsTransform.PixelAligned
          and (Result.ScaleX >= 1)
          and (Result.ScaleY >= 1)
          and (Result.ScaleX = Round(Result.ScaleX))
          and (Result.ScaleY = Round(Result.ScaleY))
          and (Result.OffsetX = Round(Result.OffsetX))
          and (Result.OffsetY = Round(Result.OffsetY));
end;

function RasterClipRect(const Rect: TRect; const Transform: TGameGraphicsTransform): TSDL_Rect;

  function PixelEdge(Coordinate: Integer; Scale, Offset: Single): Integer;
  var
    Edge: Single;
  begin
    // Match the float vertices and half-open pixel-center coverage. Round's
    // ties-to-even rule can clip away a shared edge and leave a one-pixel gap.
    Edge := Coordinate * Scale + Offset;
    Result := Ceil(Edge - 0.5);
  end;

begin
  Result.X := PixelEdge(Rect.Left, Transform.ScaleX, Transform.OffsetX);
  Result.Y := PixelEdge(Rect.Top, Transform.ScaleY, Transform.OffsetY);
  Result.W := PixelEdge(Rect.Right, Transform.ScaleX, Transform.OffsetX) - Result.X;
  Result.H := PixelEdge(Rect.Bottom, Transform.ScaleY, Transform.OffsetY) - Result.Y;
end;

procedure TGameRenderer.Draw(
    Primitive: TGamePrimitive;
    const Vertices: array of TScreenVertexGR;
    ClipRect: PRect;
    const Texture: IGameImage;
    LinearFilter: Boolean
);
const
  QuadOrder: array[0..5] of Integer = (0, 1, 2, 0, 2, 3);
  // SDL's triangle blitter stores the last texel coordinate times the
  // triangle area in a signed int. End both sprite triangles at UV (0, 0).
  SpriteOrder: array[0..5] of Integer = (1, 2, 0, 2, 3, 0);
var
  Handle: PSDL_Texture;
  Transform: TGameGraphicsTransform;
  Clip: TSDL_Rect;
  Unscaled: Boolean;
  Small: array[0..5] of TSDL_Vertex;
  Large: array of TSDL_Vertex;
  Raster: ^TSDL_Vertex;
  I, Count: Integer;
  Filter: Integer;
  ClipPtr: PSDL_Rect;

  procedure Submit(Data: Pointer; N: Integer);
  begin
{$IFDEF MATRIX_HOSTED}
    if GameGpuActive then
      CheckGameSDL(GpuTriangles(Data, N, ClipPtr, Handle, Filter), 'Drawing game geometry')
    else
{$ENDIF}
      if N = 4 then
        CheckGameSDL(SDL_RenderGeometry(GameSDLRenderer, Handle, Data, N, @QuadOrder, 6), 'SDL_RenderGeometry')
      else
        CheckGameSDL(SDL_RenderGeometry(GameSDLRenderer, Handle, Data, N, nil, 0), 'SDL_RenderGeometry');
  end;

  function IsPixelAlignedQuad: Boolean;
  var
    J, Next: Integer;
  begin
    Result := False;
    if not Transform.PixelAligned or not (Primitive in [gpQuad, gpImage]) then
      Exit;
    // Keep linear filtering on rotated or skewed sprites even at integer zoom.
    for J := 0 to 3 do
    begin
      Next := (J + 1) mod 4;
      if (Raster[J].Position.X <> Round(Raster[J].Position.X))
          or (Raster[J].Position.Y <> Round(Raster[J].Position.Y))
          or ((Raster[J].Position.X <> Raster[Next].Position.X) and (Raster[J].Position.Y <> Raster[Next].Position.Y)) then
        Exit;
    end;
    Result := True;
  end;

  procedure SetColor(const C: TSDL_Color);
  begin
    CheckGameSDL(SDL_SetRenderDrawColor(GameSDLRenderer, C.R, C.G, C.B, C.A), 'SDL_SetRenderDrawColor');
  end;

  procedure CopyImage;
  var
    Dest: TSDL_Rect;
    Color: TSDL_Color;
    Flip: Integer;
  begin
    // SDL2-compat can miss SDL's rectangle fast path. Submit full-image
    // copies directly and snap both edges just like the clip rectangle.
    Dest.X := Ceil(Raster[0].Position.X - 0.5);
    Dest.Y := Ceil(Raster[0].Position.Y - 0.5);
    Dest.W := Ceil(Raster[2].Position.X - 0.5) - Dest.X;
    Dest.H := Ceil(Raster[2].Position.Y - 0.5) - Dest.Y;
    if (Dest.W <= 0) or (Dest.H <= 0) then
      Exit;
    Color := Raster[0].Color;
    CheckGameSDL(SDL_SetTextureColorMod(Handle, Color.R, Color.G, Color.B), 'SDL_SetTextureColorMod');
    CheckGameSDL(SDL_SetTextureAlphaMod(Handle, Color.A), 'SDL_SetTextureAlphaMod');
    Flip := Ord(Vertices[0].U = 1) * SDL_FLIP_HORIZONTAL;
    CheckGameSDL(SDL_RenderCopyEx(GameSDLRenderer, Handle, nil, @Dest, 0, nil, Flip), 'SDL_RenderCopyEx');
  end;

  procedure DrawPoints;
  var
    Batch: array[0..128 * 6 - 1] of TSDL_Vertex;
    R, Bounds, Run: TSDL_Rect;
    RunColor: Cardinal;
    J, N: Integer;
    CX, CY: Single;
    Color: TSDL_Color;

    procedure Emit(X, Y: Integer); inline;
    begin
      Batch[N].Position.X := X;
      Batch[N].Position.Y := Y;
      Batch[N].Color := Color;
      Batch[N].TexCoord := Default(TSDL_FPoint);
      Inc(N);
    end;

    procedure EmitRun; inline;
    begin
      Color := ColorValue(RunColor);
      Emit(Run.X, Run.Y);
      Emit(Run.X + Run.W, Run.Y);
      Emit(Run.X, Run.Y + Run.H);
      Emit(Run.X + Run.W, Run.Y);
      Emit(Run.X, Run.Y + Run.H);
      Emit(Run.X + Run.W, Run.Y + Run.H);
      if N = Length(Batch) then
      begin
        Submit(@Batch, N);
        N := 0;
      end;
    end;

  begin
    Run := Default(TSDL_Rect);
    RunColor := 0;
    Bounds := Default(TSDL_Rect);
    Bounds.W := RasterWidth;
    Bounds.H := RasterHeight;
    if ClipPtr <> nil then
      Bounds := Clip;
    N := 0;
    for J := 0 to Count - 1 do
    begin
      CX := (Vertices[J].X + 0.5) * Transform.ScaleX + Transform.OffsetX;
      CY := (Vertices[J].Y + 0.5) * Transform.ScaleY + Transform.OffsetY;
      R.X := Round(CX - Transform.ScaleX * 0.5);
      R.Y := Round(CY - Transform.ScaleY * 0.5);
      R.W := Max(1, Round(CX + Transform.ScaleX * 0.5) - R.X);
      R.H := Max(1, Round(CY + Transform.ScaleY * 0.5) - R.Y);
      if not Accelerated then
      begin
        // SDL software triangles blend differently from filled rectangles.
        SetColor(ColorValue(Vertices[J].Color));
        CheckGameSDL(SDL_RenderFillRect(GameSDLRenderer, @R), 'SDL_RenderFillRect');
        Continue;
      end;
      // Particle effects can span the whole system. Cull the rounded
      // pixel footprint before expanding each point into six vertices.
      if (R.X >= Bounds.X + Bounds.W) or (R.Y >= Bounds.Y + Bounds.H)
          or (R.X + R.W <= Bounds.X) or (R.Y + R.H <= Bounds.Y) then
        Continue;
      // Several weapons draw two pixels per particle. Only combine
      // consecutive rectangles that touch after rounding. Overlapping
      // pixels still need both alpha blends when zoomed out.
      if (Run.W > 0) and (RunColor = Vertices[J].Color) and (R.Y = Run.Y) and (R.H = Run.H)
          and ((R.X + R.W = Run.X) or (Run.X + Run.W = R.X)) then
      begin
        Run.X := Min(Run.X, R.X);
        Inc(Run.W, R.W);
        Continue;
      end;
      if Run.W > 0 then
        EmitRun;
      Run := R;
      RunColor := Vertices[J].Color;
    end;
    if Run.W > 0 then
      EmitRun;
    if N <> 0 then
      Submit(@Batch, N);
  end;

  procedure DrawEdge(const A, B: TSDL_Vertex);
  var
    Line: array[0..3] of TSDL_Vertex;
    DX, DY, Distance, NX, NY: Single;
  begin
    DX := B.Position.X - A.Position.X;
    DY := B.Position.Y - A.Position.Y;
    if not GameGpuActive and (((DX = 0) and (DY = 0)) or (Unscaled and CompareMem(@A.Color, @B.Color, SizeOf(A.Color)))) then
    begin
      SetColor(A.Color);
      CheckGameSDL(SDL_RenderDrawLineF(GameSDLRenderer, A.Position.X, A.Position.Y, B.Position.X, B.Position.Y), 'SDL_RenderDrawLineF');
      Exit;
    end;
    // A strip retains interpolated colors and a one-logical-pixel thickness.
    DX := DX / Transform.ScaleX;
    DY := DY / Transform.ScaleY;
    Line[0] := A;
    Line[1] := B;
    Line[2] := B;
    Line[3] := A;
    Distance := Sqrt(DX * DX + DY * DY);
    if Distance = 0 then
    begin
      // A repeated endpoint is one pixel, including at the end of a path.
      Line[0].Position.X := A.Position.X - 0.5;
      Line[1].Position.X := A.Position.X + 0.5;
      Line[2].Position.X := B.Position.X + 0.5;
      Line[3].Position.X := B.Position.X - 0.5;
      NX := 0;
      NY := 0.5;
    end
    else
    begin
      NX := -DY * 0.5 * Transform.ScaleX / Distance;
      NY := DX * 0.5 * Transform.ScaleY / Distance;
    end;
    Line[0].Position.X := Line[0].Position.X + NX;
    Line[0].Position.Y := A.Position.Y + NY;
    Line[1].Position.X := Line[1].Position.X + NX;
    Line[1].Position.Y := B.Position.Y + NY;
    Line[2].Position.X := Line[2].Position.X - NX;
    Line[2].Position.Y := B.Position.Y - NY;
    Line[3].Position.X := Line[3].Position.X - NX;
    Line[3].Position.Y := A.Position.Y - NY;
    Submit(@Line, 4);
  end;

begin
  Count := Length(Vertices);
  if Count = 0 then
    Exit;
  Assert(not (Primitive in [gpQuad, gpImage]) or (Count = 4));
  Assert((Primitive <> gpImage) or (Texture <> nil));
  Assert((Primitive <> gpTriangles) or (Count mod 3 = 0));
  PrepareTarget;
  Transform := RasterTransform;
  Unscaled := (Transform.ScaleX = 1) and (Transform.ScaleY = 1);
  ClipPtr := nil;
  if ClipRect <> nil then
  begin
    Clip := RasterClipRect(ClipRect^, Transform);
    if (Clip.W <= 0) or (Clip.H <= 0) then
      Exit;
    ClipPtr := @Clip;
  end;
  if not GameGpuActive then
  begin
    CheckGameSDL(SDL_RenderSetClipRect(GameSDLRenderer, ClipPtr), 'SDL_RenderSetClipRect');
    if Texture = nil then
      CheckGameSDL(SDL_SetRenderDrawBlendMode(GameSDLRenderer, SDL_BLENDMODE_BLEND), 'SDL_SetRenderDrawBlendMode');
  end;
  Handle := nil;
  Filter := 0;
  if Primitive = gpPoints then
  begin
    DrawPoints;
    Exit;
  end;
  Raster := @Small[0];
  if Count > Length(Small) then
  begin
    SetLength(Large, Count);
    Raster := @Large[0];
  end;
  for I := 0 to Count - 1 do
  begin
    // Game coordinates address pixel centers at integers, SDL at half-integers.
    Raster[I].Position.X := (Vertices[I].X + 0.5) * Transform.ScaleX + Transform.OffsetX;
    Raster[I].Position.Y := (Vertices[I].Y + 0.5) * Transform.ScaleY + Transform.OffsetY;
    Raster[I].Color := ColorValue(Vertices[I].Color);
    Raster[I].TexCoord.X := Vertices[I].U;
    Raster[I].TexCoord.Y := Vertices[I].V;
  end;
  if Texture <> nil then
  begin
    Handle := Texture.PrepareTexture;
    Filter := Ord(LinearFilter and not IsPixelAlignedQuad);
    if not GameGpuActive then
      SetTextureSampling(Handle, Filter);
  end;
  case Primitive of
    gpLineStrip:
      for I := 1 to Count - 1 do
        DrawEdge(Raster[I - 1], Raster[I]);
    gpTriangles: Submit(Raster, Count);
    gpQuad, gpImage:
      if Accelerated or (Handle = nil) then
        Submit(Raster, 4)
      else if Primitive = gpImage then
        CopyImage
      else
        CheckGameSDL(SDL_RenderGeometry(GameSDLRenderer, Handle, Raster, 4, @SpriteOrder, 6), 'SDL_RenderGeometry');
  end;
end;

procedure BuildGamma(Brightness, Contrast: Single; out Gamma: TGameGamma; out First, Last: Integer);
var
  Index: Integer;
  LowInput, HighInput, LowOutput, HighOutput, Level, Step: Single;
begin
  // The original game clips a linear ramp, rounding input boundaries to
  // pixels and output levels to 16 bits. All three channels share the curve.
  {$PUSH}
  {$LEGACYPC24 ON}
  {$PC24COMPACT ON}
  Brightness := EnsureRange(Brightness, -1, 1) * 0.5;
  Contrast := EnsureRange(Contrast, -1, 1) * 0.4;
  LowInput := Max(0, -Brightness);
  LowOutput := Max(0, Brightness);
  HighInput := 1 - LowOutput;
  HighOutput := 1 - LowInput;
  Level := 0.5 + Brightness;
  First := Round((LowInput + Contrast * Level) * 255);
  Last := Round((HighInput - (1 - Level) * Contrast) * 255);
  Level := LowOutput;
  Step := (HighOutput - LowOutput) / (Last - First);
  for Index := Min(0, First) to Max(255, Last) do
  begin
    if Index < First then
      Level := LowOutput
    else if Index >= Last then
      Level := HighOutput;
    if (Index >= 0) and (Index <= 255) then
      Gamma[Index] := EnsureRange(Round(Level * 65535), 0, 65535) shr 8;
    if (Index >= First) and (Index < Last) then
      Level := Level + Step;
  end;
  {$POP}
end;

procedure TGameRenderer.SetBrightnessContrast(Brightness, Contrast: Single);
var
  First, Last, Index, LowValue, HighValue, Offset, Operation: Integer;
  Gain: Double;

  procedure AddPass(Src, Dst, Op, Value: Integer; Alpha: Integer = 255);
  var
    Pass: TGammaPass;
  begin
    // Desktop GL requires matching color and alpha equations.
    if Op = SDL_BLENDOPERATION_SUBTRACT then
      Pass.Mode := SDL_ComposeCustomBlendMode(Src, Dst, Op, SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_ZERO, Op)
    else
      Pass.Mode := SDL_ComposeCustomBlendMode(Src, Dst, Op, SDL_BLENDFACTOR_ZERO, SDL_BLENDFACTOR_ONE, Op);
    Pass.Value := Value;
    Pass.Alpha := Alpha;
    SetLength(GammaPasses, Length(GammaPasses) + 1);
    GammaPasses[High(GammaPasses)] := Pass;
  end;

begin
  BuildGamma(Brightness, Contrast, Gamma, First, Last);
  if GameGpuActive then
    Exit;
  First := Max(0, First);
  Last := Min(255, Last);
  LowValue := Gamma[0];
  HighValue := Gamma[255];
  Gain := (HighValue - LowValue) / (Last - First);
  GammaPasses := nil;
  if (Last < 255) and (HighValue < 255) then
  begin
    // Darkening with a white plateau: high - gain * max(last - x, 0).
    AddPass(SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_ONE, SDL_BLENDOPERATION_SUBTRACT, Last);
    Operation := SDL_BLENDOPERATION_SUBTRACT;
    Offset := HighValue;
  end
  else
  begin
    // low + gain * max(x - first, 0).
    if First > 0 then
      AddPass(SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_ONE, SDL_BLENDOPERATION_REV_SUBTRACT, First);
    Operation := SDL_BLENDOPERATION_ADD;
    Offset := LowValue;
  end;
  // DST_COLOR + ONE multiplies by 1 + value/255. Double first so rounding
  // the fractional multiplier never gets amplified by a later pass.
  while Gain > 1 do
  begin
    AddPass(SDL_BLENDFACTOR_DST_COLOR, SDL_BLENDFACTOR_ONE, SDL_BLENDOPERATION_ADD, Round(Min(1.0, Gain - 1) * 255));
    Gain := Max(1.0, Gain / 2);
  end;
  if (Offset <> 0) or (Gain < 1) then
    AddPass(SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_SRC_ALPHA, Operation, Offset, Round(Gain * 255));

  if Length(GammaPasses) = 0 then
  begin
    SoftwareGamma := False;
    Exit;
  end;
  // Probe once per adjustment, before any of the passes can be drawn.
  for Index := 0 to High(GammaPasses) do
    if SDL_SetRenderDrawBlendMode(GameSDLRenderer, GammaPasses[Index].Mode) < 0 then
    begin
      GammaPasses := nil;
      if not SoftwareGamma then
        LogGameMessage(gllWarning, 'video', 'SDL custom blending unavailable, adjusting colors on CPU: ' + GameSDLErrorMessage);
      SoftwareGamma := True;
      Exit;
    end;
  SoftwareGamma := False;
  CheckGameSDL(SDL_SetRenderDrawBlendMode(GameSDLRenderer, SDL_BLENDMODE_NONE), 'SDL_SetRenderDrawBlendMode');
end;

function TGameRenderer.AdjustedScreen: PSDL_Texture;
var
  Index: SizeInt;
  Color: Cardinal;
begin
  // Only SDL drivers without custom blending need a CPU copy.
  if not SoftwareGamma then
    Exit(Screen);
  SetLength(GammaPixels, SizeUInt(RasterWidth) * RasterHeight);
  CheckGameSDL(
      SDL_RenderReadPixels(GameSDLRenderer, nil, SDL_PIXELFORMAT_ARGB8888, @GammaPixels[0], RasterWidth * 4),
      'SDL_RenderReadPixels'
  );
  for Index := 0 to High(GammaPixels) do
  begin
    Color := GammaPixels[Index];
    GammaPixels[Index] :=
        $FF000000
            or (Cardinal(Gamma[(Color shr 16) and $FF]) shl 16)
            or (Cardinal(Gamma[(Color shr 8) and $FF]) shl 8)
            or Gamma[Color and $FF];
  end;
  if GammaTexture = nil then
    GammaTexture := SDL_CreateTexture(GameSDLRenderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, RasterWidth, RasterHeight);
  if GammaTexture = nil then
    RaiseGameSDLError(Format('SDL_CreateTexture(gamma %dx%d)', [RasterWidth, RasterHeight]));
  CheckGameSDL(SDL_UpdateTexture(GammaTexture, nil, @GammaPixels[0], RasterWidth * 4), 'SDL_UpdateTexture');
  Result := GammaTexture;
end;

{$IFDEF FPC_WASM_EMSCRIPTEN}
procedure BrowserWaitFrame; cdecl; external name 'fpc_browser_wait_frame';
procedure BrowserFramePresented; cdecl; external name 'fpc_browser_presented';
{$ENDIF}

function GameSampleCount(Requested: Integer): Integer;
begin
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
    Exit(GpuSamples(Requested));
{$ENDIF}
  Result := 1;
end;

{$IFDEF MATRIX_HOSTED}
procedure PresentGameTarget(const Viewport: TRect; const Gamma: TGameGamma; Scene: Boolean);
var
  Output: TSDL_Rect;
begin
  Output.X := Viewport.Left;
  Output.Y := Viewport.Top;
  Output.W := Viewport.Right - Viewport.Left;
  Output.H := Viewport.Bottom - Viewport.Top;
  {$IFDEF FPC_WASM_EMSCRIPTEN}
  BrowserWaitFrame;
  {$ENDIF}
  CheckGameSDL(GpuPresent(Output, @Gamma[0], Ord(Scene)), 'Presenting game frame');
  Inc(GamePresentedFrames);
  {$IFDEF FPC_WASM_EMSCRIPTEN}
  BrowserFramePresented;
  {$ENDIF}
  CollectTextures;
end;

function TGameScene.BeginFrame(W, H, Samples: Integer; VSync: Boolean): Pointer;
var
  View: TGamePresentation;
begin
  if not GameGpuActive then
    Exit(nil);
  PrepareGameDevice;
  View := CalculateGamePresentation(GetGameDisplayMetrics, W, H);
  Result := GpuSceneTarget(W, H, Samples);
  if Result = nil then
    RaiseGameSDLError('Allocating scene target');
  if Presentation.LogicalSize.X = 0 then
  begin
    LastBrightness := -2;
    PreviousVSync := GameWindowVSync;
  end;
  Presentation := View;
  if VSync <> GameWindowVSync then
    SetGameVSync(VSync);
end;

procedure TGameScene.Present(Brightness, Contrast: Single);
var
  First, Last: Integer;
begin
  if (Brightness <> LastBrightness) or (Contrast <> LastContrast) then
  begin
    BuildGamma(Brightness, Contrast, Gamma, First, Last);
    LastBrightness := Brightness;
    LastContrast := Contrast;
  end;
  PresentGameTarget(Presentation.OutputRect, Gamma, True);
end;

function TGameScene.Capture: IGameImage;
begin
  if not GameGpuActive or (GameGpuGeneration <> GameTextureGeneration) or (Presentation.LogicalSize.X = 0) then
    Exit(nil);
  Result := CaptureGameTarget(Presentation.LogicalSize.X, Presentation.LogicalSize.Y, True);
end;

procedure TGameScene.Close;
begin
  if Presentation.LogicalSize.X = 0 then
    Exit;
  Presentation := Default(TGamePresentation);
  try
    if GameWindowVSync <> PreviousVSync then
      SetGameVSync(PreviousVSync);
    // A pending reset owns disposal of the old device and all its targets.
    if GameGpuActive and (GameGpuGeneration = GameTextureGeneration) then
      GpuReleaseScene;
  except
    LogCurrentGameException('video', 'Closing scene', gllWarning);
  end;
end;
{$ENDIF}

procedure TGameRenderer.Present;
var
  Texture: PSDL_Texture;
  OutputWidth, OutputHeight, Filter: Integer;
  Scale: Double;
  Viewport: TRect;
  Destination: TSDL_Rect;
  DestinationPtr: PSDL_Rect;
  Pass: TGammaPass;
begin
  PrepareTarget;
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
  begin
    PresentGameTarget(GetGamePresentationRect(FWidth, FHeight), Gamma, False);
    Exit;
  end;
{$ENDIF}
  Texture := AdjustedScreen;
  CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, nil), 'SDL_SetRenderTarget');
  try
    DestinationPtr := nil;
    if GameWindowUsesNativeRaster then
    begin
      CheckGameSDL(SDL_RenderSetLogicalSize(GameSDLRenderer, 0, 0), 'SDL_RenderSetLogicalSize');
      Viewport := GetGamePresentationRect(FWidth, FHeight);
      Destination.X := Viewport.Left;
      Destination.Y := Viewport.Top;
      Destination.W := Viewport.Right - Viewport.Left;
      Destination.H := Viewport.Bottom - Viewport.Top;
      DestinationPtr := @Destination;
    end
    else
      // Desktop SDL transforms Retina mouse events through this logical view.
      CheckGameSDL(SDL_RenderSetLogicalSize(GameSDLRenderer, FWidth, FHeight), 'SDL_RenderSetLogicalSize');
    CheckGameSDL(SDL_RenderSetClipRect(GameSDLRenderer, nil), 'SDL_RenderSetClipRect');
    CheckGameSDL(SDL_SetRenderDrawColor(GameSDLRenderer, 0, 0, 0, 255), 'SDL_SetRenderDrawColor');
    CheckGameSDL(SDL_RenderClear(GameSDLRenderer), 'SDL_RenderClear');
    CheckGameSDL(SDL_SetTextureBlendMode(Texture, SDL_BLENDMODE_NONE), 'SDL_SetTextureBlendMode');
    // The native raster target already matches the fitted output. Interpolate only
    // when a resized surface or a smaller fallback target needs fractional scaling.
    Filter := SDL_ScaleModeLinear;
    if GameWindowUsesNativeRaster then
    begin
      if (Destination.W mod RasterWidth = 0) and (Destination.H mod RasterHeight = 0) then
        Filter := SDL_ScaleModeNearest;
    end
    else
    begin
      CheckGameSDL(SDL_GetRendererOutputSize(GameSDLRenderer, OutputWidth, OutputHeight), 'SDL_GetRendererOutputSize');
      Scale := Min(OutputWidth / RasterWidth, OutputHeight / RasterHeight);
      if (Scale >= 1) and (Scale = Round(Scale)) then
        Filter := SDL_ScaleModeNearest;
    end;
    SetTextureSampling(Texture, Filter);
    CheckGameSDL(SDL_RenderCopy(GameSDLRenderer, Texture, nil, DestinationPtr), 'SDL_RenderCopy');
    for Pass in GammaPasses do
    begin
      CheckGameSDL(SDL_SetRenderDrawBlendMode(GameSDLRenderer, Pass.Mode), 'SDL_SetRenderDrawBlendMode(gamma)');
      CheckGameSDL(
          SDL_SetRenderDrawColor(GameSDLRenderer, Pass.Value, Pass.Value, Pass.Value, Pass.Alpha),
          'SDL_SetRenderDrawColor(gamma)'
      );
      CheckGameSDL(SDL_RenderFillRect(GameSDLRenderer, DestinationPtr), 'SDL_RenderFillRect(gamma)');
    end;
{$IFDEF FPC_WASM_EMSCRIPTEN}
    // Submit drawing before waiting; the browser presents the completed buffer
    // at its own refresh cadence, which need not be 60 Hz.
    CheckGameSDL(SDL_RenderFlush(GameSDLRenderer), 'SDL_RenderFlush');
    BrowserWaitFrame;
{$ENDIF}
    SDL_RenderPresent(GameSDLRenderer);
    Inc(GamePresentedFrames);
{$IFDEF FPC_WASM_EMSCRIPTEN}
    BrowserFramePresented;
{$ENDIF}
    CollectTextures;
  finally
    if TargetGeneration = GameTargetGeneration then
      BindScreen
    else
      PrepareTarget;
  end;
end;

function GetGameTextureLimits: TPoint;
var
  Info: TSDL_RendererInfo;
  Index: Integer;
begin
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
    Exit(Types.Point(GpuLimit, GpuLimit));
{$ENDIF}
  Info := Default(TSDL_RendererInfo);
  if GameSDLRenderer <> nil then
    SDL_GetRendererInfo(GameSDLRenderer, Info)
  else
    // Layout is queried before device creation. Use the first target-capable
    // accelerated driver, matching OpenGameWindow's renderer preference.
    for Index := 0 to SDL_GetNumRenderDrivers - 1 do
      if SDL_GetRenderDriverInfo(Index, Info) = 0 then
        if Info.Flags and (SDL_RENDERER_ACCELERATED or SDL_RENDERER_TARGETTEXTURE)
            = (SDL_RENDERER_ACCELERATED or SDL_RENDERER_TARGETTEXTURE) then
          Break;
  // A zero maximum means the driver does not impose/report a fixed limit.
  Result := Types.Point(Info.MaxTextureWidth, Info.MaxTextureHeight);
  if Result.X <= 0 then
    Result.X := 16384;
  if Result.Y <= 0 then
    Result.Y := 16384;
end;

function GetGameDesktopMode(out Mode: TGameDisplayMode): Boolean;
var
  Value: TSDL_DisplayMode;
  Bounds: TSDL_Rect;
  Limits: TPoint;
  Width, Height, MaxWidth, MaxHeight, MinHeight: Integer;
  Scale: Double;
begin
  Mode := Default(TGameDisplayMode);
  Result := SDL_GetCurrentDisplayMode(GameDisplayIndex, Value) = 0;
  if Result then
  begin
    Mode.Width := Value.W;
    Mode.Height := Value.H;
  end;
  if not GameWindowUsesRenderResolution then
  begin
    Mode.Width := Max(1024, Mode.Width);
    Mode.Height := Max(720, Mode.Height);
    Exit;
  end;
  Limits := GetGameTextureLimits;
  MaxWidth := Min(7680, Limits.X);
  if GameWindowIsFullscreenOnly then
  begin
    GetGameAutomaticLayoutSize(1024, 768, Width, Height);
    MinHeight := 768;
    MaxHeight := Min(7680, Limits.Y);
    Scale := 1;
  end
  else
  begin
    // The browser viewport is in CSS pixels. Using device pixels shrinks UI.
    if not GameWindowUsesCanvas or (SDL_GetDisplayUsableBounds(0, Bounds) <> 0) or (Bounds.W <= 0) or (Bounds.H <= 0) then
      Exit;
    Width := Bounds.W;
    Height := Bounds.H;
    MinHeight := 720;
    MaxHeight := Min(4320, Limits.Y);
    Scale := Max(1.0, Max(1024.0 / Width, 720.0 / Height));
  end;
  Scale := Min(Scale, Min(MaxWidth / Width, MaxHeight / Height));
  Mode.Width := EnsureRange(Round(Width * Scale), Min(1024, MaxWidth), MaxWidth);
  Mode.Height := EnsureRange(Round(Height * Scale), Min(MinHeight, MaxHeight), MaxHeight);
  Result := True;
end;

function GetGameDisplayModes: TGameDisplayModes;
const
  Presets: array[0..13] of TPoint = (
      (X: 1024; Y: 768),
      (X: 1280; Y: 720),
      (X: 1280; Y: 800),
      (X: 1366; Y: 768),
      (X: 1440; Y: 900),
      (X: 1600; Y: 900),
      (X: 1680; Y: 1050),
      (X: 1920; Y: 1080),
      (X: 1920; Y: 1200),
      (X: 2048; Y: 1152),
      (X: 2560; Y: 1440),
      (X: 2560; Y: 1600),
      (X: 2880; Y: 1800),
      (X: 3840; Y: 2160)
  );
var
  Modes: TGameDisplayModes;
  Desktop: TGameDisplayMode;
  Mode: TSDL_DisplayMode;
  Limits: TPoint;
  Bounds: TSDL_Rect;
  DPI: Single;
  Density: Double;
  W, H, I: Integer;
  Mobile, Portrait: Boolean;

  procedure Add(Width, Height: Integer);
  var
    Index, J: Integer;
  begin
    if (Width <= 0) or (Height < 720) then
      Exit;
    if GameWindowUsesRenderResolution and ((Width < 1024) or (Width > Limits.X) or (Height > Limits.Y)) then
      Exit;
    Index := 0;
    while (Index < Length(Modes)) and ((Modes[Index].Width < Width) or ((Modes[Index].Width = Width) and (Modes[Index].Height < Height))) do
      Inc(Index);
    if (Index < Length(Modes)) and (Modes[Index].Width = Width) and (Modes[Index].Height = Height) then
      Exit;
    SetLength(Modes, Length(Modes) + 1);
    for J := High(Modes) downto Index + 1 do
      Modes[J] := Modes[J - 1];
    Modes[Index].Width := Width;
    Modes[Index].Height := Height;
  end;

begin
  Modes := nil;
  if not GameWindowUsesRenderResolution then
  begin
    for I := 0 to SDL_GetNumDisplayModes(GameDisplayIndex) - 1 do
      if SDL_GetDisplayMode(GameDisplayIndex, I, Mode) = 0 then
        Add(Mode.W, Mode.H);
    Exit(Modes);
  end;
  // These layouts are scaled into the host surface, not physical display modes.
  Mobile := GameWindowIsFullscreenOnly;
  Limits := GetGameTextureLimits;
  Limits.X := Min(Limits.X, 7680);
  Limits.Y := Min(Limits.Y, IfThen(Mobile, 7680, 4320));
  Portrait := False;
  if GetGameDesktopMode(Desktop) then
  begin
    Add(Desktop.Width, Desktop.Height);
    Portrait := Mobile and (Desktop.Height > Desktop.Width);
  end;
  for I := 0 to High(Presets) do
    if Portrait then
      Add(Presets[I].Y, Presets[I].X)
    else
      Add(Presets[I].X, Presets[I].Y);
  Density := 1;
  if not Mobile then
  begin
    if SDL_GetDisplayDPI(0, @DPI, nil, nil) = 0 then
      // The browser SDL driver reports 96 DPI times devicePixelRatio.
      if (DPI > 0) and not IsNan(DPI) and not IsInfinite(DPI) then
        Density := DPI / 96.0;
    if SDL_GetDisplayUsableBounds(0, Bounds) = 0 then
    begin
      Add(Bounds.W, Bounds.H);
      Add(Round(Bounds.W * Density), Round(Bounds.H * Density));
    end;
  end;
  if SDL_GetCurrentDisplayMode(0, Mode) = 0 then
  begin
    Add(Mode.W, Mode.H);
    Add(Round(Mode.W * Density), Round(Mode.H * Density));
  end;
  if GameSDLWindow <> nil then
  begin
    // Renderer output size may describe a bound offscreen texture instead.
    SDL_GetWindowSizeInPixels(GameSDLWindow, W, H);
    Add(W, H);
  end;
  Result := Modes;
end;

initialization
  GameGraphicsTransform := GameGraphicsIdentityTransform;
  RetiredTextures := TThreadList.Create;
  // Each texture handle is retired once by its sole owner.
  RetiredTextures.Duplicates := dupAccept;
{$IFDEF MATRIX_HOSTED}
  RetiredGameImages := TThreadList.Create;
  RetiredGameImages.Duplicates := dupAccept;
{$ENDIF}
finalization
  try
    CollectTextures;
  except
    LogCurrentGameException('video', 'Releasing retired graphics textures during shutdown');
  end;
  RetiredTextures.Free;
{$IFDEF MATRIX_HOSTED}
  RetiredGameImages.Free;
{$ENDIF}
end.
