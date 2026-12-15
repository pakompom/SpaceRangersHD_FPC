unit MatrixSession;

{$I GameOptions.inc}

interface

uses
  aGalaxyStruct;

type
  TRobotDisplaySettings = record
    ShowStencilShadows: Boolean;
    ShowProjShadows: Boolean;
    SelectEx: Boolean;
    LandTexturesGloss: Boolean;
    ObjTexturesGloss: Boolean;
    SoftwareCursor: Boolean;
    Sky: Byte;
    RobotShadow: Byte;
    ScreenWidth: Integer;
    ScreenHeight: Integer;
    Anisotropy: Integer;
    MaxDistance: Single;
  end;

{$IFDEF MATRIX_HOSTED}
  TMatrixOptions = record
    Display: TRobotDisplaySettings;
    Samples: Integer;
    Brightness, Contrast: Single;
    VSync, Sound, Music: Boolean;
    DrawProgress: procedure(Fraction: Single);
  end;

function RunHostedBattle(
    const Options: TMatrixOptions;
    const DataRoot, Language: WideString;
    const Request: TPlanetBattleRequest
): TPlanetBattleResult;
{$ENDIF}

implementation

{$IFDEF MATRIX_HOSTED}
uses
  SysUtils,
  SDL2,
  GameInput,
  GameWindow,
  GameAudio,
  GameGPU,
  GameGraphics,
  GameSystem,
  GameDiagnostics,
  Types,
  GR_Music,
  MatrixText,
  GR_Main,
  GR_Sound,
  GR_GraphBuf,
  GlobalsV;

type
  TRobotTextImage = record
    Buffer: TGraphBufGR;
    Pixels: Pointer;
    Pitch: Integer;
    Width: Integer;
    Height: Integer;
  end;

  PRobotTextImage = ^TRobotTextImage;

  // Private service table shared with MatrixPlatform/Battle.hpp.
  TMatrixServices = record
    CreateSound: function(Name: PWideChar; Group, Looping: Integer): TSoundBufferControl; stdcall;
    FreeSound: procedure(Sound: TSoundBufferControl); stdcall;
    StartSound: procedure(Sound: TSoundBufferControl); stdcall;
    IsSoundPlaying: function(Sound: TSoundBufferControl): Integer; stdcall;
    SetSoundVolume: procedure(Sound: TSoundBufferControl; Value: Single); stdcall;
    SetSoundPan: procedure(Sound: TSoundBufferControl; Value: Single); stdcall;
    RenderText:
        procedure(
            Text, FontName: PWideChar;
            Color: Cardinal;
            Width, Height, AlignX, AlignY, Wrap, OffsetX, OffsetY: Integer;
            Clip: PRect;
            Image: PRobotTextImage
        ); stdcall;
    FreeText: procedure(Image: PRobotTextImage); stdcall;
    SetProgress: function(Fraction: Single): Integer; stdcall;
    GetMusicVolume: function: Single; stdcall;
    SetMusicVolume: procedure(Value: Single); stdcall;
  end;

  {$IF (SizeOf(TRobotDisplaySettings) <> 24) or (SizeOf(TMatrixServices) <> 11 * SizeOf(Pointer))}
    {$FATAL Incompatible MatrixGame settings or service table}
  {$ENDIF}

  // MatrixGame/Hosted/Session.hpp and SDL2/Runtime.hpp.
  TMatrixLaunch = record
    Version, Size, SettingsSize, Seed: Cardinal;
    DataRoot, WriteRoot: PAnsiChar;
    Map, Language, Briefing, Victory, Defeat, Planet: PWideChar;
    Settings: ^TRobotDisplaySettings;
    Callbacks: ^TMatrixServices;
  end;

  TMatrixViewport = record
    WindowWidth, WindowHeight, OutputWidth, OutputHeight, X, Y, W, H: Integer;
    Density: Single;
  end;

  TMatrixPlatform = record
    Size, EventSize, Rate, Flags: Cardinal;
    Poll: function(Event: PSDL_Event): Integer; cdecl;
    Wait: procedure(Timeout: Cardinal); cdecl;
    Acquire: function(out View: TMatrixViewport): Pointer; cdecl;
    Present: function(Screenshot: Integer): Integer; cdecl;
  end;

  TMatrixError = record
    Message: array[0..1023] of AnsiChar;
  end;

  TMatrixSession = record
    Options: TMatrixOptions;
    Failure: TGameExceptionReport;
    NextProgressTick: QWord;
    Suspended, Closing, DisplayChanged, ResetPending: Boolean;
  end;

  {$IF (SizeOf(TMatrixLaunch) <> 16 + 10 * SizeOf(Pointer)) or (SizeOf(TMatrixPlatform) <> 16 + 4 * SizeOf(Pointer))}
    {$FATAL Incompatible MatrixGame launch record}
  {$ENDIF}
  {$IF (SizeOf(TMatrixViewport) <> 36) or (SizeOf(TPlanetBattleStatistics) <> 24)}
    {$FATAL Incompatible MatrixGame display or statistics record}
  {$ENDIF}

function MatrixRun(
    constref Launch: TMatrixLaunch;
    constref Platform: TMatrixPlatform;
    out Stats: TPlanetBattleStatistics;
    out Error: TMatrixError
): Integer; cdecl; external GameGpuLibrary name 'matrix_run';

var
  CurrentSession: ^TMatrixSession;

procedure CaptureBattleFailure;
begin
  // Never unwind an FPC exception through C++. Retain the first backtrace.
  if (CurrentSession <> nil) and (CurrentSession.Failure = nil) then
    CurrentSession.Failure := CaptureGameException('Planetary battle callback');
end;

const
  NativeCursor = 1;
  MobileDevice = 2;
  MobileUi = 4;
  PollFailed = -1;
  PollEmpty = 0;
  PollEvent = 1;
  PollCancel = 2;
  PollSuspend = 3;
  PollResume = 4;
  PollClose = 5;

function PollInput(Event: PSDL_Event): Integer; cdecl;
var
  Msg: TGameMessage;
begin
  try
    if CurrentSession.Failure <> nil then
      Exit(PollFailed);
    if CurrentSession.Closing then
      Exit(PollClose);
    while PollGameMessage(Msg, Event) do
      case Msg.Message of
        WM_GAME_RAW_INPUT: Exit(PollEvent);
        WM_CLOSE, WM_DESTROY, WM_QUIT:
        begin
          CurrentSession.Closing := True;
          Exit(PollClose);
        end;
        WM_ACTIVATEAPP:
        begin
          CurrentSession.Suspended := Msg.WParam = 0;
          if CurrentSession.Suspended then
            Exit(PollSuspend);
          Exit(PollResume);
        end;
        WM_GAME_CANCEL_INPUT, WM_GAME_DISPLAY_CHANGED, WM_GAME_RENDER_RESET:
        begin
          CurrentSession.DisplayChanged := CurrentSession.DisplayChanged or (Msg.Message = WM_GAME_DISPLAY_CHANGED);
          CurrentSession.ResetPending := CurrentSession.ResetPending or (Msg.Message = WM_GAME_RENDER_RESET);
          Exit(PollCancel);
        end;
      end;
    Result := PollEmpty;
  except
    CaptureBattleFailure;
    Result := PollFailed;
  end;
end;

procedure WaitInput(Timeout: Cardinal); cdecl;
begin
  try
    WaitGameMessages(Timeout);
  except
    CaptureBattleFailure;
  end;
end;

function RobotSetProgress(Fraction: Single): Integer; stdcall;
var
  Tick: QWord;
  Event: TSDL_Event;
begin
  Result := 0;
  try
    if CurrentSession.Failure <> nil then
      Exit;
    Tick := GetTickCount64;
    if (Fraction < 1) and (Tick < CurrentSession.NextProgressTick) then
      Exit(1);
    CurrentSession.NextProgressTick := Tick + 33;
    // Discard loading input and wait while the mobile surface is withdrawn.
    // Return zero to unwind the loader before it touches a failed device.
    repeat
      case PollInput(@Event) of
        PollFailed, PollClose: Exit;
        PollEmpty:
          if CurrentSession.Suspended then
            WaitGameMessages(100)
          else
            Break;
      end;
    until False;
    CurrentSession.Options.DrawProgress(Fraction);
    Result := 1;
  except
    CaptureBattleFailure;
  end;
end;

function RobotCreateSound(Name: PWideChar; Group, Looping: Integer): TSoundBufferControl; stdcall;
begin
  Result := nil;
  if not CurrentSession.Options.Sound or (SoundManager = nil) then
    Exit;
  try
    Result := TSoundBufferControl.Create;
    Result.Configure(WideString(Name), Group, Looping <> 0);
  except
    CaptureBattleFailure;
    FreeAndNil(Result);
  end;
end;

procedure RobotFreeSound(Sound: TSoundBufferControl); stdcall;
begin
  try
    Sound.Free;
  except
    CaptureBattleFailure;
  end;
end;

procedure RobotStartSound(Sound: TSoundBufferControl); stdcall;
begin
  try
    if Sound <> nil then
      Sound.Play;
  except
    CaptureBattleFailure;
  end;
end;

function RobotIsSoundPlaying(Sound: TSoundBufferControl): Integer; stdcall;
begin
  Result := 0;
  try
    if Sound <> nil then
      Result := Ord(Sound.IsPlaying);
  except
    CaptureBattleFailure;
  end;
end;

procedure RobotSetSoundVolume(Sound: TSoundBufferControl; Value: Single); stdcall;
begin
  try
    if Sound <> nil then
      Sound.SetVolume(Value);
  except
    CaptureBattleFailure;
  end;
end;

procedure RobotSetSoundPan(Sound: TSoundBufferControl; Value: Single); stdcall;
begin
  try
    if Sound <> nil then
      Sound.SetPan(Value);
  except
    CaptureBattleFailure;
  end;
end;

function RobotGetMusicVolume: Single; stdcall;
begin
  Result := MusicVolumeScale;
end;

procedure RobotSetMusicVolume(Value: Single); stdcall;
begin
  MusicVolumeScale := Value;
  try
    if SoundManager <> nil then
      SoundManager.ApplyVolumes(True);
  except
    CaptureBattleFailure;
  end;
end;

procedure RobotFreeText(Image: PRobotTextImage); stdcall;
begin
  try
    Image.Buffer.Free;
  except
    CaptureBattleFailure;
  end;
  Image^ := Default(TRobotTextImage);
end;

procedure RobotRenderText(
    Text, FontName: PWideChar;
    Color: Cardinal;
    Width, Height, AlignX, AlignY, Wrap, OffsetX, OffsetY: Integer;
    Clip: PRect;
    Image: PRobotTextImage
); stdcall;
begin
  Image^ := Default(TRobotTextImage);
  try
    Image.Buffer := TGraphBufGR.Create(False);
    DrawBattleText(Image.Buffer, Text, FontName, Color, Width, Height, AlignX, AlignY, Wrap, OffsetX, OffsetY, Clip^);
    Image.Pixels := Image.Buffer.GetPixels;
    Image.Pitch := Image.Buffer.PitchBytes;
    Image.Width := Image.Buffer.Width;
    Image.Height := Image.Buffer.Height;
  except
    CaptureBattleFailure;
    RobotFreeText(Image);
  end;
end;

const
  Services: TMatrixServices = (
      CreateSound: RobotCreateSound;
      FreeSound: RobotFreeSound;
      StartSound: RobotStartSound;
      IsSoundPlaying: RobotIsSoundPlaying;
      SetSoundVolume: RobotSetSoundVolume;
      SetSoundPan: RobotSetSoundPan;
      RenderText: RobotRenderText;
      FreeText: RobotFreeText;
      SetProgress: RobotSetProgress;
      GetMusicVolume: RobotGetMusicVolume;
      SetMusicVolume: RobotSetMusicVolume
  );

function AcquireFrame(out View: TMatrixViewport): Pointer; cdecl;
var
  Presentation: TGamePresentation;
begin
  try
    if CurrentSession.Failure <> nil then
      Exit(nil);
    with CurrentSession.Options do
      Result := GameScene.BeginFrame(Display.ScreenWidth, Display.ScreenHeight, Samples, VSync);
    Presentation := GameScene.Presentation;
    View.WindowWidth := Presentation.Metrics.WindowSize.X;
    View.WindowHeight := Presentation.Metrics.WindowSize.Y;
    View.OutputWidth := Presentation.Metrics.OutputSize.X;
    View.OutputHeight := Presentation.Metrics.OutputSize.Y;
    View.X := Presentation.OutputRect.Left;
    View.Y := Presentation.OutputRect.Top;
    View.W := Presentation.OutputRect.Width;
    View.H := Presentation.OutputRect.Height;
    View.Density := Presentation.Metrics.Density;
  except
    CaptureBattleFailure;
    Result := nil;
  end;
end;

function PresentFrame(Screenshot: Integer): Integer; cdecl;
begin
  try
    if CurrentSession.Options.Music and MusicEnabled and (MusicManager <> nil) and not MusicManager.HasSelectedMusic then
      MusicManager.PlayCategory('Robot');
    if SoundManager <> nil then
    begin
      SoundManager.UpdateFades;
      CheckGameSoundFailure(SoundManager.DirectSound);
    end;
    GameScene.Present(CurrentSession.Options.Brightness, CurrentSession.Options.Contrast);
    if Screenshot <> 0 then
      try
        SaveGameScreenshot(GameScene.Capture);
      except
        if GameExceptionPreventsRecovery(ExceptObject) then
          raise;
        LogCurrentGameException('robots', 'Saving planetary battle screenshot', gllWarning);
      end;
    Result := Ord(CurrentSession.Failure = nil);
  except
    CaptureBattleFailure;
    Result := 0;
  end;
end;

function RunHostedBattle(
    const Options: TMatrixOptions;
    const DataRoot, Language: WideString;
    const Request: TPlanetBattleRequest
): TPlanetBattleResult;
var
  Launch: TMatrixLaunch;
  Platform: TMatrixPlatform;
  Session: TMatrixSession;
  Assets, Profile: UTF8String;
  Error: TMatrixError;
  Pending: EGameDiagnosticException;
  Code: Integer;
begin
  if CurrentSession <> nil then
    raise EGameDiagnosticException.Create('A planetary battle is already active');
  Assets := UTF8Encode(NativeGamePath(DataRoot));
  Profile := UTF8Encode(NativeGamePath(GetGameUserDirectory));
  Launch.Version := 3;
  Launch.Size := SizeOf(Launch);
  Launch.SettingsSize := SizeOf(Options.Display);
  Launch.Seed := GameTickCount;
  Launch.DataRoot := PAnsiChar(Assets);
  Launch.WriteRoot := PAnsiChar(Profile);
  Launch.Map := PWideChar(Request.MapName);
  Launch.Language := PWideChar(Language);
  Launch.Briefing := PWideChar(Request.StartText);
  Launch.Victory := PWideChar(Request.SuccessText);
  Launch.Defeat := PWideChar(Request.FailureText);
  Launch.Planet := PWideChar(Request.PlaceText);
  Launch.Settings := @Options.Display;
  Launch.Callbacks := @Services;
  Platform.Size := SizeOf(Platform);
  Platform.EventSize := SizeOf(TSDL_Event);
  Platform.Rate := PresentationFrameRate;
  Platform.Flags := 0;
  if GameWindowHasSystemCursor and not GameWindowIsMobile and not GameWindowUsesCanvas then
    Platform.Flags := Platform.Flags or NativeCursor;
  if GameWindowIsMobile then
    Platform.Flags := Platform.Flags or MobileDevice;
  if GameMobileUiEnabled then
    Platform.Flags := Platform.Flags or MobileUi;
  Platform.Poll := PollInput;
  Platform.Wait := WaitInput;
  Platform.Acquire := AcquireFrame;
  Platform.Present := PresentFrame;

  Session := Default(TMatrixSession);
  Session.Options := Options;
  CurrentSession := @Session;
  try
    CancelGamePointerInput;
    Code := MatrixRun(Launch, Platform, Result.Statistics, Error);
    // A close during loading cancels startup before a session exists.
    if Session.Closing and (Code < 0) then
    begin
      Code := Ord(pboQuit);
      Error.Message[0] := #0;
    end;
    try
      if Session.Failure <> nil then
      begin
        Pending := EGameDiagnosticException.Create(Session.Failure);
        Session.Failure := nil;
        raise Pending;
      end;
      if (Code < 0) or (Error.Message[0] <> #0) then
        raise EGameDiagnosticException.Create(UTF8Decode(PAnsiChar(@Error.Message[0])));
    except
      if (Code < 0) or GameExceptionPreventsRecovery(ExceptObject) then
        raise;
      LogCurrentGameException('robots', 'Closing planetary battle', gllWarning);
    end;
    if Code > Ord(High(TPlanetBattleOutcome)) then
      raise EGameDiagnosticException.Create('Unknown planetary battle result: ' + IntToStr(Code));
    Result.Outcome := TPlanetBattleOutcome(Code);
  finally
    CurrentSession := nil;
    Session.Failure.Free;
    GameScene.Close;
    CancelGamePointerInput;
    if Session.ResetPending then
      PostGameMessage(WM_GAME_RENDER_RESET, 0, 0);
    if Session.DisplayChanged then
      PostGameMessage(WM_GAME_DISPLAY_CHANGED, 0, 0);
  end;
end;

{$ENDIF}

end.
