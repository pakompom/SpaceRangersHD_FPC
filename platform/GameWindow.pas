unit GameWindow;

{$MODE DELPHI}
{$POINTERMATH ON}

interface

uses
  Types,
  GameInput,
  SDL2;

type
  // Values are stored in CFG.TXT as MobileUI; missing preferences use Automatic.
  TGameUiMode = (gumAutomatic, gumDesktop, gumMobile);

  // Only a visible desktop window can run without activation.
  TGameWindowActivity = (gwaSuspended, gwaUnfocused, gwaActive);

  TGameDisplayMetrics = record
    // Window coordinates are SDL points; output and touch slop are physical
    // pixels. Density converts Android dp to output pixels, not measured PPI.
    WindowSize, OutputSize: TPoint;
    Density: Double;
    TouchSlop: Integer;
  end;

  // One metrics snapshot owns the integer presentation rectangle and its
  // forward/inverse mappings. SDL window points differ from output pixels.
  TGamePresentation = record
    Metrics: TGameDisplayMetrics;
    LogicalSize: TPoint;
    OutputRect: TRect;
    procedure OutputToLogical(X, Y: Double; out LogicalX, LogicalY: Double);
    function WindowToLogical(X, Y: Integer): TPoint;
    function LogicalToWindow(X, Y: Integer): TPoint;
    // Physical output pixels per logical unit, using the rounded viewport.
    function PixelScale: Double;
  end;

function CalculateGamePresentation(const Metrics: TGameDisplayMetrics; Width, Height: Integer): TGamePresentation;

procedure InitializeGameVideo;
function GameWindowUsesCanvas: Boolean;
function GameWindowHasSystemCursor: Boolean;
function GamePointerCursorVisible: Boolean;
function GameWindowIsMobile: Boolean;
function GameWindowIsFullscreenOnly: Boolean;
// Commit layout policy only when rebuilding the control tree. Live docking
// changes remain pending while a dialog or screen delays the rebuild.
procedure ConfigureGameUi(Mode: TGameUiMode);
procedure CommitGameUiLayout;
function GameMobileUiEnabled: Boolean;
function GameUiLayoutChangePending: Boolean;
function GameWindowUsesNativeRaster: Boolean;
function GameWindowUsesRenderResolution: Boolean;
procedure GetGameWindowLogicalSize(out Width, Height: Integer);
function GetGameWindowPixelScale: Single;
function GetGameDisplayMetrics: TGameDisplayMetrics;
function GetGamePresentationRect(Width, Height: Integer): TRect;
// Use the same display snapshot for native overlay bounds and scaled UI.
function GetGameUiPresentation: TGamePresentation;
function GetGameMobileUiScale(DpPerSourcePixel: Single = 1): Single;
procedure GetGameAutomaticLayoutSize(MinWidth, MinHeight: Integer; out Width, Height: Integer);
procedure OpenGameWindow(Width, Height: Integer; Windowed, VSync: Boolean);
// Desktop layout and window geometry use SDL screen coordinates, not backing pixels.
function GameDisplayIndex: Integer;
function GameDisplayRefreshRate: Cardinal;
function GetGameDesktopLayoutSize(Windowed: Boolean; out Width, Height: Integer): Boolean;
procedure FitGameWindowToDesktop;
procedure CloseGameWindow;
// Best-effort state snapshot: unavailable SDL queries are diagnostic warnings.
procedure LogGameVideoDiagnostics;
// A native scene can consume physical SDL input before campaign gestures
// and key bindings. Lifecycle and platform notifications still use this pump.
function PollGameMessage(out Message: TGameMessage; RawInput: PSDL_Event = nil): Boolean;
function PostGameMessage(Message, WParam: Cardinal; LParam: Integer): Boolean;
function GameWindowActivity: TGameWindowActivity;
function GameWindowFocused: Boolean;
function GameMouseInWindow: Boolean;
function GamePointerAllowsEdgeScroll: Boolean;
function GameKeyState(Key: Integer): SmallInt;
function GameDoubleClickTime: Cardinal;
procedure GetGameMouse(out Point: TPoint);
procedure WarpGameMouse(X, Y: Integer);
procedure SetGameWindowTitle(const Title: UnicodeString);
procedure MinimizeGameWindow;
function OpenGameURL(const URL: UnicodeString): Boolean;
function GetGameClipboard: UnicodeString;
procedure SetGameClipboard(const Text: UnicodeString);
procedure DiscardGameTextCharacter;
procedure WaitGameMessages(Timeout: Cardinal);
function GameMessageBox(const Text, Title: UnicodeString; Options: Cardinal): Integer;
procedure ShowGameDialog(const Text: UnicodeString);
function GameMessagesPending: Boolean;
procedure CancelGamePointerInput;
procedure SetGameArcadeControls(Flags: Integer);

var
  // Read by settings; apply changes through ConfigureGameUi at a tree rebuild.
  GameUiMode: TGameUiMode = gumAutomatic;
  GameSDLWindow: PSDL_Window;
  GameSDLRenderer: PSDL_Renderer;
  GameTextureGeneration, GameTargetGeneration: LongInt;
  GameDisplayGeneration: LongInt = 1;
  GamePresentedFrames: QWord;
{$IFDEF MATRIX_HOSTED}
  GameGpuActive, GameWindowVSync: Boolean;
  GameGpuGeneration: LongInt;

procedure PrepareGameDevice;
procedure SetGameVSync(Enabled: Boolean);
{$ELSE}
const
  GameGpuActive = False;
{$ENDIF}

implementation

uses
{$IFDEF MATRIX_HOSTED}
  GameGPU,
{$ENDIF}
{$IF Defined(DARWIN) and not Defined(SRHD_IOS)}
  GameCocoaCursor,
{$ENDIF}
  SysUtils,
  Math,
  GameTouch,
  GameSystem,
  GameDiagnostics,
  GameSDLDiagnostics,
  URIParser;

type
  TGameVideoLogSnapshot = record
    Configuration, RendererDescription, WindowDescription: UnicodeString;
    Window: PSDL_Window;
    Renderer: PSDL_Renderer;
    ModeFlags: Cardinal;
    TextureGeneration: LongInt;
  end;

const
  DiagnosticWindowModeFlags = SDL_WINDOW_FULLSCREEN_DESKTOP or SDL_WINDOW_ALLOW_HIGHDPI or SDL_WINDOW_RESIZABLE;

var
  VideoInitialized: Boolean;
  VideoFaulted: Boolean;
  DisplayModeWarningLogged: Boolean;
  LastVideoLog: TGameVideoLogSnapshot;
  DesktopMouseAvailable: Boolean;
  BrowserWindow: Boolean;
  MobileWindow, FullscreenOnlyWindow: Boolean;
  HostState: (hsInactive, hsActive, hsBackground);
  MobileUiEnabled: Boolean;
  UiDisplayMetrics: TGameDisplayMetrics;
  MobileDensity: Double;
  HasPendingDisplayChange: Boolean;
  PostedMessageType: Cardinal;
  TextInput: UnicodeString;
  TextPosition: Integer;
  WheelRemainder: Double;
  WheelMessage: TGameMessage;
  LastTimerTick: QWord;
  LogicalWidth, LogicalHeight: Integer;
{$IFDEF MATRIX_HOSTED}
  UseGameGpu: Boolean;
{$ENDIF}
  PendingEvent: TSDL_Event;
  HasPendingEvent: Boolean;
  Touch: TGameTouch;
  TouchMouse: TPoint;
  TouchMouseActive: Boolean;
  PointerCursorActive: Boolean;
  TouchMode: Integer;
  TouchSlop: Integer;
  PendingDeactivation: Boolean;
  ArcadeControls: Cardinal;

{$IFDEF ANDROID}
var
  AndroidKeyboardSession: Boolean;
{$ENDIF}

{$IFDEF SWITCH}
var
  HandheldMode: Boolean;

procedure SwitchPollInput(Window: PSDL_Window); cdecl; external name 'sr_switch_poll_input';
function SwitchMouseButtons: Cardinal; cdecl; external name 'sr_switch_mouse_buttons';
function SwitchKeyboardState: PByte; cdecl; external name 'sr_switch_keyboard_state';
function SwitchHandheld: LongInt; cdecl; external name 'sr_switch_handheld';
procedure SwitchTouchPosition(X, Y: Integer); cdecl; external name 'sr_switch_touch_position';
{$ENDIF}

function CombinedMouseState(State: Cardinal): Cardinal;
begin
  Result := State;
{$IFDEF SWITCH}
  Result := Result or SwitchMouseButtons;
{$ENDIF}
end;

function AppInBackground: Boolean; inline;
begin
  Result := HostState = hsBackground;
end;

function GameMouseState(X, Y: PInteger): Cardinal;
begin
  Result := CombinedMouseState(SDL_GetMouseState(X, Y));
end;

procedure SetGameArcadeControls(Flags: Integer);
var
  Value: AnsiString;
begin
  if not GameWindowIsMobile or (Integer(ArcadeControls and $FF) = Flags) then
    Exit;
  // Each visibility/group change invalidates queued input from the old overlay.
  ArcadeControls := ((ArcadeControls + $100) and $7FFFFF00) or Cardinal(Flags);
  Value := AnsiString(UIntToStr(ArcadeControls));
  SDL_SetHint('SRHD_ARCADE_CONTROLS', PAnsiChar(Value));
end;

procedure LogGameVideo(const Text: UnicodeString);
begin
  LogGameMessage(gllInfo, 'video', Text);
end;

procedure CancelGamePointerInput;
begin
  if Touch <> nil then
    Touch.Cancel;
  WheelRemainder := 0;
end;

function WatchRendererReset(UserData: Pointer; Event: PSDL_Event): Integer; cdecl;
begin
  // SDL can lose the device inside RenderPresent, before PollGameMessage runs.
  // Mark handles immediately; recreation and redraw stay on the render thread.
  if Event^.Kind = SDL_RENDER_DEVICE_RESET then
    InterlockedIncrement(GameTextureGeneration);
  if (Event^.Kind = SDL_RENDER_DEVICE_RESET) or (Event^.Kind = SDL_RENDER_TARGETS_RESET) then
    InterlockedIncrement(GameTargetGeneration);
  if ((Event^.Kind = SDL_WINDOWEVENT) and (Event^.Window.Event in [6, 18]))
      or (Event^.Kind = SDL_RENDER_DEVICE_RESET)
      or (Event^.Kind = SDL_RENDER_TARGETS_RESET) then
    InterlockedIncrement(GameDisplayGeneration);
  Result := 1;
end;

procedure SyncSystemCursor(InGame: Boolean);
begin
{$IF Defined(DARWIN) and not Defined(SRHD_IOS)}
  // Both the campaign and Matrix select their own SDL cursor. Release the
  // AppKit hide while a native dialog or another window owns the pointer.
  SetCocoaCursorHidden(InGame and GameWindowFocused and (SDL_GetMouseFocus = GameSDLWindow) and (SDL_ShowCursor(SDL_QUERY) = SDL_DISABLE));
{$ENDIF}
end;

procedure InitializeGameVideo;
var
  Driver: string;
  Format: TFormatSettings;
  Version: TSDL_Version;
begin
  if VideoInitialized then
    Exit;
  // Native display drivers assume C's masked floating-point exceptions. Apply
  // the game's mask before SDL can initialize a driver (Metal may overflow
  // internal sampler calculations).
  ClearExceptions(False);
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
  SDL_SetMainReady;
  InstallGameSDLDiagnostics;
  SDL_GetVersion(Version);
  LogGameVideo(SysUtils.Format('SDL version=%d.%d.%d', [Version.Major, Version.Minor, Version.Patch]));
  // SDL2 otherwise disables batching when a driver is selected explicitly.
  SDL_SetHint('SDL_RENDER_BATCHING', '1');
  // Most sprites use linear sampling. Avoid flushing queued draws on first use.
  SDL_SetHint('SDL_RENDER_SCALE_QUALITY', 'linear');
  // Handle native fingers ourselves; synthesized mouse presses commit game
  // actions before the user can distinguish a tap from a drag.
  SDL_SetHint('SDL_TOUCH_MOUSE_EVENTS', '0');
  SDL_SetHint('SDL_MOUSE_TOUCH_EVENTS', '0');
{$IFDEF ANDROID}
  // SDL_HINT_ORIENTATIONS retains its iOS name on Android too. Without it,
  // SDL's resizable window overrides the manifest and permits portrait.
  SDL_SetHint('SDL_IOS_ORIENTATIONS', 'LandscapeLeft LandscapeRight');
  SDL_SetHint('SDL_RENDER_LOGICAL_SIZE_MODE', 'letterbox');
  SDL_SetHint('SDL_ANDROID_TRAP_BACK_BUTTON', '1');
  // Accept hardware text without opening the IME at startup. Controls > Keyboard
  // enables SDL keyboard management for the lifetime of that explicit session.
  SDL_SetHint('SDL_ENABLE_SCREEN_KEYBOARD', '0');
{$ENDIF}
  CheckGameSDL(SDL_InitSubSystem(SDL_INIT_VIDEO or SDL_INIT_TIMER), 'SDL_InitSubSystem(video/timer)');
  // These desktop backends provide real global coordinates. Other backends
  // (notably Wayland) may return cached window coordinates from the same API.
  // SDL spells its Android backend "Android", unlike the lower-case desktop
  // names. Normalize before selecting mobile sizing and keyboard behavior.
  Driver := LowerCase(string(SDL_GetCurrentVideoDriver));
  LogGameVideo('SDL video driver=' + Driver);
{$IFDEF MATRIX_HOSTED}
  UseGameGpu := (Driver <> 'dummy') and not SameText(string(SDL_GetHint('SRHD_RENDERER')), 'sdl');
{$ENDIF}
  DesktopMouseAvailable := (Driver = 'cocoa') or (Driver = 'windows') or (Driver = 'x11');
  BrowserWindow := Driver = 'emscripten';
  MobileWindow := (Driver = 'android') or (Driver = 'uikit');
  FullscreenOnlyWindow := MobileWindow or (Driver = 'switch');
  MobileUiEnabled := MobileWindow;
{$IFDEF SWITCH}
  HandheldMode := SwitchHandheld <> 0;
  MobileUiEnabled := HandheldMode;
{$ENDIF}
  Format := DefaultFormatSettings;
  Format.DecimalSeparator := '.';
  MobileDensity := StrToFloatDef(string(SDL_GetHint('SRHD_UI_DENSITY')), 1, Format);
  if (MobileDensity <= 0) or IsNan(MobileDensity) or IsInfinite(MobileDensity) then
    MobileDensity := 1;
  TouchSlop := EnsureRange(StrToIntDef(string(SDL_GetHint('SRHD_TOUCH_SLOP')), 8), 1, 256);
  PostedMessageType := SDL_RegisterEvents(1);
  if PostedMessageType = Cardinal(-1) then
    RaiseGameSDLError('SDL_RegisterEvents(game messages, count=1)');
  SDL_AddEventWatch(WatchRendererReset, nil);
  Touch := TGameTouch.Create;
  VideoInitialized := True;
end;

function GameWindowHasSystemCursor: Boolean;
begin
{$IFDEF SWITCH}
  Result := False;
{$ELSE}
  Result := True;
{$ENDIF}
end;

function GamePointerCursorVisible: Boolean;
begin
{$IFDEF SWITCH}
  Result := (SwitchHandheld = 0) or PointerCursorActive;
{$ELSE}
  Result := True;
{$ENDIF}
end;

function GameWindowUsesCanvas: Boolean;
begin
  InitializeGameVideo;
  Result := BrowserWindow;
end;

function GameWindowIsMobile: Boolean;
begin
  InitializeGameVideo;
  Result := MobileWindow;
end;

function GameWindowIsFullscreenOnly: Boolean;
begin
  InitializeGameVideo;
  Result := FullscreenOnlyWindow;
end;

function DesiredMobileUi: Boolean;
begin
  case GameUiMode of
    gumDesktop: Result := False;
    gumMobile: Result := True;
  else
{$IFDEF SWITCH}
    Result := SwitchHandheld <> 0;
{$ELSE}
    Result := MobileWindow;
{$ENDIF}
  end;
end;

procedure ConfigureGameUi(Mode: TGameUiMode);
begin
  InitializeGameVideo;
  GameUiMode := Mode;
  MobileUiEnabled := DesiredMobileUi;
  CommitGameUiLayout;
end;

procedure CommitGameUiLayout;
begin
  // Layout dimensions and density belong to the control tree. Presentation
  // still follows the live surface while a safe tree rebuild is deferred.
  UiDisplayMetrics := GetGameDisplayMetrics;
end;

function GameMobileUiEnabled: Boolean;
begin
  InitializeGameVideo;
  Result := MobileUiEnabled;
end;

function GameUiLayoutChangePending: Boolean;
var
  Metrics: TGameDisplayMetrics;
begin
  InitializeGameVideo;
  Result := MobileUiEnabled <> DesiredMobileUi;
  if MobileUiEnabled then
  begin
    Metrics := GetGameDisplayMetrics;
    Result :=
        Result
            or (Metrics.Density <> UiDisplayMetrics.Density)
            or (Metrics.OutputSize.X <> UiDisplayMetrics.OutputSize.X)
            or (Metrics.OutputSize.Y <> UiDisplayMetrics.OutputSize.Y);
  end;
end;

function GameWindowUsesNativeRaster: Boolean;
begin
  // Android keeps full-resolution rendering with either layout. Desktop opts
  // into the same raster/input transform when using independently scaled UI.
  Result := GameWindowIsFullscreenOnly or GameMobileUiEnabled;
end;

function GameWindowUsesRenderResolution: Boolean;
begin
  InitializeGameVideo;
  // Browser and Android surfaces belong to the host. Resolution settings choose
  // the game's layout, without changing the display's physical resolution.
  Result := BrowserWindow or FullscreenOnlyWindow;
end;

procedure GetGameAutomaticLayoutSize(MinWidth, MinHeight: Integer; out Width, Height: Integer);
var
  Metrics: TGameDisplayMetrics;
  Scale: Double;
begin
  Metrics := GetGameDisplayMetrics;
  Width := Metrics.OutputSize.X;
  Height := Metrics.OutputSize.Y;
  if (Width <= 0) or (Height <= 0) then
  begin
    Width := MinWidth;
    Height := MinHeight;
  end;
  // Mobile UI requests one dp per source pixel; desktop UI uses output pixels.
  // Both retain the complete minimum layout. Continuous fitting avoids size
  // jumps between displays with equivalent dp dimensions.
  Scale := 1;
  if GameMobileUiEnabled then
    Scale := Max(1.0, Metrics.Density);
  Scale := Min(Scale, Min(Width / MinWidth, Height / MinHeight));
  Width := Max(MinWidth, Round(Width / Scale));
  Height := Max(MinHeight, Round(Height / Scale));
end;

function GetGameDisplayMetrics: TGameDisplayMetrics;
var
  Mode: TSDL_DisplayMode;
begin
  InitializeGameVideo;
  Result := Default(TGameDisplayMetrics);
  Result.Density := MobileDensity;
{$IFDEF SWITCH}
  // The handheld's 720p panel needs larger touch targets than a TV layout.
  if SwitchHandheld <> 0 then
    Result.Density := 1.5 * MobileDensity;
{$ENDIF}
  Result.TouchSlop := TouchSlop;
  if GameSDLWindow <> nil then
  begin
    SDL_GetWindowSize(GameSDLWindow, Result.WindowSize.X, Result.WindowSize.Y);
    SDL_GetWindowSizeInPixels(GameSDLWindow, Result.OutputSize.X, Result.OutputSize.Y);
    // Desktop UI sizes use window points, including Retina's backing scale.
    // Keep Android's supplied density: its window points are physical pixels.
    if not FullscreenOnlyWindow then
      Result.Density := Max(1.0, Result.OutputSize.X / Max(1, Result.WindowSize.X));
  end
  else
  begin
    Mode := Default(TSDL_DisplayMode);
    if SDL_GetCurrentDisplayMode(0, Mode) < 0 then
    begin
      Mode := Default(TSDL_DisplayMode);
      // Zero dimensions select the caller's minimum layout.
      if not DisplayModeWarningLogged then
        LogGameMessage(gllWarning, 'video', 'SDL_GetCurrentDisplayMode(display=0): ' + GameSDLErrorMessage);
      DisplayModeWarningLogged := True;
    end
    else
      DisplayModeWarningLogged := False;
    Result.OutputSize := Types.Point(Mode.W, Mode.H);
{$IFDEF SWITCH}
    // SDL's Switch backend reports 1080p as its initial desktop mode even
    // when undocked. Match the physical surface before creating the window.
    if SwitchHandheld <> 0 then
      Result.OutputSize := Types.Point(1280, 720);
{$ENDIF}
    Result.WindowSize := Result.OutputSize;
  end;
end;

function CalculateGamePresentation(const Metrics: TGameDisplayMetrics; Width, Height: Integer): TGamePresentation;
var
  W, H: Integer;
  Scale: Double;
begin
  Result.Metrics := Metrics;
  Result.LogicalSize := Types.Point(Max(1, Width), Max(1, Height));
  W := Max(1, Metrics.OutputSize.X);
  H := Max(1, Metrics.OutputSize.Y);
  Scale := Min(W / Result.LogicalSize.X, H / Result.LogicalSize.Y);
  Width := Min(W, Max(1, Round(Result.LogicalSize.X * Scale)));
  Height := Min(H, Max(1, Round(Result.LogicalSize.Y * Scale)));
  Result.OutputRect.Left := (W - Width) div 2;
  Result.OutputRect.Top := (H - Height) div 2;
  Result.OutputRect.Right := Result.OutputRect.Left + Width;
  Result.OutputRect.Bottom := Result.OutputRect.Top + Height;
end;

procedure TGamePresentation.OutputToLogical(X, Y: Double; out LogicalX, LogicalY: Double);
begin
  LogicalX := (X - OutputRect.Left) * LogicalSize.X / (OutputRect.Right - OutputRect.Left);
  LogicalY := (Y - OutputRect.Top) * LogicalSize.Y / (OutputRect.Bottom - OutputRect.Top);
end;

function TGamePresentation.WindowToLogical(X, Y: Integer): TPoint;
var
  LX, LY: Double;
begin
  OutputToLogical(X * Metrics.OutputSize.X / Max(1, Metrics.WindowSize.X), Y * Metrics.OutputSize.Y / Max(1, Metrics.WindowSize.Y), LX, LY);
  Result := Types.Point(Floor(LX), Floor(LY));
end;

function TGamePresentation.LogicalToWindow(X, Y: Integer): TPoint;
begin
  Result.X :=
      Round(
          (OutputRect.Left + X * (OutputRect.Right - OutputRect.Left) / LogicalSize.X) * Metrics.WindowSize.X / Max(1, Metrics.OutputSize.X)
      );
  Result.Y :=
      Round(
          (OutputRect.Top + Y * (OutputRect.Bottom - OutputRect.Top) / LogicalSize.Y) * Metrics.WindowSize.Y / Max(1, Metrics.OutputSize.Y)
      );
end;

function TGamePresentation.PixelScale: Double;
begin
  Result := Min((OutputRect.Right - OutputRect.Left) / LogicalSize.X, (OutputRect.Bottom - OutputRect.Top) / LogicalSize.Y);
end;

function GetGamePresentationRect(Width, Height: Integer): TRect;
begin
  Result := CalculateGamePresentation(GetGameDisplayMetrics, Width, Height).OutputRect;
end;

procedure GetGameWindowLogicalSize(out Width, Height: Integer);
begin
  Width := LogicalWidth;
  Height := LogicalHeight;
end;

function GetGameWindowPixelScale: Single;
begin
  Result := 1;
  if (GameSDLWindow = nil) or (LogicalWidth <= 0) or (LogicalHeight <= 0) then
    Exit;
  Result := CalculateGamePresentation(GetGameDisplayMetrics, LogicalWidth, LogicalHeight).PixelScale;
end;

function GetGameUiPresentation: TGamePresentation;
begin
  Result := CalculateGamePresentation(UiDisplayMetrics, LogicalWidth, LogicalHeight);
end;

function GetGameMobileUiScale(DpPerSourcePixel: Single): Single;
var
  Scale: Double;
begin
  // Source artwork size -> game-logical size. Callers bound this desired dp
  // scale to their usable area; raster resolution and world zoom stay separate.
  Result := 1;
  if GameMobileUiEnabled then
  begin
    Scale := 1;
    if (LogicalWidth > 0) and (LogicalHeight > 0) then
      Scale := GetGameUiPresentation.PixelScale;
    Result := UiDisplayMetrics.Density * DpPerSourcePixel / Scale;
  end;
end;

{$IFDEF MATRIX_HOSTED}
procedure SetGameVSync(Enabled: Boolean);
begin
  GameWindowVSync := Enabled;
  if GameGpuActive and (GameGpuGeneration = GameTextureGeneration) and (GpuVSync(Ord(Enabled)) < 0) then
    LogGameMessage(gllWarning, 'video', 'Cannot set graphics swap interval: ' + GameSDLErrorMessage);
end;

procedure PrepareGameDevice;
var
  Generation: LongInt;
begin
  // An event can arrive while the driver is restoring the device. Stamp
  // resources with the generation actually restored, leaving later events pending.
  Generation := GameTextureGeneration;
  if GameGpuActive and (GameGpuGeneration <> Generation) then
  begin
    // A failed native reset closes the device.
    GameGpuActive := False;
    CheckGameSDL(GpuReset, 'Restoring game graphics');
    GameGpuGeneration := Generation;
    GameGpuActive := True;
    SetGameVSync(GameWindowVSync);
  end;
end;
{$ENDIF}

procedure LogGameVideoDiagnostics;
var
  RendererInfo: TSDL_RendererInfo;
  Metrics: TGameDisplayMetrics;
  OutputWidth, OutputHeight: Integer;
  RendererSize, Description: UnicodeString;
  ModeFlags: Cardinal;
begin
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
  begin
    Description := 'Renderer: Sokol ' + UTF8Decode(UTF8String(GpuBackend)) + ' maximum-texture=' + IntToStr(GpuLimit);
    if (LastVideoLog.TextureGeneration <> GameTextureGeneration) or (LastVideoLog.RendererDescription <> Description) then
      LogGameVideo(Description);
    LastVideoLog.RendererDescription := Description;
  end
  else
{$ENDIF}
    if SDL_GetRendererInfo(GameSDLRenderer, RendererInfo) < 0 then
    begin
      LogGameMessage(gllWarning, 'video', 'SDL_GetRendererInfo: ' + GameSDLErrorMessage);
      LastVideoLog.RendererDescription := '';
    end
    else
    begin
      Description :=
          'Renderer: name='
              + UTF8Decode(UTF8String(RendererInfo.Name))
              + ' flags=$'
              + IntToHex(RendererInfo.Flags, 8)
              + ' maximum-texture='
              + IntToStr(RendererInfo.MaxTextureWidth)
              + 'x'
              + IntToStr(RendererInfo.MaxTextureHeight);
      if (LastVideoLog.Renderer <> GameSDLRenderer)
          or (LastVideoLog.TextureGeneration <> GameTextureGeneration)
          or (LastVideoLog.RendererDescription <> Description) then
        LogGameVideo(Description);
      LastVideoLog.RendererDescription := Description;
    end;
  LastVideoLog.Renderer := GameSDLRenderer;
  LastVideoLog.TextureGeneration := GameTextureGeneration;
  if GameSDLWindow = nil then
  begin
    Description := 'Window diagnostics unavailable: no SDL window';
    if LastVideoLog.WindowDescription <> Description then
      LogGameVideo(Description);
    LastVideoLog.WindowDescription := Description;
    LastVideoLog.Window := nil;
    LastVideoLog.ModeFlags := 0;
    Exit;
  end;
  Metrics := Default(TGameDisplayMetrics);
  SDL_GetWindowSize(GameSDLWindow, Metrics.WindowSize.X, Metrics.WindowSize.Y);
  SDL_GetWindowSizeInPixels(GameSDLWindow, Metrics.OutputSize.X, Metrics.OutputSize.Y);
{$IFDEF MATRIX_HOSTED}
  if GameGpuActive then
    RendererSize := IntToStr(Metrics.OutputSize.X) + 'x' + IntToStr(Metrics.OutputSize.Y) + ' pixels'
  else
{$ENDIF}
    if SDL_GetRendererOutputSize(GameSDLRenderer, OutputWidth, OutputHeight) < 0 then
    begin
      LogGameMessage(gllWarning, 'video', 'SDL_GetRendererOutputSize: ' + GameSDLErrorMessage);
      RendererSize := 'unavailable';
    end
    else
      RendererSize := IntToStr(OutputWidth) + 'x' + IntToStr(OutputHeight) + ' pixels';
  ModeFlags := SDL_GetWindowFlags(GameSDLWindow) and DiagnosticWindowModeFlags;
  Description :=
      Format(
              'Window state: window=%dx%d points drawable=%dx%d pixels ',
              [Metrics.WindowSize.X, Metrics.WindowSize.Y, Metrics.OutputSize.X, Metrics.OutputSize.Y])
          + 'renderer='
          + RendererSize
          + Format(
              ' logical=%dx%d high-dpi=%s',
              [LogicalWidth, LogicalHeight, BoolToStr((ModeFlags and SDL_WINDOW_ALLOW_HIGHDPI) <> 0, True)])
          + ' mode-flags=$'
          + IntToHex(ModeFlags, 8);
  if (LastVideoLog.Window <> GameSDLWindow) or (LastVideoLog.WindowDescription <> Description) then
    LogGameVideo(Description);
  LastVideoLog.WindowDescription := Description;
  LastVideoLog.Window := GameSDLWindow;
  LastVideoLog.ModeFlags := ModeFlags;
end;

function GameDisplayIndex: Integer;
begin
  Result := 0;
  if GameSDLWindow <> nil then
    Result := Max(0, SDL_GetWindowDisplayIndex(GameSDLWindow));
end;

function GameDisplayRefreshRate: Cardinal;
var
  Mode: TSDL_DisplayMode;
begin
  // Borderless fullscreen and ordinary windows use the same desktop mode.
  if (SDL_GetCurrentDisplayMode(GameDisplayIndex, Mode) = 0) and (Mode.RefreshRate > 0) then
    Exit(Mode.RefreshRate);
  Result := 0;
end;

function GetDesktopClientBounds(out Bounds: TSDL_Rect): Boolean;
var
  Top, Left, Bottom, Right: Integer;
begin
  if SDL_GetDisplayUsableBounds(GameDisplayIndex, Bounds) <> 0 then
    Exit(False);
  if GameSDLWindow <> nil then
  begin
    // SDL returns zero borders before the window manager adds decorations.
    SDL_GetWindowBordersSize(GameSDLWindow, Top, Left, Bottom, Right);
    Inc(Bounds.X, Left);
    Inc(Bounds.Y, Top);
    Dec(Bounds.W, Left + Right);
    Dec(Bounds.H, Top + Bottom);
  end;
  Result := (Bounds.W > 0) and (Bounds.H > 0);
end;

function GetGameDesktopLayoutSize(Windowed: Boolean; out Width, Height: Integer): Boolean;
var
  Bounds: TSDL_Rect;
begin
  if GameWindowUsesRenderResolution then
    Exit(False);
  if Windowed then
  begin
    if not GetDesktopClientBounds(Bounds) then
      Exit(False);
  end
  else if (GameSDLWindow <> nil) and ((SDL_GetWindowFlags(GameSDLWindow) and SDL_WINDOW_FULLSCREEN_DESKTOP) <> 0) then
    // The actual fullscreen surface can exclude a camera cutout.
    SDL_GetWindowSize(GameSDLWindow, Bounds.W, Bounds.H)
  else if SDL_GetDisplayBounds(GameDisplayIndex, Bounds) <> 0 then
    Exit(False);
  // Smaller desktops scale the minimum logical layout to fit the window.
  Width := Max(1024, Bounds.W);
  Height := Max(720, Bounds.H);
  Result := (Bounds.W > 0) and (Bounds.H > 0);
end;

procedure FitGameWindowToDesktop;
var
  WindowSize, Size, Position, FittedPosition: TPoint;
  Bounds: TSDL_Rect;
  Scale: Double;
  HasBounds: Boolean;
begin
  if (GameSDLWindow = nil)
      or BrowserWindow
      or FullscreenOnlyWindow
      or ((SDL_GetWindowFlags(GameSDLWindow) and SDL_WINDOW_FULLSCREEN_DESKTOP) <> 0) then
    Exit;
  SDL_GetWindowSize(GameSDLWindow, WindowSize.X, WindowSize.Y);
  // Resolution is the game canvas, including fixed-size artwork and hit tests.
  // One layout unit occupies one desktop point; SDL scales presentation to the
  // backing pixels. Oversized layouts are resolved before building the UI.
  Size := Types.Point(Max(1, LogicalWidth), Max(1, LogicalHeight));
  HasBounds := GetDesktopClientBounds(Bounds);
  if HasBounds then
  begin
    Scale := Min(1.0, Min(Bounds.W / Size.X, Bounds.H / Size.Y));
    Size.X := Max(1, Floor(Size.X * Scale));
    Size.Y := Max(1, Floor(Size.Y * Scale));
  end;
  if (Size.X <> WindowSize.X) or (Size.Y <> WindowSize.Y) then
    SDL_SetWindowSize(GameSDLWindow, Size.X, Size.Y);
  if HasBounds then
  begin
    SDL_GetWindowPosition(GameSDLWindow, Position.X, Position.Y);
    FittedPosition.X := EnsureRange(Position.X, Bounds.X, Bounds.X + Bounds.W - Size.X);
    FittedPosition.Y := EnsureRange(Position.Y, Bounds.Y, Bounds.Y + Bounds.H - Size.Y);
    if (Position.X <> FittedPosition.X) or (Position.Y <> FittedPosition.Y) then
      SDL_SetWindowPosition(GameSDLWindow, FittedPosition.X, FittedPosition.Y);
  end;
end;

procedure CreateVideoSurface(Windowed, VSync: Boolean);
var
  Flags: Cardinal;
  Size: TPoint;
  ErrorText: UnicodeString;

  function CreateWindow(Options: Cardinal): PSDL_Window;
  begin
    LogGameVideo(Format('SDL_CreateWindow(size=%dx%d points, flags=$%s)', [Size.X, Size.Y, IntToHex(Options, 8)]));
    Result := SDL_CreateWindow('Rangers', SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, Size.X, Size.Y, Options);
  end;

begin
  Size := Types.Point(LogicalWidth, LogicalHeight);
{$IFDEF SWITCH}
  Size := GetGameDisplayMetrics.OutputSize;
{$ENDIF}
  Flags := SDL_WINDOW_ALLOW_HIGHDPI;
  if BrowserWindow or FullscreenOnlyWindow then
    Flags := Flags or SDL_WINDOW_RESIZABLE
  else
    Flags := Flags or SDL_WINDOW_HIDDEN;
{$IFDEF MATRIX_HOSTED}
  if UseGameGpu then
  begin
    GameSDLWindow := CreateWindow(Flags or Cardinal(GpuWindowFlags));
    if (GameSDLWindow <> nil) and (GpuOpen(GameSDLWindow, Ord(VSync)) = 0) then
    begin
      GameGpuActive := True;
      InterlockedIncrement(GameTargetGeneration);
      GameGpuGeneration := InterlockedIncrement(GameTextureGeneration);
      GameWindowVSync := VSync;
      Exit;
    end;
    LogGameMessage(gllWarning, 'video', 'Shared graphics device unavailable, falling back to SDL: ' + GameSDLErrorMessage);
    if GameSDLWindow <> nil then
      SDL_DestroyWindow(GameSDLWindow);
    GameSDLWindow := nil;
    UseGameGpu := False;
  end;
{$ENDIF}
  GameSDLWindow := CreateWindow(Flags);
  if GameSDLWindow = nil then
    RaiseGameSDLError(Format('SDL_CreateWindow(%dx%d points, flags=$%s)', [Size.X, Size.Y, IntToHex(Flags, 8)]));
  if Windowed then
    FitGameWindowToDesktop;
  Flags := SDL_RENDERER_ACCELERATED or SDL_RENDERER_TARGETTEXTURE;
  if VSync then
    Flags := Flags or SDL_RENDERER_PRESENTVSYNC;
  LogGameVideo(Format('SDL_CreateRenderer(accelerated, target textures, vsync=%s)', [BoolToStr(VSync, True)]));
  GameSDLRenderer := SDL_CreateRenderer(GameSDLWindow, -1, Flags);
  ErrorText := '';
  if GameSDLRenderer = nil then
  begin
    ErrorText := GameSDLErrorMessage;
    LogGameMessage(gllWarning, 'video', 'Accelerated renderer unavailable; trying software renderer: ' + ErrorText);
    LogGameVideo('SDL_CreateRenderer(software, target textures)');
    GameSDLRenderer := SDL_CreateRenderer(GameSDLWindow, -1, SDL_RENDERER_SOFTWARE or SDL_RENDERER_TARGETTEXTURE);
  end;
  if GameSDLRenderer = nil then
    RaiseGameSDLError('SDL_CreateRenderer(software, target textures); accelerated attempt: ' + ErrorText + '; software attempt');
end;

procedure ConfigureSDLRenderer(Width, Height, TargetGeneration: Integer; VSync: Boolean);
var
  PreviousTarget: PSDL_Texture;
begin
  // Native raster drawing uses our explicit integer viewport for both input
  // and presentation, avoiding SDL's separate floor-rounded viewport.
  PreviousTarget := SDL_GetRenderTarget(GameSDLRenderer);
  if TargetGeneration <> GameTargetGeneration then
    PreviousTarget := nil;
  CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, nil), 'SDL_SetRenderTarget(window)');
  try
    if GameWindowUsesNativeRaster then
      CheckGameSDL(SDL_RenderSetLogicalSize(GameSDLRenderer, 0, 0), 'SDL_RenderSetLogicalSize(0, 0)')
    else
      CheckGameSDL(SDL_RenderSetLogicalSize(GameSDLRenderer, Width, Height), Format('SDL_RenderSetLogicalSize(%d, %d)', [Width, Height]));
  except
    // A restoration error is secondary; preserve the configuration failure.
    try
      CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, PreviousTarget), 'SDL_SetRenderTarget(restore after configuration failure)');
    except
      if GameExceptionPreventsRecovery(ExceptObject) then
        VideoFaulted := True;
      LogCurrentGameException('video', 'Secondary failure restoring renderer target');
    end;
    raise;
  end;
  CheckGameSDL(SDL_SetRenderTarget(GameSDLRenderer, PreviousTarget), 'SDL_SetRenderTarget(restore)');
  CheckGameSDL(SDL_RenderSetVSync(GameSDLRenderer, Ord(VSync)), 'SDL_RenderSetVSync(' + IntToStr(Ord(VSync)) + ')');
end;

procedure OpenGameWindow(Width, Height: Integer; Windowed, VSync: Boolean);
var
  Flags: Cardinal;
  TargetGeneration: LongInt;
  Created: Boolean;
  Configuration: UnicodeString;
  CurrentModeFlags: Cardinal;
begin
  if VideoFaulted then
    raise Exception.Create('Video initialization cannot be retried after a native graphics fault');
  try
    InitializeGameVideo;
    // The browser controls canvas size and fullscreen through CSS and user gestures.
    if BrowserWindow then
      Windowed := True;
    if FullscreenOnlyWindow then
      Windowed := False;
    Configuration :=
        Format('Configure window: logical=%dx%d windowed=%s vsync=%s', [Width, Height, BoolToStr(Windowed, True), BoolToStr(VSync, True)]);
    CurrentModeFlags := 0;
    if GameSDLWindow <> nil then
      CurrentModeFlags := SDL_GetWindowFlags(GameSDLWindow) and DiagnosticWindowModeFlags;
    // Suppress duplicate descriptions only. The configuration calls below must
    // still run to restore SDL state after drawing, device resets and retries.
    if (LastVideoLog.Configuration <> Configuration)
        or (LastVideoLog.Window <> GameSDLWindow)
        or (LastVideoLog.Renderer <> GameSDLRenderer)
        or (LastVideoLog.ModeFlags <> CurrentModeFlags) then
      LogGameVideo(Configuration);
    TargetGeneration := GameTargetGeneration;
    LogicalWidth := Width;
    LogicalHeight := Height;
    if (GameSDLWindow <> nil) and (GameSDLRenderer = nil) and not GameGpuActive then
      CloseGameWindow;
    Created := GameSDLWindow = nil;
    if Created then
    begin
      try
        CreateVideoSurface(Windowed, VSync);
{$IFDEF SWITCH}
        // Switch SDL suppresses touch/mouse polling while text input is active.
        // The right-stick button opens the software keyboard explicitly.
        SDL_StopTextInput;
{$ELSE}
  {$IFDEF ANDROID}
        AndroidKeyboardSession := False;
        SDL_SetHint('SDL_ENABLE_SCREEN_KEYBOARD', '0');
        SDL_StartTextInput;
  {$ELSE}
        if MobileWindow then
        begin
          SDL_EventState(SDL_TEXTINPUT, SDL_ENABLE);
          SDL_EventState(SDL_TEXTEDITING, SDL_ENABLE);
        end
        else
          SDL_StartTextInput;
  {$ENDIF}
{$ENDIF}
      except
        if ExceptObject is Exception then
          AddGameExceptionContext(Exception(ExceptObject), 'Creating game window and renderer');
        // Native faults leave driver state unspecified. Do not call it again.
        if GameExceptionPreventsRecovery(ExceptObject) then
          raise;
        // Creation may raise through a native driver instead of returning nil.
        // Never leave a window that makes the next attempt skip renderer creation.
        try
          CloseGameWindow;
        except
          LogCurrentGameException('video', 'Secondary failure cleaning up window creation');
        end;
        raise;
      end;
    end;
    Flags := 0;
    if not Windowed then
      Flags := SDL_WINDOW_FULLSCREEN_DESKTOP;
{$IFNDEF SWITCH}
    // Switch has one fullscreen surface; desktop fullscreen would force 1080p.
    CheckGameSDL(SDL_SetWindowFullscreen(GameSDLWindow, Flags), 'SDL_SetWindowFullscreen(flags=' + IntToStr(Flags) + ')');
{$ENDIF}
    // Fit after leaving fullscreen, when SDL reports the restored window frame.
    // Browser and mobile surfaces keep their host-controlled dimensions.
    if Windowed then
      FitGameWindowToDesktop;
{$IFDEF MATRIX_HOSTED}
    if GameGpuActive then
    begin
      PrepareGameDevice;
      if not Created then
        SetGameVSync(VSync);
    end
    else
{$ENDIF}
      ConfigureSDLRenderer(Width, Height, TargetGeneration, VSync);
    if Created then
    begin
      // Only an active hardware cursor should make the system pointer visible.
      SDL_ShowCursor(SDL_DISABLE);
      if not BrowserWindow and not FullscreenOnlyWindow then
        SDL_ShowWindow(GameSDLWindow);
      // Resolve Auto again once the real surface and desktop decorations exist.
      HasPendingDisplayChange := True;
      // Wayland needs a buffer to map the window before the UI is ready.
{$IFDEF MATRIX_HOSTED}
      if GameGpuActive then
        CheckGameSDL(GpuBlank, 'Presenting initial game frame')
      else
{$ENDIF}
      begin
        CheckGameSDL(SDL_SetRenderDrawColor(GameSDLRenderer, 0, 0, 0, 255), 'SDL_SetRenderDrawColor');
        CheckGameSDL(SDL_RenderClear(GameSDLRenderer), 'SDL_RenderClear');
        SDL_RenderPresent(GameSDLRenderer);
      end;
    end;
    LogGameVideoDiagnostics;
    LastVideoLog.Configuration := Configuration;
  except
    if GameExceptionPreventsRecovery(ExceptObject) then
      VideoFaulted := True;
    if ExceptObject is Exception then
      AddGameExceptionContext(Exception(ExceptObject), 'Configuring game window');
    raise;
  end;
end;

procedure CloseGameWindow;
var
  Renderer: PSDL_Renderer;
  Window: PSDL_Window;
begin
  try
    LastVideoLog := Default(TGameVideoLogSnapshot);
    Renderer := GameSDLRenderer;
    Window := GameSDLWindow;
    SyncSystemCursor(False);
    // Clear ownership before native teardown, which itself may raise.
    GameSDLRenderer := nil;
    GameSDLWindow := nil;
{$IFDEF ANDROID}
    AndroidKeyboardSession := False;
{$ENDIF}
    TextInput := '';
    TextPosition := 0;
    CancelGamePointerInput;
    TouchMouseActive := False;
    PointerCursorActive := False;
    PendingDeactivation := False;
    HasPendingDisplayChange := False;
    if VideoFaulted then
      Exit;
    if Window <> nil then
      SDL_StopTextInput;
{$IFDEF MATRIX_HOSTED}
    if GameGpuActive then
    begin
      GameGpuActive := False;
      GpuClose;
    end;
{$ENDIF}
    if Renderer <> nil then
      SDL_DestroyRenderer(Renderer);
    if Window <> nil then
      SDL_DestroyWindow(Window);
  except
    if GameExceptionPreventsRecovery(ExceptObject) then
      VideoFaulted := True;
    if ExceptObject is Exception then
      AddGameExceptionContext(Exception(ExceptObject), 'Closing game window');
    raise;
  end;
end;

function KeyFromScanCode(ScanCode: Integer): Cardinal;
begin
  if (ScanCode >= 4) and (ScanCode <= 29) then
    Exit(ScanCode - 4 + Ord('A'));
  if (ScanCode >= 30) and (ScanCode <= 38) then
    Exit(ScanCode - 30 + Ord('1'));
  if (ScanCode >= 58) and (ScanCode <= 69) then
    Exit(ScanCode - 58 + 112);
  if (ScanCode >= 89) and (ScanCode <= 97) then
    Exit(ScanCode - 89 + 97);
  case ScanCode of
    225, 229: Result := 16;
    224, 228: Result := 17;
    226, 230: Result := 18;
    80: Result := 37;
    82: Result := 38;
    79: Result := 39;
    81: Result := 40;
    74: Result := 36;
    77: Result := 35;
    75: Result := 33;
    78: Result := 34;
    76: Result := 46;
    73: Result := 45;
    40, 88: Result := 13;
    41: Result := 27;
    44: Result := 32;
    42: Result := 8;
    43: Result := 9;
    39: Result := Ord('0');
    98: Result := 96;
    57: Result := 20;
    70: Result := 44;
    72: Result := 19;
    45: Result := 189;
    46: Result := 187;
    270: Result := VK_ESCAPE; // SDL_SCANCODE_AC_BACK, including Android Back.
    47: Result := 219;
    48: Result := 221;
    49: Result := 220;
    51: Result := 186;
    52: Result := 222;
    53: Result := 192;
    54: Result := 188;
    55: Result := 190;
    56: Result := 191;
    87: Result := 107;
    86: Result := 109;
    85: Result := 106;
    84: Result := 111;
    99: Result := 110;
  else
    Result := 0;
  end;
end;

function MouseKeys(State: Cardinal): Cardinal;
begin
  Result := 0;
  if State and 1 <> 0 then
    Result := Result or MK_LBUTTON;
  if State and 4 <> 0 then
    Result := Result or MK_RBUTTON;
  if State and 2 <> 0 then
    Result := Result or MK_MBUTTON;
  if GameKeyState(VK_SHIFT) < 0 then
    Result := Result or MK_SHIFT;
  if GameKeyState(VK_CONTROL) < 0 then
    Result := Result or MK_CONTROL;
end;

// Direct mouse queries and warps use window points, while SDL has already
// converted queued events to the logical resolution. Mirror the window's
// letterboxing here, independently of the currently selected render texture.
procedure WindowTransform(out Scale: Double; out OffsetX, OffsetY: Integer);
var
  Width, Height: Integer;
begin
  SDL_GetWindowSize(GameSDLWindow, Width, Height);
  Scale := Min(Width / Max(1, LogicalWidth), Height / Max(1, LogicalHeight));
  if Scale <= 0 then
    Scale := 1;
  OffsetX := Trunc((Width - LogicalWidth * Scale) / 2);
  OffsetY := Trunc((Height - LogicalHeight * Scale) / 2);
end;

// SDL_RenderSetLogicalSize transforms queued input only on the SDL path.
function UsesExplicitCoordinates: Boolean; inline;
begin
  Result := GameGpuActive or GameWindowUsesNativeRaster;
end;

function InputPresentation: TGamePresentation;
begin
  Result := CalculateGamePresentation(GetGameDisplayMetrics, LogicalWidth, LogicalHeight);
end;

function WindowPoint(X, Y: Integer): TPoint;
var
  Scale: Double;
  OffsetX, OffsetY: Integer;
  Presentation: TGamePresentation;
begin
  if UsesExplicitCoordinates then
  begin
    Presentation := InputPresentation;
    Exit(Presentation.WindowToLogical(X, Y));
  end;
  WindowTransform(Scale, OffsetX, OffsetY);
  Result := Types.Point(Floor((X - OffsetX) / Scale), Floor((Y - OffsetY) / Scale));
end;

function PollGameMessage(out Message: TGameMessage; RawInput: PSDL_Event): Boolean;
var
  Event: TSDL_Event;
  Step, X, Y, OffsetX, OffsetY: Integer;
  Amount, Scale, FingerX, FingerY: Double;
  Point: TPoint;
  Phase: TTouchPhase;
  Presentation: TGamePresentation;
{$IFDEF ANDROID}
  InputRect: TSDL_Rect;
{$ENDIF}

  procedure CancelInput;
  begin
    CancelGamePointerInput;
    TextInput := '';
    TextPosition := 0;
    Message.Message := WM_GAME_CANCEL_INPUT;
  end;

begin
{$IFDEF ANDROID}
  if AndroidKeyboardSession and (SDL_IsTextInputActive = 0) and (SDL_EventState(SDL_TEXTEDITING, SDL_QUERY) = SDL_DISABLE) then
  begin
    // SDL's UI-thread Back handler disables text and editing separately. Wait
    // for both, so it cannot disable editing after we restart hardware input.
    // At this point SDL has also requested editor cleanup.
    // Resume hardware text without showing the IME; the next button press starts
    // a new SDL-managed keyboard session with a fresh Android input connection.
    AndroidKeyboardSession := False;
    SDL_SetHint('SDL_ENABLE_SCREEN_KEYBOARD', '0');
    SDL_StartTextInput;
  end;
{$ENDIF}
{$IFDEF SWITCH}
  SwitchPollInput(GameSDLWindow);
  if HandheldMode <> (SwitchHandheld <> 0) then
  begin
    HandheldMode := SwitchHandheld <> 0;
    HasPendingDisplayChange := True;
    InterlockedIncrement(GameDisplayGeneration);
  end;
{$ENDIF}
  Result := True;
  Message := Default(TGameMessage);
  repeat
    if HasPendingDisplayChange then
    begin
      HasPendingDisplayChange := False;
      Message.Message := WM_GAME_DISPLAY_CHANGED;
      Exit;
    end;
    if PendingDeactivation then
    begin
      PendingDeactivation := False;
      Message.Message := WM_ACTIVATEAPP;
      Message.WParam := 0;
      Exit;
    end;
    if (RawInput = nil) and (Touch <> nil) and Touch.Poll(Message) then
    begin
      TouchMouseActive := True;
      TouchMouse := Types.Point(SmallInt(Message.LParam), SmallInt(Message.LParam shr 16));
      Exit;
    end;
    if TextPosition <= Length(TextInput) then
      if TextPosition > 0 then
      begin
        Message.Message := WM_CHAR;
        Message.WParam := Ord(TextInput[TextPosition]);
        Message.LParam := 1;
        Inc(TextPosition);
        Exit;
      end;
    if Abs(WheelRemainder) >= 1 then
    begin
      Step := Sign(WheelRemainder);
      WheelRemainder := WheelRemainder - Step;
      Message := WheelMessage;
      Message.WParam := Message.WParam or (Cardinal(Word(Step * WHEEL_DELTA)) shl 16);
      Exit;
    end;
    if HasPendingEvent then
    begin
      Event := PendingEvent;
      HasPendingEvent := False;
    end
    else if SDL_PollEvent(Event) = 0 then
      Break;
    // JNI overlay messages are queued by the native Android launcher. Check
    // their codes before our registered event (which may equal SDL_USEREVENT).
{$IFDEF ANDROID}
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $53524B42) then
    begin
      if AppInBackground or (GameSDLWindow = nil) then
        Continue;
      if AndroidKeyboardSession and (SDL_IsTextInputActive <> 0) then
      begin
        // Use the same editor cleanup and hardware-input recovery as Back.
        SDL_StopTextInput;
        Continue;
      end;
      InputRect := Default(TSDL_Rect);
      InputRect.W := 400;
      InputRect.H := 40;
      SDL_SetTextInputRect(@InputRect);
      // Leave keyboard management enabled until Back or the next button press
      // stops input and releases the hidden Java editor and its old contents.
      SDL_SetHint('SDL_ENABLE_SCREEN_KEYBOARD', '1');
      SDL_StartTextInput;
      AndroidKeyboardSession := True;
      Continue;
    end;
{$ENDIF}
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $53524143) then
    begin
      if AppInBackground
          or (ArcadeControls and 1 = 0)
          or (Cardinal(PtrUInt(Event.User.Data2)) and $FFFFFF00 <> ArcadeControls and $FFFFFF00) then
        Continue;
      Message.Message := WM_GAME_ARCADE_INPUT;
      Message.WParam := Cardinal(PtrUInt(Event.User.Data2)) and 3;
      Message.LParam := Integer(PtrInt(Event.User.Data1));
      Exit;
    end;
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $53524354) then
    begin
      CancelInput;
      Exit;
    end;
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $5352494D) then
    begin
      TouchMode := PtrInt(Event.User.Data1) and 3;
      Continue;
    end;
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $53524444) then
    begin
      // Java sends densityDpi; keep SDL hint reads and density changes on the
      // game thread, because SDL's hint storage is not thread-safe.
      if not MobileWindow or (PtrInt(Event.User.Data1) <= 0) then
        Continue;
      TouchSlop := EnsureRange(Round(TouchSlop * (PtrInt(Event.User.Data1) / 160.0) / MobileDensity), 1, 256);
      MobileDensity := PtrInt(Event.User.Data1) / 160.0;
      InterlockedIncrement(GameDisplayGeneration);
      Message.Message := WM_GAME_DISPLAY_CHANGED;
      Exit;
    end;
    if (Event.Kind = SDL_USEREVENT) and (Event.User.Code = $53525343) then
    begin
      if AppInBackground then
        Continue;
      Step := Sign(PtrInt(Event.User.Data1));
      if Step = 0 then
        Continue;
      // The Android controls overlay has no game-space coordinates. Resolve
      // its target here, after queued touches have updated the virtual cursor.
      // Touch-to-mouse synthesis is disabled, so SDL's mouse position is stale.
      GetGameMouse(Point);
      Message.Message := WM_MOUSEWHEEL;
      Message.WParam := MouseKeys(GameMouseState(nil, nil)) or (Cardinal(Word(Step * WHEEL_DELTA)) shl 16);
      Message.LParam := PackGamePoint(Point.X, Point.Y);
      Exit;
    end;
    if Event.Kind = PostedMessageType then
    begin
      Message.Message := Cardinal(Event.User.Code);
      Message.WParam := Cardinal(PtrUInt(Event.User.Data1));
      Message.LParam := Integer(PtrInt(Event.User.Data2));
      Exit;
    end;
    // Redraw the current SDL cursor before routing input to the campaign or Matrix.
    if (Event.Kind = SDL_APP_DIDENTERFOREGROUND)
        or ((Event.Kind = SDL_WINDOWEVENT) and (Event.Window.Event in [SDL_WINDOWEVENT_ENTER, SDL_WINDOWEVENT_FOCUS_GAINED])) then
      SDL_SetCursor(nil);
    if RawInput <> nil then
      case Event.Kind of
        SDL_KEYDOWN, SDL_KEYUP, SDL_MOUSEMOTION..SDL_MOUSEWHEEL, SDL_FINGERDOWN..SDL_FINGERMOTION:
        begin
          if AppInBackground then
            Continue;
          RawInput^ := Event;
          Message.Message := WM_GAME_RAW_INPUT;
          Exit;
        end;
        SDL_WINDOWEVENT:
          if Event.Window.Event in [SDL_WINDOWEVENT_ENTER, SDL_WINDOWEVENT_LEAVE] then
          begin
            RawInput^ := Event;
            Message.Message := WM_GAME_RAW_INPUT;
            Exit;
          end;
      end;
    case Event.Kind of
      SDL_APP_WILLENTERBACKGROUND, SDL_APP_DIDENTERBACKGROUND:
      begin
        if AppInBackground then
          Continue;
        HostState := hsBackground;
        CancelInput;
        PendingDeactivation := True;
        Exit;
      end;
      SDL_APP_DIDENTERFOREGROUND:
      begin
        HostState := hsActive;
        Message.Message := WM_ACTIVATEAPP;
        Message.WParam := 1;
        Exit;
      end;
      SDL_RENDER_TARGETS_RESET, SDL_RENDER_DEVICE_RESET:
      begin
{$IFDEF MATRIX_HOSTED}
        // Android and WebGL post this after restoring the context. Retire
        // old handles now, even if a close arrives before the next frame.
        if Event.Kind = SDL_RENDER_DEVICE_RESET then
          PrepareGameDevice;
{$ENDIF}
        Message.Message := WM_GAME_RENDER_RESET;
        Exit;
      end;
      SDL_QUIT_EVENT:
      begin
        Message.Message := WM_CLOSE;
        Exit;
      end;
      SDL_WINDOWEVENT:
        case Event.Window.Event of
          6, 18: // SDL_WINDOWEVENT_SIZE_CHANGED / DISPLAY_CHANGED (Retina scale can change).
          begin
            if Event.Window.Event = 18 then
              FitGameWindowToDesktop;
            if not GameWindowUsesNativeRaster and (Event.Window.Event <> 18) then
              Continue;
            Message.Message := WM_GAME_DISPLAY_CHANGED;
            Exit;
          end;
          3:
          begin
            Message.Message := WM_PAINT;
            Exit;
          end;
          SDL_WINDOWEVENT_FOCUS_LOST:
          begin
            if (BrowserWindow or FullscreenOnlyWindow) and not AppInBackground then
              HostState := hsInactive;
            CancelInput;
            PendingDeactivation := True;
            Exit;
          end;
          SDL_WINDOWEVENT_FOCUS_GAINED:
          begin
            // Only DIDENTERFOREGROUND can resume a withdrawn surface.
            if AppInBackground then
              Continue;
            if BrowserWindow or FullscreenOnlyWindow then
              HostState := hsActive;
            Message.Message := WM_ACTIVATEAPP;
            Message.WParam := 1;
            Exit;
          end;
          SDL_WINDOWEVENT_ENTER:
          begin
            GetGameMouse(Point);
            Message.Message := WM_MOUSEMOVE;
            Message.WParam := MouseKeys(GameMouseState(nil, nil));
            Message.LParam := PackGamePoint(Point.X, Point.Y);
            Exit;
          end;
          SDL_WINDOWEVENT_LEAVE:
          begin
            Message.Message := WM_MOUSELEAVE;
            Exit;
          end;
        end;
      SDL_KEYDOWN, SDL_KEYUP:
      begin
        Message.Message := WM_KEYDOWN;
        if Event.Kind = SDL_KEYUP then
          Message.Message := WM_KEYUP;
        Message.WParam := KeyFromScanCode(Event.Key.Keysym.ScanCode);
        Message.LParam := 1;
        if Event.Key.Repeated <> 0 then
          Message.LParam := Message.LParam or (1 shl 30);
        if Message.WParam <> 0 then
          Exit;
      end;
      SDL_TEXTINPUT:
      begin
        // The game consumes UTF-16 code units; SDL commits UTF-8 text.
        TextInput := UTF8Decode(PAnsiChar(@Event.Text.Text[0]));
        TextPosition := 1;
      end;
      SDL_MOUSEMOTION:
      begin
        if Event.Motion.Which = SDL_TOUCH_MOUSEID then
          Continue;
        TouchMouseActive := False;
        if (Event.Motion.XRel <> 0) or (Event.Motion.YRel <> 0) then
          PointerCursorActive := True;
        Message.Message := WM_MOUSEMOVE;
        Message.WParam := MouseKeys(CombinedMouseState(Event.Motion.State));
        Point := Types.Point(Event.Motion.X, Event.Motion.Y);
        if UsesExplicitCoordinates then
          Point := WindowPoint(Point.X, Point.Y);
        Message.LParam := PackGamePoint(Point.X, Point.Y);
        Exit;
      end;
      SDL_MOUSEBUTTONDOWN, SDL_MOUSEBUTTONUP:
      begin
        if Event.Button.Which = SDL_TOUCH_MOUSEID then
          Continue;
        TouchMouseActive := False;
        PointerCursorActive := True;
        case Event.Button.Button of
          1: Message.Message := WM_LBUTTONDOWN;
          2: Message.Message := WM_MBUTTONDOWN;
          3: Message.Message := WM_RBUTTONDOWN;
        else
          Continue;
        end;
        if Event.Kind = SDL_MOUSEBUTTONUP then
          Inc(Message.Message)
        else if Event.Button.Clicks = 2 then
          Inc(Message.Message, 2);
        Message.WParam := MouseKeys(GameMouseState(nil, nil));
        Point := Types.Point(Event.Button.X, Event.Button.Y);
        if UsesExplicitCoordinates then
          Point := WindowPoint(Point.X, Point.Y);
        Message.LParam := PackGamePoint(Point.X, Point.Y);
        Exit;
      end;
      SDL_MOUSEWHEEL:
      begin
        Amount := Event.Wheel.PreciseY;
        if Amount = 0 then
          Amount := Event.Wheel.Y;
        if IsNan(Amount) or IsInfinite(Amount) then
          Continue;
        // SDL already applied the user's natural-scroll preference.
        WheelRemainder := WheelRemainder + Amount;
        WheelMessage.Message := WM_MOUSEWHEEL;
        WheelMessage.WParam := MouseKeys(GameMouseState(@X, @Y));
        Point := Types.Point(Event.Wheel.MouseX, Event.Wheel.MouseY);
        if UsesExplicitCoordinates then
          Point := WindowPoint(Point.X, Point.Y);
        WheelMessage.LParam := PackGamePoint(Point.X, Point.Y);
      end;
      SDL_FINGERDOWN, SDL_FINGERMOTION, SDL_FINGERUP:
      begin
        if AppInBackground or (Event.Finger.TouchID = SDL_MOUSE_TOUCHID) then
          Continue;
        // Indirect trackpads already provide cursor/wheel events. Consuming
        // their raw contacts as touchscreen taps would produce duplicate clicks.
        if SDL_GetTouchDeviceType(Event.Finger.TouchID) <> SDL_TOUCH_DEVICE_DIRECT then
          Continue;
        Phase := tpMove;
        if Event.Kind = SDL_FINGERDOWN then
          Phase := tpDown
        else if Event.Kind = SDL_FINGERUP then
          Phase := tpUp;
        if UsesExplicitCoordinates then
        begin
          // With SDL's logical-size transform disabled, fingers are normalized
          // to the complete output. Use exactly the integer destination used by
          // presentation, including any intentional aspect-ratio letterbox.
          Presentation := InputPresentation;
          Presentation.OutputToLogical(
              Event.Finger.X * Presentation.Metrics.OutputSize.X,
              Event.Finger.Y * Presentation.Metrics.OutputSize.Y,
              FingerX,
              FingerY
          );
          Scale := Presentation.PixelScale;
        end
        else
        begin
          // Desktop SDL still transforms normalized fingers into logical space.
          Presentation.LogicalSize := Types.Point(LogicalWidth, LogicalHeight);
          FingerX := Event.Finger.X * LogicalWidth;
          FingerY := Event.Finger.Y * LogicalHeight;
          WindowTransform(Scale, OffsetX, OffsetY);
        end;
        // Reject contacts that begin outside the displayed game, but retain
        // their move/up events so dragging out of the view still releases it.
        // SDL clamps desktop/browser letterbox contacts to the normalized edge;
        // their original position is lost. Do not turn those into edge clicks.
        if (Phase = tpDown) and not UsesExplicitCoordinates and ((FingerX <= 0) or (FingerY <= 0)) then
          Continue;
        if (Phase = tpDown)
            and ((FingerX < 0) or (FingerX >= Presentation.LogicalSize.X) or (FingerY < 0) or (FingerY >= Presentation.LogicalSize.Y)) then
          Continue;
        PointerCursorActive := False;
{$IFDEF SWITCH}
        // Resume stick control from the last touch, without generating a
        // synthetic mouse event that would reveal the cursor again.
        SwitchTouchPosition(
            Round(Event.Finger.X * Presentation.Metrics.WindowSize.X),
            Round(Event.Finger.Y * Presentation.Metrics.WindowSize.Y)
        );
{$ENDIF}
        Touch.Feed(
            Phase,
            Event.Finger.TouchID,
            Event.Finger.FingerID,
            FingerX,
            FingerY,
            Max(4, TouchSlop / Scale),
            TouchMode,
            Event.Finger.Timestamp,
            GameDoubleClickTime
        );
      end;
    end;
  until False;
  SyncSystemCursor(True);
  if GameTickCount64 - LastTimerTick >= 100 then
  begin
    LastTimerTick := GameTickCount64;
    Message.Message := WM_TIMER;
    Message.WParam := 1;
    Exit;
  end;
  Result := False;
end;

function PostGameMessage(Message, WParam: Cardinal; LParam: Integer): Boolean;
var
  Event: TSDL_Event;
begin
  Event := Default(TSDL_Event);
  Event.Kind := PostedMessageType;
  Event.User.Code := Integer(Message);
  Event.User.Data1 := Pointer(PtrUInt(WParam));
  Event.User.Data2 := Pointer(PtrInt(LParam));
  Result := SDL_PushEvent(Event) = 1;
end;

function GameWindowActivity: TGameWindowActivity;
var
  Flags: Cardinal;
begin
  if (GameSDLWindow = nil) or AppInBackground then
    Exit(gwaSuspended);
  // A host can resume a surface without giving it keyboard focus. Desktop
  // focus, in contrast, is authoritative only after draining queued events.
  if BrowserWindow or FullscreenOnlyWindow then
  begin
    if HostState = hsActive then
      Exit(gwaActive);
    Exit(gwaSuspended);
  end;
  Flags := SDL_GetWindowFlags(GameSDLWindow);
  if Flags and (SDL_WINDOW_HIDDEN or SDL_WINDOW_MINIMIZED) <> 0 then
    Exit(gwaSuspended);
  if Flags and SDL_WINDOW_INPUT_FOCUS = 0 then
    Exit(gwaUnfocused);
  Result := gwaActive;
end;

function GameWindowFocused: Boolean;
begin
  Result := (GameSDLWindow <> nil) and not AppInBackground and (SDL_GetWindowFlags(GameSDLWindow) and SDL_WINDOW_INPUT_FOCUS <> 0);
end;

function GameKeyState(Key: Integer): SmallInt;
var
  Keys: PByte;
{$IFDEF SWITCH}
  ControllerKeys: PByte;
{$ENDIF}
  Count, Index, Mask: Integer;
begin
  Result := 0;
  if AppInBackground then
    Exit;
  if Key in [1, 2, 4] then
  begin
    Mask := 1;
    if Key = 2 then
      Mask := 4
    else if Key = 4 then
      Mask := 2;
    if GameMouseState(nil, nil) and Cardinal(Mask) <> 0 then
      Result := -32768;
    Exit;
  end;
  Keys := SDL_GetKeyboardState(@Count);
{$IFDEF SWITCH}
  ControllerKeys := SwitchKeyboardState;
{$ENDIF}
  for Index := 0 to Count - 1 do
    if ((Keys[Index] <> 0)
{$IFDEF SWITCH}
            or (ControllerKeys[Index] <> 0)
{$ENDIF}
        )
        and (KeyFromScanCode(Index) = Cardinal(Key)) then
      Exit(-32768);
end;

function GameDoubleClickTime: Cardinal;
var
  Value: PAnsiChar;
begin
  Value := SDL_GetHint('SDL_MOUSE_DOUBLE_CLICK_TIME');
  Result := 500;
  if Value <> nil then
    Result := StrToIntDef(string(Value), 500);
end;

procedure GetGameMouse(out Point: TPoint);
var
  X, Y, WindowX, WindowY: Integer;
begin
  if TouchMouseActive then
  begin
    Point := TouchMouse;
    Exit;
  end;
  if (GameSDLWindow <> nil) and DesktopMouseAvailable then
  begin
    // The original GetCursorPos + ScreenToClient also works outside the window.
    // SDL_GetMouseState stays at its last (clamped) position on mouse leave,
    // which would leave the software cursor painted along the window edge.
    SDL_GetGlobalMouseState(@X, @Y);
    SDL_GetWindowPosition(GameSDLWindow, WindowX, WindowY);
    Dec(X, WindowX);
    Dec(Y, WindowY);
  end
  else if (GameSDLWindow <> nil) and (SDL_GetMouseFocus <> GameSDLWindow) then
  begin
    // Without desktop coordinates, only the fact that the mouse is outside is
    // known. Keep its software image and hover hit tests outside the game too.
    Point := Types.Point(Low(SmallInt), Low(SmallInt));
    Exit;
  end
  else
    GameMouseState(@X, @Y);
  if (GameSDLRenderer = nil) and not GameGpuActive then
  begin
    Point := Types.Point(X, Y);
    Exit;
  end;
  Point := WindowPoint(X, Y);
end;

function GameMouseInWindow: Boolean;
begin
  Result := GameWindowFocused and (TouchMouseActive or (SDL_GetMouseFocus = GameSDLWindow));
end;

function GamePointerAllowsEdgeScroll: Boolean;
begin
  // Android uses explicit panning, including when a mouse is connected.
  // Elsewhere, a released finger must not act as a parked desktop cursor.
  // A newly focused canvas reports (0, 0) until its first mouse event.
  Result := not GameWindowIsMobile and GamePointerCursorVisible and not TouchMouseActive and (not BrowserWindow or PointerCursorActive);
end;

procedure WarpGameMouse(X, Y: Integer);
var
  OffsetX, OffsetY: Integer;
  Scale: Double;
  Presentation: TGamePresentation;
  Point: TPoint;
begin
  if TouchMouseActive then
  begin
    TouchMouse := Types.Point(X, Y);
    Exit;
  end;
  if (GameSDLRenderer = nil) and not GameGpuActive then
    Exit;
  if UsesExplicitCoordinates then
  begin
    Presentation := InputPresentation;
    Point := Presentation.LogicalToWindow(X, Y);
    SDL_WarpMouseInWindow(GameSDLWindow, Point.X, Point.Y);
    Exit;
  end;
  WindowTransform(Scale, OffsetX, OffsetY);
  SDL_WarpMouseInWindow(GameSDLWindow, Round(X * Scale) + OffsetX, Round(Y * Scale) + OffsetY);
end;

procedure SetGameWindowTitle(const Title: UnicodeString);
begin
  SDL_SetWindowTitle(GameSDLWindow, PAnsiChar(UTF8Encode(Title)));
end;

procedure MinimizeGameWindow;
begin
  SDL_MinimizeWindow(GameSDLWindow);
end;

function OpenGameURL(const URL: UnicodeString): Boolean;
var
  Target: UTF8String;
begin
  // Local documents need normalized paths and URI escaping, especially for
  // mod directories containing spaces or the game's backslash separators.
  Target := UTF8Encode(URL);
  if Pos('://', Target) = 0 then
    Target := FilenameToURI(UTF8Encode(ExpandFileName(NativeGamePath(URL))));
  // Opening an external document is optional platform functionality. Failure
  // must not unwind the current game session (Switch has no URL handler).
  Result := SDL_OpenURL(PAnsiChar(Target)) = 0;
end;

function GetGameClipboard: UnicodeString;
var
  Text: PAnsiChar;
begin
  Text := SDL_GetClipboardText;
  try
    Result := UTF8Decode(Text);
  finally
    SDL_free(Text);
  end;
end;

procedure SetGameClipboard(const Text: UnicodeString);
begin
  CheckGameSDL(SDL_SetClipboardText(PAnsiChar(UTF8Encode(Text))), 'SDL_SetClipboardText');
end;

procedure DiscardGameTextCharacter;
var
  Event: TSDL_Event;
begin
  // Opening encyclopedia search with I must not insert that hotkey into the edit.
  // Remove one UTF-16 character, retaining any remainder of an SDL text commit.
  if (TextPosition > 0) and (TextPosition <= Length(TextInput)) then
  begin
    Inc(TextPosition);
    Exit;
  end;
  if HasPendingEvent and (PendingEvent.Kind = SDL_TEXTINPUT) then
  begin
    Event := PendingEvent;
    HasPendingEvent := False;
  end
  else if SDL_PeepEvents(@Event, 1, 2, SDL_TEXTINPUT, SDL_TEXTINPUT) <> 1 then
    Exit;
  TextInput := UTF8Decode(PAnsiChar(@Event.Text.Text[0]));
  TextPosition := 2;
end;

function GameMessagesPending: Boolean;
begin
  Result :=
      HasPendingEvent
          or PendingDeactivation
          or HasPendingDisplayChange
          or ((Touch <> nil) and Touch.Pending)
          or (TextPosition > 0) and (TextPosition <= Length(TextInput))
          or (Abs(WheelRemainder) >= 1)
          or (SDL_HasEvents(0, $FFFF) <> 0);
end;

procedure WaitGameMessages(Timeout: Cardinal);
begin
  if GameMessagesPending then
    Exit;
  // Waiting must not consume an input message; deliver it in the next UI pump.
  HasPendingEvent := SDL_WaitEventTimeout(PendingEvent, Min(Timeout, Cardinal(High(Integer)))) = 1;
end;

function GameMessageBox(const Text, Title: UnicodeString; Options: Cardinal): Integer;
var
  Data: TSDL_MessageBoxData;
  Buttons: array[0..1] of TSDL_MessageBoxButton;
  TextUtf8, TitleUtf8: UTF8String;
begin
  TextUtf8 := UTF8Encode(Text);
  TitleUtf8 := UTF8Encode(Title);
  Data := Default(TSDL_MessageBoxData);
  FillChar(Buttons, SizeOf(Buttons), 0);
  Data.Flags := $40;
  if Options and $10 <> 0 then
    Data.Flags := $10;
  Data.Window := GameSDLWindow;
  Data.Title := PAnsiChar(TitleUtf8);
  Data.Message := PAnsiChar(TextUtf8);
  Buttons[0].Flags := 1;
  Buttons[0].ID := 1;
  Buttons[0].Text := 'OK';
  Buttons[1].Flags := 2;
  Buttons[1].ID := 2;
  Buttons[1].Text := 'Cancel';
  Data.ButtonCount := 1;
  if Options and $F <> 0 then
    Data.ButtonCount := 2;
  if Options and $F = 4 then
  begin
    Buttons[0].ID := 6;
    Buttons[0].Text := 'Yes';
    Buttons[1].ID := 7;
    Buttons[1].Text := 'No';
  end;
  Data.Buttons := @Buttons;
  SyncSystemCursor(False);
  CheckGameSDL(SDL_ShowMessageBox(Data, Result), 'SDL_ShowMessageBox');
  if Result < 0 then
    Result := Buttons[Data.ButtonCount - 1].ID;
end;

procedure ShowGameDialog(const Text: UnicodeString);
begin
  SyncSystemCursor(False);
  CheckGameSDL(SDL_ShowSimpleMessageBox($10, 'Space Rangers', PAnsiChar(UTF8Encode(Text)), GameSDLWindow), 'SDL_ShowSimpleMessageBox');
end;

finalization
  try
    CloseGameWindow;
  except
    LogCurrentGameException('video', 'Closing game window during shutdown');
  end;
  FreeAndNil(Touch);
  if VideoInitialized and not VideoFaulted then
  begin
    try
      SDL_DelEventWatch(WatchRendererReset, nil);
      SDL_QuitSubSystem(SDL_INIT_VIDEO or SDL_INIT_TIMER);
    except
      LogCurrentGameException('video', 'Shutting down SDL video');
    end;
  end;
end.
