unit fGameLoad;

{$I GameOptions.inc}

interface

uses
  EC_Thread,
  GI_MessageLoop,
  fPanelLoad;

type

  TThreadGameLoad = class;

  TfGameLoad = class;

  TThreadGameLoad = class(TThreadEC)
    Succeeded: Boolean;
    procedure Execute; override;
  end;

  TfGameLoad = class(TMessageLoopGI)
    LoadThread: TThreadGameLoad;
    ProgressTimer: PCallbackTimerGI;
    AssetPreloadStarted: Boolean;
    TargetProgress: Single;
    DisplayedProgress: Single;
    LoadingComplete: Boolean;
    LoadPanel: TfPanelLoad;
    procedure OnOpen; override;
    procedure OnClose; override;
    procedure SelectMusic; override;
    procedure InitializeLayout; override;
    constructor Create;
    destructor Destroy; override;
    function IsLoading: Boolean;
    procedure UpdateLoadingProgress(Timer: PCallbackTimerGI; UserData: PtrInt);
  end;

implementation

uses
  GameDiagnostics,
  GI_MessageBox,
  Classes,
  Types,
  Math,
  GR_Main,
  GR_Music,
  Globals,
  GlobalsV,
  GI_Main,
  EC_BlockPar,
  aPlayer,
  aGalaxy,
  aSaveLoad,
  fLoad,
  fStarMap;

procedure TThreadGameLoad.Execute;
begin
  Succeeded := False;
  Succeeded := LoadGameFromFile(PendingLoadFileName);
end;

constructor TfGameLoad.Create;
begin
  inherited Create;
  LoadPanel := TfPanelLoad.Create;
end;

destructor TfGameLoad.Destroy;
begin
  if LoadPanel <> nil then
  begin
    LoadPanel.Free;
    LoadPanel := nil;
  end;
  inherited Destroy;
end;

procedure TfGameLoad.InitializeLayout;
begin
  inherited;
  LogGameMessage(gllDebug, 'ui', 'Initializing layout fGameLoad');
  ViewportRect :=
      Classes.Rect(
          ExtraScreenWidth div 2,
          ExtraScreenHeight div 2,
          ViewportRect.Left + ExtraScreenWidth div 2,
          ViewportRect.Top + ExtraScreenHeight div 2
      );
  GetByName('PanelLoad').Parent.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  LoadPanel.InitializeLayout(Self);
end;

procedure TfGameLoad.OnOpen;
begin
  LoadPanel.OnOpen;
  LoadPanel.Show;
  if MusicManager.CategoryOverride = '' then
    MusicManager.RequestFadeOut;
  TargetProgress := 0;
  DisplayedProgress := 0;
  LoadingComplete := False;
  if MemorySnapshotBuffer <> nil then
    MemorySnapshotBuffer.Free;
  MemorySnapshotBuffer := nil;
  MemorySnapshotActive := False;
  if (Galaxy <> nil) and not Galaxy.Destroying then
    Galaxy.Free;
  Galaxy := nil;
  AssetPreloadStarted := False;
  LoadThread := TThreadGameLoad.Create('game-loader');
  LoadThread.SetPriority(ThreadPriorityBelowNormal);
  LoadThread.Start;
  ProgressTimer := ScheduleCallbackTimer(20, 20, UpdateLoadingProgress);
  LoadPanel.SetProgress(0);
end;

procedure TfGameLoad.OnClose;
begin
  LoadPanel.OnClose;
  if LoadThread <> nil then
  begin
    LoadThread.Free;
    LoadThread := nil;
  end;
  if ProgressTimer <> nil then
  begin
    CancelCallbackTimer(ProgressTimer);
    ProgressTimer := nil;
  end;
  // Docked screens choose their own music, including the planet mute
  // setting. Selecting a station track here races the hangar's choice.
  // The star map resumes in orders mode, which skips its OnOpen selection.
  if LoadingComplete
      and (MusicManager.CategoryOverride = '')
      and (GetPlayer <> nil)
      and not GetPlayer.IsDocked
      and GetPlayer.InNormalSpace then
    StarMapScreen.SelectMusic;
  if Galaxy <> nil then
    Galaxy.CheckIntegrityChecksumAndSetStatus(555);
end;

function TfGameLoad.IsLoading: Boolean;
begin
  if (LoadThread <> nil) and LoadThread.IsRunning then
    Result := True
  else
    Result := False;
end;

procedure TfGameLoad.UpdateLoadingProgress(Timer: PCallbackTimerGI; UserData: PtrInt);
var
  Loads: TList;
  Block: TBlockParEC;
begin
  if LoadThread.IsRunning then
  begin
    if (LoadingFilmCount < 0) and (ActiveLoadBuffer <> nil) then
      TargetProgress := ActiveLoadBuffer.Position / ActiveLoadBuffer.DataSize * 0.5;
  end
  else if not LoadingComplete then
  begin
    if not LoadThread.Succeeded then
    begin
      if SelectedMods <> LoadedSaveModSet then
      begin
        if ShowMessageBoxGI(
                GetInnermostScreenLoop,
                LanguageDataConfig.GetParamByPathOrMarker('FormSaveManager.QueryReloadMods'),
                mbgOK or mbgCancel or mbgError)
            = mbgResultOK then
        begin
          Block := TBlockParEC.Create;
          Block.AddParam('CurrentMod', LoadedSaveModSet);
          Block.SaveTextFile(ModSelectionConfigPath, True, False);
          Block.Free;
          RequestedScreenId := screenNone;
          PostLoadScreenId := screenGameLoad;
          ReloadModsRequested := True;
          RequestClose(1);
          Exit;
        end;
      end
      else
        ShowMessageBoxGI(Self, LanguageDataConfig.GetParamByPathOrMarker('FormSaveManager.LoadError'), mbgOK or mbgError);
      RequestedScreenId := screenMainMenu;
      ApplyEditableSaveOnLoad := False;
      RequestClose(1);
      Exit;
    end;
    if not AssetPreloadStarted then
    begin
      Loads := TList.Create;
      StarMapScreen.ResumeMode := smrOrders;
      if ScreenUsesCompositeLoadAssets(RequestedScreenId) then
        QueueSpaceLoadingAssets(Loads, RootUiObject);
      if Loads.Count < 1 then
      begin
        Loads.Free;
        TargetProgress := 1;
        LoadingComplete := True;
        AssetPreloadStarted := True;
      end
      else
      begin
        CacheLoader.SetPendingLoads(Loads, True);
        AssetPreloadStarted := True;
      end;
    end
    else if not CacheLoader.IsRunning then
    begin
      LoadingComplete := True;
      TargetProgress := 1;
    end
    else
      TargetProgress := CacheLoader.CompletedLoadCount / CacheLoader.TotalLoadCount * 0.5 + 0.5;
  end;
  if DisplayedProgress < TargetProgress then
  begin
    if FasterLoading then
      DisplayedProgress := TargetProgress
    else
      DisplayedProgress := Min(0.005 + DisplayedProgress, TargetProgress);
    LoadPanel.SetProgress(DisplayedProgress);
  end;
  if LoadingComplete and (DisplayedProgress >= 0.999) then
    RequestClose(1);
end;

procedure TfGameLoad.SelectMusic;
begin

end;

end.
