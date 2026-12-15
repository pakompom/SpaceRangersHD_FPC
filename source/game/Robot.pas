unit Robot;

{$I GameOptions.inc}

interface

uses
  MatrixSession,
  aGalaxyStruct;

var
  RobotBattleActive: Boolean = False;

  RobotSettings: TRobotDisplaySettings = (
      ShowStencilShadows: True;
      ShowProjShadows: True;
      SelectEx: False;
      LandTexturesGloss: True;
      ObjTexturesGloss: True;
      SoftwareCursor: False;
      Sky: 2;
      RobotShadow: 1;
      ScreenWidth: 1024;
      ScreenHeight: 768;
      Anisotropy: 0;
      MaxDistance: 0
  );

  RobotSound: Boolean = True;

  RobotMusic: Boolean = True;

  RobotVSync: Boolean = False;

  RobotFSAASamples: Integer = 0;

  RobotAnisotropy: Integer = 0;

  RobotMaxDistance: Integer = 0;

function CheckRobotRuntimeAvailable: Boolean;

function CheckRobotQuestAvailable: Boolean;

function CanRecoverRobotBattle(E: TObject): Boolean;

function RobotDataRoot: UnicodeString;

type
  TCampaignBattleSite = (bsGovernment, bsTerron);

function RunStandaloneBattle(const FileName: WideString; MapIndex, Difficulty: Integer): TPlanetBattleResult;
function RunCampaignBattle(MapId, Difficulty: Integer; Site: TCampaignBattleSite): TPlanetBattleResult;
function RunScriptBattle(const Request: TPlanetBattleRequest): TPlanetBattleOutcome;

implementation

uses
  fPanelLoad,
  GameDiagnostics,
  GameWindow,
  Types,
  GR_Sound,
  GR_DX,
{$IFDEF ANDROID}
  SDL2,
{$ENDIF}
  Math,
  GameSystem,
  GR_Main,
  GlobalsV,
  EC_Mem,
  EC_Str,
  GR_Music,
  GI_MessageBox,
  Globals,
  GameEvents,
  ThreadCalc,
  aSaveLoad,
  aConst,
  aMyFunction,
  aPlayer,
  aKling,
  SysUtils,
  EC_Cache,
  GI_MessageLoop,
  aGalaxy;

function RobotDataRoot: UnicodeString;
begin
  Result := '';
  if InstallConfig.CountParams('RobotPath') > 0 then
    Result := InstallConfig.GetParam('RobotPath');
  if Result = '' then
    Result := '.';
  Result := ExpandFileName(NativeGamePath(Result));
end;

function CheckRobotRuntimeAvailable: Boolean;
begin
  Result := GameGpuActive and IsInstallFeatureEnabled('Robot');
end;

function CheckRobotQuestAvailable: Boolean;
begin
  // Campaign quests can still be resolved without a 3D renderer.
  Result := IsInstallFeatureEnabled('Robot');
end;

function CanRecoverRobotBattle(E: TObject): Boolean;
begin
  // A failed native device reset also takes down the campaign renderer.
  // Preserve the original exception instead of trying to draw a dialog.
  Result := GameGpuActive and not GameExceptionPreventsRecovery(E);
end;

{$IFDEF MATRIX_HOSTED}
procedure DrawBattleProgress(Fraction: Single);
var
  Panel: TfPanelLoad;
  Screen: TMessageLoopGI;
begin
  Panel := ActiveLoadPanel;
  if (GameRenderer = nil) or (Panel = nil) then
    Exit;
  Screen := TMessageLoopGI(RegisteredScreens[CurrentScreenId]);
  if Fraction = 0 then
  begin
    Panel.SelectBackgroundStyle(3);
    Panel.RefreshBackgroundImages;
    Panel.SetShutterOpenFraction(0);
  end;
  Panel.SetProgress(Fraction);
  Panel.Show;
  try
    Screen.SetCursorActive(False);
    Screen.InvalidateViewport;
    Screen.Present;
  finally
    Panel.Hide;
  end;
end;

function BattleOptions: TMatrixOptions;
const
  MinWidth = 1024;
  MinHeight = 720;
var
  Size: TPoint;
  Scale: Double;
begin
  Result.Display := RobotSettings;
  // MatrixGame scales its own HUD. Auto uses the drawable pixels when
  // the campaign has a separate logical layout.
  Size := Default(TPoint);
  if (SelectedRobotDisplayMode >= 0)
      and (SelectedRobotDisplayMode <= High(RobotDisplayModes))
      and (RobotDisplayModes[SelectedRobotDisplayMode].Width <> 0) then
    with RobotDisplayModes[SelectedRobotDisplayMode] do
      Size := Types.Point(Width, Height)
  else if GameWindowUsesNativeRaster then
    Size := GetGameDisplayMetrics.OutputSize;
  if (Size.X <= 0) or (Size.Y <= 0) then
    Size := Types.Point(GameScreenWidth, GameScreenHeight);
  // The original fixed-size battle panels need at least this much space,
  // even when a smaller mobile canvas presents the resulting image.
  Scale := Max(1.0, Max(MinWidth / Size.X, MinHeight / Size.Y));
  Result.Display.ScreenWidth := Round(Size.X * Scale);
  Result.Display.ScreenHeight := Round(Size.Y * Scale);
  Result.Display.Anisotropy := RobotAnisotropy;
  Result.Display.MaxDistance := RobotMaxDistance / 100;
  Result.Samples := RobotFSAASamples;
  Result.VSync := RobotVSync;
  Result.Brightness := RobotBrightness;
  Result.Contrast := RobotContrast;
  Result.Sound := RobotSound;
  Result.Music := RobotMusic;
  Result.DrawProgress := DrawBattleProgress;
end;
{$ENDIF}

function RunRobotBattle(const Request: TPlanetBattleRequest): TPlanetBattleResult;
  noinline;
{$IFDEF MATRIX_HOSTED}
var
  DataRoot, Language: WideString;
  SavedSoundVolume, SavedMusicVolume, SavedScale: Single;
  Screen: TMessageLoopGI;
  CursorState: TCursorStateGI;
  CursorHides: Integer;
  Mouse: TPoint;
  Memory: TMemoryStatusEx;
begin
  if RobotBattleActive or not CheckRobotRuntimeAvailable then
    raise EGameDiagnosticException.Create('The planetary battle engine is unavailable');
  LogGameMessage(gllInfo, 'robots', 'Preparing planetary battle: ' + Request.MapName);
  DataRoot := RobotDataRoot;
  if LanguageDataConfig.GetBlock('RobotsMap').CountParams('CfgOverride') > 0 then
    Language := LanguageDataConfig.GetBlock('RobotsMap').GetParam('CfgOverride')
  else
    Language := LanguageInstallConfig.GetParam('Lang');
  Screen := TMessageLoopGI(RegisteredScreens[CurrentScreenId]);
  Screen.CaptureCursorState(@CursorState);
  GetGameMouse(Mouse);
  CursorHides := 0;
  SavedSoundVolume := SoundVolume;
  SavedMusicVolume := MusicVolume;
  SavedScale := MusicVolumeScale;
  RobotBattleActive := True;
  try
  {$IFDEF ANDROID}
    SDL_SetHint('SRHD_HIDE_TOOLS', '1');
  {$ENDIF}
    if MusicEnabled and (MusicManager <> nil) and MusicManager.HasSelectedMusic then
      MusicManager.RequestFadeOut;
    Screen.SetCursorActive(False);
    repeat
      Inc(CursorHides);
    until ShowGameCursor(False) < 0;
    SoundVolume := RobotSoundVolume;
    MusicVolume := RobotMusicVolume;
    Memory.Length := SizeOf(Memory);
    QueryGameMemory(Memory);
    if MemorySnapshotActive or (Galaxy <> nil) or ((Int64(Memory.AvailPhys) shr 30) <= 0) then
      GlobalCache.TrimToBudget(0);
    DrawBattleProgress(0);
    ReleaseAllTextureSurfaces;
    Result := RunHostedBattle(BattleOptions, DataRoot, Language, Request);
  finally
    RobotBattleActive := False;
  {$IFDEF ANDROID}
    SDL_SetHint('SRHD_HIDE_TOOLS', '0');
  {$ENDIF}
    SoundVolume := SavedSoundVolume;
    MusicVolume := SavedMusicVolume;
    MusicVolumeScale := SavedScale;
    while CursorHides > 0 do
    begin
      ShowGameCursor(True);
      Dec(CursorHides);
    end;
    try
      WarpGameMouse(Mouse.X, Mouse.Y);
      Screen.RestoreCursorState(@CursorState);
      Screen.RefreshTimerTick;
      Screen.InvalidateViewport;
      ApplyGammaRamp(DisplayBrightness, DisplayContrast);
      if MusicEnabled and (MusicManager <> nil) and MusicManager.HasSelectedMusic then
        MusicManager.RequestFadeOut;
    except
      if GameExceptionPreventsRecovery(ExceptObject) then
        raise;
      LogCurrentGameException('robots', 'Restoring game after planetary battle', gllWarning);
    end;
  end;
  LogGameMessage(gllInfo, 'robots', 'Planetary battle finished with result ' + IntToStr(Ord(Result.Outcome)));
  if Result.Outcome = pboQuit then
  begin
    ExitScreenLoop := True;
    RequestedScreenId := screenNone;
    Screen.RequestClose(1);
  end;
end;
{$ELSE}
begin
  raise EGameDiagnosticException.Create('The planetary battle engine is unavailable');
end;
{$ENDIF}

procedure PrepareBriefing(
    var Request: TPlanetBattleRequest;
    MapIndex, Race, Level, Difficulty: Integer;
    const Star, Planet, Player: WideString
);

  function Expand(Text: WideString): WideString;
  begin
    ReplaceTextToken(Text, '<Star>', Star, TextHighlightColorTag);
    if Planet <> '' then
      ReplaceTextToken(Text, '<Planet>', Planet, TextHighlightColorTag);
    ReplaceTextToken(Text, '<Player>', Player, TextHighlightColorTag);
    ExpandLocalizedTextMarkupAndPrefixLines(Text);
    Result := Text;
  end;

begin
  if MapIndex >= 0 then
    with RobotMapDefinitions[MapIndex] do
    begin
      Request.StartText := Expand(RobotsStart);
      Request.SuccessText := Expand(RobotsWin);
      Request.FailureText := Expand(RobotsLoss);
    end
  else
  begin
    Request.StartText := Expand(LocalizedText('FormLoadRobot.StdBegin'));
    Request.SuccessText := Expand(LocalizedText('FormLoadRobot.StdVictory'));
    Request.FailureText := Expand(LocalizedText('FormLoadRobot.StdDefeat'));
  end;
  // MatrixGame reads these three digits before displaying the briefing.
  Request.StartText := WideString(IntToStr(Race) + IntToStr(Level) + IntToStr(Difficulty)) + Request.StartText;
end;

function RunStandaloneBattle(const FileName: WideString; MapIndex, Difficulty: Integer): TPlanetBattleResult;
var
  Request: TPlanetBattleRequest;
begin
  Request.MapName := FileName;
  Request.PlaceText := LocalizedText('FormLoadRobot.PPlace');
  PrepareBriefing(
      Request,
      MapIndex,
      3,
      2,
      Difficulty,
      LocalizedText('FormLoadRobot.PStar'),
      LocalizedText('FormLoadRobot.PPlanet'),
      LocalizedText('FormLoadRobot.PPlayer')
  );
  Result := RunRobotBattle(Request);
end;

function TryRunQuest(const Request: TPlanetBattleRequest; out Battle: TPlanetBattleResult): Boolean;
begin
  Battle := Default(TPlanetBattleResult);
  // Only an active SDL fallback grants an automatic campaign win.
  if not GameGpuActive and (GameSDLRenderer <> nil) then
  begin
    Battle.Outcome := pboVictory;
    Exit(True);
  end;
  try
    Battle := RunRobotBattle(Request);
    Result := True;
  except
    on E: Exception do
    begin
      if not CanRecoverRobotBattle(E) then
        raise;
      LogCurrentGameException('robots', 'Running planetary battle ' + Request.MapName, gllWarning);
      Result := False;
    end;
  end;
end;

function RecoverBattle: TPlanetBattleResult;
begin
  Result := Default(TPlanetBattleResult);
  if ShowMessageBoxGI(
          TMessageLoopGI(RegisteredScreens[CurrentScreenId]),
          LocalizedColorText('FormGov.BattlePlanetQuestCrashed'),
          mbgOK or mbgCancel or mbgQuestion)
      = mbgResultOK then
    Result.Outcome := pboVictory
  else
    Result.Outcome := pboMenu;
end;

function RunScriptBattle(const Request: TPlanetBattleRequest): TPlanetBattleOutcome;
var
  Battle: TPlanetBattleResult;
begin
  // The pending request belongs to a live script. Restoring a snapshot would destroy it.
  if not TryRunQuest(Request, Battle) then
    Battle := RecoverBattle;
  Result := Battle.Outcome;
end;

function RunCampaignBattle(MapId, Difficulty: Integer; Site: TCampaignBattleSite): TPlanetBattleResult;
var
  Request: TPlanetBattleRequest;
  MapIndex, Race: Integer;
  Planet: WideString;
  Completed: Boolean;
begin
  if MemorySnapshotActive or (Galaxy = nil) then
    raise EGameDiagnosticException.Create('A campaign battle requires a live galaxy');
  if IsTurnCalculationRunning and (WaitGameEvent(ScriptUiRequestEvent, 0) <> WAIT_OBJECT_0) then
    WaitForTurnCalculation;
  MapIndex := FindRobotMapById(MapId);
  if MapIndex < 0 then
    raise EGameDiagnosticException.Create('Unknown planetary battle map: ' + IntToStr(MapId));
  Request.MapName := RobotMapDefinitions[MapIndex].Map;
  if Site = bsTerron then
  begin
    Race := 6;
    if TerronShip <> nil then
      Request.PlaceText := TerronShip.GetFullName(' ');
  end
  else
  begin
    Race := Ord(GetPlayer.CurrentPlanet.RaceId) + 1;
    Planet := GetPlayer.CurrentPlanet.Name;
    Request.PlaceText :=
        GetPlayer.CurrentPlanet.GetFullName(' ')
            + ', '
            + LookupLocalizedTextOrEmpty('FormShip.StorageInfo.StarInfo')
            + ' '
            + GetPlayer.CurrentStar.Name;
  end;
  PrepareBriefing(
      Request,
      MapIndex,
      Race,
      Min(Galaxy.GetDifficultyTierIndex, 3) + 1,
      Difficulty,
      GetPlayer.CurrentStar.Name,
      Planet,
      GetPlayer.Name
  );

  SaveGameToMemorySnapshot;
  try
    Completed := TryRunQuest(Request, Result);
  finally
    if MemorySnapshotActive then
      RestoreGameFromMemorySnapshot;
  end;
  if not Completed then
    Result := RecoverBattle;

  case Result.Outcome of
    pboQuit: Exit;
    pboMenu:
    begin
      if (Galaxy <> nil) and not Galaxy.Destroying then
        Galaxy.Free;
      Galaxy := nil;
      ScreenLoadMode := 4;
      PostLoadScreenId := screenMainMenu;
      RequestedScreenId := screenLoad;
      if Site = bsTerron then
        ReleaseAllTextureSurfaces;
    end;
  else
    RequestedScreenId := CurrentScreenId;
  end;
  TMessageLoopGI(RegisteredScreens[CurrentScreenId]).RequestClose(1);
end;

end.
