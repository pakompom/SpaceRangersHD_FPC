unit fJump;

{$I GameOptions.inc}

interface

uses
  GI_MessageLoop,
  fPanelLoad;

type

  TfJump = class;

  TfJump = class(TMessageLoopGI)
    TransitionTimer: PCallbackTimerGI;
    LoadingStarted: Boolean;
    NoPendingLoads: Boolean;
    Progress: Single;
    LoadPanel: TfPanelLoad;
    MovieStartTick: Cardinal;
    MovieTimer: PCallbackTimerGI;
    RestoreOrdersOnArrival: Boolean;
    procedure OnOpen; override;
    procedure OnClose; override;
    procedure SelectMusic; override;
    procedure InitializeLayout; override;
    constructor Create;
    destructor Destroy; override;
    procedure AdvanceTravel(Timer: PCallbackTimerGI; UserData: PtrInt);
    procedure AdvanceLoading(Timer: PCallbackTimerGI; UserData: PtrInt);
    procedure AdvanceMovie(Timer: PCallbackTimerGI; UserData: PtrInt);
    function StopMovie: Boolean;
  end;

implementation

uses
{$IFDEF NATIVE_MERCS_RENOVATION}
  MercsRenovation,
{$ENDIF}
  GameDiagnostics,
  EC_Cache,
  EC_Struct,
  aGalaxyStruct,
  SysUtils,
  Classes,
  Types,
  Math,
  GameSystem,
  Globals,
  GlobalsV,
  GR_Main,
  GR_DX,
  GR_Music,
  GI_XviD,
  EC_Str,
  aPlayer,
  aShip,
  aGalaxy,
  aRuins,
  aScript,
  aItem,
  ThreadCalc,
  aCalc,
  fLoad,
  fStarMap,
  fRuinsTalk;

constructor TfJump.Create;
begin
  inherited Create;
  LoadPanel := TfPanelLoad.Create;
end;

destructor TfJump.Destroy;
begin
  if LoadPanel <> nil then
  begin
    LoadPanel.Free;
    LoadPanel := nil;
  end;
  inherited Destroy;
end;

procedure TfJump.InitializeLayout;
begin
  inherited InitializeLayout;
  LoadPanel.InitializeLayout(Self);
  LogGameMessage(gllDebug, 'ui', 'Initializing layout fJump');
  ViewportRect := Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight);
  with GetByName('') do
  begin
    SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
    FindByNameRecursive('Film').SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  end;
  RestoreOrdersOnArrival := False;
end;

procedure TfJump.OnOpen;
var
  MovieConfig, MoviePath: WideString;

  procedure BeginTravel; cdecl;
  begin
    if TransitionTimer <> nil then
    begin
      CancelCallbackTimer(TransitionTimer);
      TransitionTimer := nil;
    end;
    TransitionTimer := ScheduleCallbackTimer(20, 20, AdvanceTravel);
    LoadPanel.SetProgress(0);
    LoadPanel.Show;
  end;
begin
  EvictStarAndBackgroundCaches;
  ReleaseAllTextureSurfaces;
  if not GetPlayer.IsDockedToShip then
  begin
    SetCursorActive(True);
    LoadPanel.OnOpen;
    RunGlobalScriptsForContext(GetPlayer.CurrentStar, 2);
    LoadingStarted := False;
    NoPendingLoads := False;
    if GetPlayer.InHyperspace or GetPlayer.IsDockedToShip then
      TransitionTimer := ScheduleCallbackTimer(20, 20, AdvanceTravel)
    else
      AdvanceLoading(nil, 0);
    Progress := 0;
    LoadPanel.SetProgress(0);
    LoadPanel.Show;
    Present;
  end
  else if GetPlayer.IsDockedToShip then
  begin
    SetCursorActive(False);
    LoadPanel.OnOpen;
    RunGlobalScriptsForContext(GetPlayer.CurrentStar, 2);
    LoadingStarted := False;
    NoPendingLoads := False;
    Progress := 0;
    Present;
    if SkipVideo then
    begin
      BeginTravel;
      Exit;
    end;
    LoadPanel.SetProgress(1);
    LoadPanel.Hide;
    if (GetPlayer.DockedTo.TypeId = rstMilitaryBase)
{$IFDEF NATIVE_MERCS_RENOVATION}
        or MercRelocating(GetPlayer.DockedTo)
{$ENDIF}
    then
      MovieConfig := LanguageDataConfig.GetParamByPathOrMarker('FormRuins.WB.HyperJumpVideo')
    else if GetPlayer.DockedTo.TypeId = rstDominion then
      MovieConfig := LanguageDataConfig.GetParamByPathOrMarker('FormRuins.CB.HyperJumpVideo')
    else
    begin
      BeginTravel;
      Exit;
    end;
    MoviePath := ExtractDelimitedPartW(MovieConfig, 0, ',');
    with GetByName('Film') as TxvidGI do
    begin
      SetActive(True);
      if ImageOpen(MoviePath, True) then
      begin
        if MusicEnabled and (CountDelimitedPartsW(MovieConfig, ',') > 1) then
        begin
          MusicManager.StopImmediately;
          while MusicManager.IsPlaying do
            SysUtils.Sleep(1);
          MusicManager.PlayCategory(ExtractDelimitedPartW(MovieConfig, 1, ','));
          while not MusicManager.IsPlaying do
            SysUtils.Sleep(1);
        end;
        MovieStartTick := GameTickCount;
        if MovieTimer <> nil then
        begin
          CancelCallbackTimer(MovieTimer);
          MovieTimer := nil;
        end;
        MovieTimer := ScheduleCallbackTimer(5, 5, AdvanceMovie);
      end
      else
      begin
        SetActive(False);
        BeginTravel;
      end;
    end;
  end;
end;

procedure TfJump.OnClose;
begin
  StopMovie;
  with GetByName('Film') as TxvidGI do
  begin
    ImageClose;
    SetActive(False);
  end;
  LoadPanel.OnClose;
  if TransitionTimer <> nil then
  begin
    CancelCallbackTimer(TransitionTimer);
    TransitionTimer := nil;
  end;
end;

procedure TfJump.AdvanceTravel(Timer: PCallbackTimerGI; UserData: PtrInt);
var
  PreviousStar: TStar;
begin
  if (GetPlayer = nil) or (GetPlayer.GetHull.HullPoints <= 0) then
  begin
    if GetPlayer <> nil then
      Galaxy.ScoreScreenDismissed := 1;
    while GetPlayer <> nil do
      SysUtils.Sleep(1);
    RequestedScreenId := screenGameEnd;
    RequestClose(1);
    Exit;
  end;
  Progress := Progress + 0.008;
  if Progress > 0.49 then
    Progress := 0.5;
  LoadPanel.SetProgress(Progress);
  if IsTurnCalculationRunningUI or (TurnCalculationPhase in [tcpGalaxyRunning, tcpPlayerStarRunning]) then
    Exit;
  if TurnCalculationPhase = tcpGalaxyFinished then
  begin
    QueuePlayerStarTurnCalculation;
    Exit;
  end;
  if GetPlayer.IsDockedToShip then
  begin
    if (GetPlayer.DockedTo.Order <> soTeleport)
        and (((GetPlayer.DockedTo as TRuins).FlyToStar = GetPlayer.DockedTo.CurrentStar)
            or ((GetPlayer.DockedTo as TRuins).FlyToStar = nil)) then
    begin
      QueueGalaxyTurnCalculation;
      AdvanceLoading(nil, 0);
      Exit;
    end;
    Galaxy.ClearJumpGates;
    PreviousStar := PlayerStar;
    PlayerStar := GetPlayer.CurrentStar;
    PlayerStar.RebuildShipMovementPaths;
    PreviousStar.RebuildShipMovementPaths;
    if (Cardinal(GetPlayer.OrderStateData) and $FFFF) = 1 then
    begin
      PruneExpiredPersistentPlayerMessages;
      RunGlobalScriptsForContext(GetPlayer.CurrentStar, 3);
    end;
    Galaxy.GenerateSpaceBackground(GetPlayer.CurrentStar.BackgroundImage);
    QueueGalaxyTurnCalculation;
    Present;
  end
  else
  begin
    if not (GetPlayer.Order in [soJump, soJumpHole, soTeleport])
        or ((GetPlayer.Order = soJumpHole) and (GetPlayer.OrderStateData = HoleExitOrderState)) then
    begin
      QueueGalaxyTurnCalculation;
      StarMapScreen.SetMapCenterManually(TruncatePointF(GetPlayer.Position));
      StarMapScreen.ResumeMode := smrTurnFilm;
      AdvanceLoading(nil, 0);
      Exit;
    end;
    Galaxy.ClearJumpGates;
    PreviousStar := PlayerStar;
    PlayerStar := GetPlayer.CurrentStar;
    PlayerStar.RebuildShipMovementPaths;
    PreviousStar.RebuildShipMovementPaths;
    if (Cardinal(GetPlayer.OrderStateData) and $FFFF) = 1 then
    begin
      PruneExpiredPersistentPlayerMessages;
      RunGlobalScriptsForContext(GetPlayer.CurrentStar, 3);
    end;
    Galaxy.GenerateSpaceBackground(GetPlayer.CurrentStar.BackgroundImage);
    QueueGalaxyTurnCalculation;
    Present;
  end;
end;

procedure TfJump.AdvanceLoading(Timer: PCallbackTimerGI; UserData: PtrInt);
var
  Loads: TList;
begin
  if not LoadingStarted then
  begin
    LoadingStarted := True;
    if TransitionTimer <> nil then
    begin
      CancelCallbackTimer(TransitionTimer);
      TransitionTimer := nil;
    end;
    Loads := TList.Create;
    QueueSpaceLoadingAssets(Loads, RootUiObject);
    if Loads.Count > 0 then
    begin
      CacheLoader.SetPendingLoads(Loads, True);
      TransitionTimer := ScheduleCallbackTimer(20, 20, AdvanceLoading);
    end
    else
    begin
      TransitionTimer := ScheduleCallbackTimer(20, 20, AdvanceLoading);
      NoPendingLoads := True;
      Loads.Free;
    end;
  end
  else
  begin
    if NoPendingLoads then
      Progress := Progress + 0.008
    else
      Progress := Min(Progress + 0.008, CacheLoader.CompletedLoadCount / CacheLoader.TotalLoadCount * 0.5 + 0.5);
    if Progress > 0.99 then
      Progress := 1;
    LoadPanel.SetProgress(Progress);
    // Asset readiness, rather than the cosmetic progress ramp, gates fast loading.
    if (NoPendingLoads or not CacheLoader.IsRunning) and (FasterLoading or (Progress >= 1)) then
    begin
      if TransitionTimer <> nil then
      begin
        CancelCallbackTimer(TransitionTimer);
        TransitionTimer := nil;
      end;
      if GetPlayer.IsDockedToShip then
      begin
        RuinsTalkScreen.ShowArrivalVideo := True;
        RequestedScreenId := screenRuinsTalk;
      end
      else
      begin
        RequestedScreenId := screenStarMap;
        if RestoreOrdersOnArrival then
        begin
          StarMapScreen.ResumeMode := smrOrders;
          SpaceViewPosition := GetPlayer.Position;
          RestoreOrdersOnArrival := False;
        end;
      end;
      RequestClose(1);
    end;
  end;
end;

procedure TfJump.AdvanceMovie(Timer: PCallbackTimerGI; UserData: PtrInt);
begin
  if (GetByName('Film') as TxvidGI).SetPlaybackTime(GameTickCount - MovieStartTick) then
    StopMovie;
end;

function TfJump.StopMovie: Boolean;
begin
  Result := MovieTimer <> nil;
  if MusicEnabled and Result then
    MusicManager.StopImmediately;
  if MovieTimer <> nil then
  begin
    CancelCallbackTimer(MovieTimer);
    MovieTimer := nil;
  end;
  InvalidateViewport;
  if TransitionTimer <> nil then
  begin
    CancelCallbackTimer(TransitionTimer);
    TransitionTimer := nil;
  end;
  TransitionTimer := ScheduleCallbackTimer(20, 20, AdvanceTravel);
end;

procedure TfJump.SelectMusic;
begin
end;

end.
