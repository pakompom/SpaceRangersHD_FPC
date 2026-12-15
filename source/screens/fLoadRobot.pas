unit fLoadRobot;

{$I GameOptions.inc}

interface

uses
  GameSystem,
  GI_MessageLoop,
  Types,
  fPanelLoad,
  GI_Image;

type

  TfLoadRobot = class;

  TfLoadRobotSlot = record
    Name: WideString;
    FileName: WideString;
    MapIndex: Integer;
    Image: TImageGI;
    Access: Integer;
    Side: Integer;
    AlternateBackground: Boolean;
    Length: Integer;
  end;

  TfLoadRobot = class(TMessageLoopGI)
    LoadPanel: TfPanelLoad;
    Entries: array of TfLoadRobotSlot;
    SelectedIndex: Integer;
    HoveredIndex: Integer;
    BattlePending: Boolean;
    CompletionData: array of Integer;
    Category: Integer;
    UnlockedAccess: Integer;
    KeyHistory: WideString;
    Difficulty: Integer;
    procedure OnOpen; override;
    procedure OnClose; override;
    procedure SelectMusic; override;
    procedure ProcessMouseWheel(KeyState: Cardinal; Point: TPoint; Delta: Integer); override;
    procedure InitializeLayout; override;
    constructor Create;
    destructor Destroy; override;
    procedure CloseClick(Sender: TObjectGI);
    procedure KeyDown(Sender: TObjectGI; Key: Cardinal);
    function InsertEntry(Access: Integer): Integer;
    procedure RebuildEntries;
    procedure BuildEntryPanel(Panel: TObjectGI);
    procedure SelectEntry(Index: Integer);
    procedure UpdateEntryImage(Index: Integer);
    procedure EntryMouseEnter(Sender: TObjectGI);
    procedure EntryMouseLeave(Sender: TObjectGI);
    procedure EntryMouseDown(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
    procedure EntryDoubleClick(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
    procedure CategoryClick(Sender: TObjectGI);
    procedure DifficultyClick(Sender: TObjectGI);
    procedure StartClick(Sender: TObjectGI);
    procedure UpdateSelectionDetails;
    function LoadCompletionData: Boolean;
    procedure SaveCompletionData;
    procedure RecordCompletion(MapId: Integer; Score: Integer; Level: Integer);
    procedure RecordVictory(MapId, BattleDifficulty, SignedTimeMs: Integer);
    function GetUnlockedAccess: Integer;
    function GetCompletionCounts: TPoint;
    function GetCompletionSummary: WideString;
  end;

var

  RobotMapNameColor: Cardinal;

implementation

uses
  GameDiagnostics,
  Globals,
  GR_Main,
  EC_Buf,
  SysUtils,
  EC_File,
  Math,
  EC_Str,
  Classes,
  GI_Main,
  GI_MessageBox,
  GI_Panel,
  GI_PanelScrollBar,
  GI_GraphButton,
  GlobalsV,
  Robot,
  GI_GraphBuf,
  aConst,
  aGalaxyStruct,
  aMyFunction,
  GameInput,
  GI_Label;

constructor TfLoadRobot.Create;
begin
  inherited Create;
  SelectedIndex := -1;
  Category := 0;
  Difficulty := 1;
  LoadPanel := TfPanelLoad.Create;
end;

destructor TfLoadRobot.Destroy;
begin
  if LoadPanel <> nil then
  begin
    LoadPanel.Free;
    LoadPanel := nil;
  end;
  inherited Destroy;
end;

procedure TfLoadRobot.InitializeLayout;
var
  Root, Panel: TObjectGI;
begin
  inherited InitializeLayout;
  LoadPanel.InitializeLayout(Self);
  LogGameMessage(gllDebug, 'ui', 'Initializing layout fLoadRobot');
  ViewportRect := Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight);
  Root := GetByName('');
  Root.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  Root.FindByNameRecursive('BGBuf').SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  Panel := Root.FindByNameRecursive('MainPanel');
  if ExtraScreenHeight < 0 then
    Panel.SetPosition(Classes.Point(Panel.LocalPosition.X + ExtraScreenWidth div 2, (GameScreenHeight - Panel.ClientSize.Y) div 2))
  else
    Panel.SetPosition(Classes.Point(Panel.LocalPosition.X + ExtraScreenWidth div 2, Panel.LocalPosition.Y + ExtraScreenHeight div 2));
  GetByName('MainPanel').KeyDownCallback := KeyDown;
  (GetByName('ButClose') as TGraphButtonGI).UpCallback := CloseClick;
  (GetByName('ButCancel') as TGraphButtonGI).UpCallback := CloseClick;
  (GetByName('ButStart') as TGraphButtonGI).UpCallback := StartClick;
  with GetByName('ButGroup0') as TGraphButtonGI do
  begin
    UpCallback := CategoryClick;
    DownCallback := CategoryClick;
  end;
  with GetByName('ButGroup1') as TGraphButtonGI do
  begin
    UpCallback := CategoryClick;
    DownCallback := CategoryClick;
  end;
  with GetByName('ButGroup2') as TGraphButtonGI do
  begin
    UpCallback := CategoryClick;
    DownCallback := CategoryClick;
  end;
  with GetByName('Dif1') as TGraphButtonGI do
  begin
    UpCallback := DifficultyClick;
    DownCallback := DifficultyClick;
  end;
  with GetByName('Dif2') as TGraphButtonGI do
  begin
    UpCallback := DifficultyClick;
    DownCallback := DifficultyClick;
  end;
  with GetByName('Dif3') as TGraphButtonGI do
  begin
    UpCallback := DifficultyClick;
    DownCallback := DifficultyClick;
  end;
  RobotMapNameColor := GetStyleColorGI('LoadRobot.MapsNameColor', 88, 229, 255);
end;

procedure TfLoadRobot.OnOpen;
var
  Battle: TPlanetBattleResult;
begin
  inherited OnOpen;
  LoadPanel.OnOpen;
  KeyHistory := '';
  if BattlePending then
  begin
    try
      Battle := RunStandaloneBattle(Entries[SelectedIndex].FileName, Entries[SelectedIndex].MapIndex, Difficulty);
    except
      on E: Exception do
      begin
        if not CanRecoverRobotBattle(E) then
          raise;
        LogCurrentGameException('robots', 'Running planetary battle ' + Entries[SelectedIndex].FileName);
        ShowMessageBoxGI(Self, WideString(E.Message), mbgOK);
        Battle.Outcome := pboMenu;
      end;
    end;
    BattlePending := False;
    PostMouseMoveMessage;
    if Battle.Outcome <> pboQuit then
    begin
      if (Battle.Outcome = pboVictory) and (Entries[SelectedIndex].MapIndex >= 0) then
        RecordVictory(RobotMapDefinitions[Entries[SelectedIndex].MapIndex].Id, Difficulty, Battle.Statistics.SignedTimeMs);
      RequestedScreenId := screenLoadRobot;
      RequestClose(1);
    end;
  end
  else
  begin
    if AuxRenderBuffer.GetPixels = nil then
      CaptureScreenBackground(True);
    (GetByName('BGBuf') as TGraphBufGI).BindExternalGraphBuf(AuxRenderBuffer);
    with GetByName('ButGroup0') as TGraphButtonGI do
      SetDown(Category = 0);
    with GetByName('ButGroup1') as TGraphButtonGI do
      SetDown(Category = 1);
    with GetByName('ButGroup2') as TGraphButtonGI do
      SetDown(Category = 2);
    RebuildEntries;
    (GetByName('Dif1') as TGraphButtonGI).SetDown(Difficulty = 1);
    (GetByName('Dif2') as TGraphButtonGI).SetDown(Difficulty = 2);
    (GetByName('Dif3') as TGraphButtonGI).SetDown(Difficulty = 3);
    SelectEntry(0);
  end;
end;

procedure TfLoadRobot.OnClose;
begin
  if not BattlePending then
    Entries := nil;
  LoadPanel.OnClose;
  inherited OnClose;
end;

procedure TfLoadRobot.CloseClick(Sender: TObjectGI);
begin
  AuxRenderBuffer.Clear;
  RequestedScreenId := screenMainMenu;
  RequestClose(1);
end;

procedure TfLoadRobot.KeyDown(Sender: TObjectGI; Key: Cardinal);
var
  CheatKeys: Boolean;
  I, MapId: Integer;
begin
  CheatKeys := False;
  if IsVirtualKeyDown(VK_CONTROL) and IsVirtualKeyDown(VK_SHIFT) then
  begin
    KeyHistory := KeyHistory + WideChar(Key);
    CheatKeys := True;
  end;
  if CheatKeys then
  begin
    if FindTextOffsetW(KeyHistory, 'WIN') >= 0 then
    begin
      KeyHistory := '';
      if (SelectedIndex >= 0) and (SelectedIndex <= High(Entries)) and (Entries[SelectedIndex].MapIndex >= 0) then
      begin
        if not LoadCompletionData then
          Exit;
        while (Entries[SelectedIndex].MapIndex >= 0) and (Entries[SelectedIndex].MapIndex <= High(RobotMapDefinitions)) do
        begin
          MapId := RobotMapDefinitions[Entries[SelectedIndex].MapIndex].Id;
          if (MapId >= 0) and (MapId < (High(CompletionData) + 1) div 2) and (CompletionData[MapId * 2 + 1] <> 0) then
            Break;
          RecordCompletion(MapId, 0, 1);
          SaveCompletionData;
          RebuildEntries;
          Break;
        end;
      end;
    end;
  end;
  if Key = VK_ESCAPE then
    CloseClick(Sender)
  else if Key = Ord('R') then
    CloseClick(Sender)
  else if Key = VK_PRIOR then
  begin
    with GetByName('PanelSlot') as TPanelScrollBarGI do
      if VerticalScrollBar.Active then
        VerticalScrollBar.SetPosition(VerticalScrollBar.Position - VerticalScrollBar.LargeChange);
  end
  else if Key = VK_NEXT then
  begin
    with GetByName('PanelSlot') as TPanelScrollBarGI do
      if VerticalScrollBar.Active then
        VerticalScrollBar.SetPosition(VerticalScrollBar.Position + VerticalScrollBar.LargeChange);
  end
  else if Key = VK_HOME then
  begin
    if (High(Entries) + 1 > 0) and (Entries[0].Access <= UnlockedAccess) then
      SelectEntry(0);
  end
  else if Key = VK_END then
  begin
    for I := High(Entries) downto 0 do
      if Entries[I].Access <= UnlockedAccess then
      begin
        SelectEntry(I);
        Break;
      end;
  end
  else if Key = VK_UP then
  begin
    EntryMouseLeave(nil);
    if SelectedIndex > 0 then
      SelectEntry(SelectedIndex - 1)
    else if (High(Entries) + 1 > 0) and (Entries[0].Access <= UnlockedAccess) then
      SelectEntry(0);
  end
  else if Key = VK_DOWN then
  begin
    EntryMouseLeave(nil);
    if SelectedIndex >= 0 then
    begin
      if (SelectedIndex < High(Entries)) and (Entries[SelectedIndex + 1].Access <= UnlockedAccess) then
        SelectEntry(SelectedIndex + 1);
    end
    else if (High(Entries) + 1 > 0) and (Entries[0].Access <= UnlockedAccess) then
      SelectEntry(0);
  end
  else if Key = VK_RETURN then
    StartClick(nil)
  else if Key = VK_TAB then
  begin
    EntryMouseLeave(nil);
    if Category = 0 then
      CategoryClick(GetByName('ButGroup1'))
    else if Category = 1 then
      CategoryClick(GetByName('ButGroup2'))
    else if Category = 2 then
      CategoryClick(GetByName('ButGroup0'));
  end;
end;

procedure TfLoadRobot.ProcessMouseWheel(KeyState: Cardinal; Point: TPoint; Delta: Integer);
var
  Panel: TPanelScrollBarGI;
  Bounds: TRect;
begin
  Bounds := GetByName('MessageWindow').HitTestBounds;
  with Bounds do
    if (Point.X >= Left) and (Point.X < Right) and (Point.Y >= Top) and (Point.Y < Bottom) then
      Panel := GetByName('MessageWindow') as TPanelScrollBarGI
    else
      Panel := GetByName('PanelSlot') as TPanelScrollBarGI;
  if Delta = WHEEL_DELTA then
  begin
    if Panel.VerticalScrollBar.Active then
      Panel.VerticalScrollBar.SetPosition(Panel.VerticalScrollBar.Position - Panel.VerticalScrollBar.SmallChange);
    PostMouseMoveMessage;
  end
  else if Delta = -WHEEL_DELTA then
  begin
    if Panel.VerticalScrollBar.Active then
      Panel.VerticalScrollBar.SetPosition(Panel.VerticalScrollBar.Position + Panel.VerticalScrollBar.SmallChange);
    PostMouseMoveMessage;
  end;
end;

function TfLoadRobot.InsertEntry(Access: Integer): Integer;
var
  I, J: Integer;
begin
  I := 0;
  while (I <= High(Entries)) and (Entries[I].Access <= Access) do
    Inc(I);
  SetLength(Entries, High(Entries) + 1 + 1);
  for J := High(Entries) downto I + 1 do
    Entries[J] := Entries[J - 1];
  Entries[I].Access := Access;
  Result := I;
end;

procedure TfLoadRobot.RebuildEntries;
var
  I, EntryIndex, Y: Integer;
  Panel: TPanelScrollBarGI;
  EntryPanel: TPanelGI;
  Alternate: Boolean;
  Path: UnicodeString;
  FindData: TUnicodeSearchRec;
begin
  Panel := GetByName('PanelSlot') as TPanelScrollBarGI;
  Panel.FreeOwnedChildren;
  LoadCompletionData;
  Y := 0;
  Entries := nil;
  for I := 0 to High(RobotMapDefinitions) do
    if RobotMapDefinitions[I].Group = Category then
    begin
      if Category = 2 then
        EntryIndex := InsertEntry(0)
      else
        EntryIndex := InsertEntry(RobotMapDefinitions[I].Access);
      Entries[EntryIndex].Name := RobotMapDefinitions[I].Name;
      Entries[EntryIndex].FileName := RobotMapDefinitions[I].Map;
      Entries[EntryIndex].MapIndex := I;
      Entries[EntryIndex].Side := RobotMapDefinitions[I].Side;
      Entries[EntryIndex].Length := RobotMapDefinitions[I].Length;
    end;

  if Category = 2 then
  begin
    Path := NativeGamePath(IncludeTrailingPathDelimiter(RobotDataRoot) + 'Matrix\Map');
    // Match the extension separately: Unix masks do not fold case as Windows did.
    if SysUtils.FindFirst(IncludeTrailingPathDelimiter(Path) + '*', faAnyFile, FindData) = 0 then
      try
        repeat
          if ((FindData.Attr and faDirectory) <> 0) or not SameText(ExtractFileExt(FindData.Name), '.cmap') then
            Continue;
          I := 0;
          while (I <= High(RobotMapDefinitions)) and not SameText(Trim(FindData.Name), Trim(RobotMapDefinitions[I].Map)) do
            Inc(I);
          if I <= High(RobotMapDefinitions) then
            Continue;
          EntryIndex := InsertEntry(0);
          Entries[EntryIndex].Name := ExtractFileNameNoExtW(FindData.Name);
          Entries[EntryIndex].FileName := FindData.Name;
          Entries[EntryIndex].MapIndex := -1;
          Entries[EntryIndex].Side := 0;
          Entries[EntryIndex].Length := -1;
        until SysUtils.FindNext(FindData) <> 0;
      finally
        SysUtils.FindClose(FindData);
      end;
  end;
  UnlockedAccess := GetUnlockedAccess;
  Alternate := True;
  EntryIndex := -100;
  for I := 0 to High(Entries) do
  begin
    if I <> 0 then
      Inc(Y, GiScalePixels(5));
    if Entries[I].Access <> EntryIndex then
    begin
      Alternate := not Alternate;
      EntryIndex := Entries[I].Access;
    end;
    Entries[I].AlternateBackground := Alternate;
    EntryPanel := TPanelGI.Create(Panel);
    EntryPanel.UserValue := I;
    EntryPanel.SetPosition(Classes.Point(0, Y));
    BuildEntryPanel(EntryPanel);
    Inc(Y, EntryPanel.ClientSize.Y);
    EntryPanel.SetPositionModeW(True);
    Panel.VerticalScrollBar.SetSmallChange(EntryPanel.ClientSize.Y + GiScalePixels(5));
    UpdateEntryImage(I);
  end;
  Panel.UpdateScrollRanges;
  Panel.VerticalScrollBar.SetActive(Panel.ClientSize.Y < Y);
  Panel.VerticalScrollBar.SetLargeChange(Panel.ClientSize.Y);
  Panel.VerticalScrollBar.SetPageSize(Panel.ClientSize.Y);
  I := Panel.VerticalScrollBar.Position;
  Panel.VerticalScrollBar.SetPosition(I - 1);
  Panel.VerticalScrollBar.SetPosition(I);
  if (SelectedIndex < 0) or (SelectedIndex >= High(Entries) + 1) then
    SelectedIndex := -1;
  SelectEntry(SelectedIndex);
  Panel.Invalidate;
end;

procedure TfLoadRobot.BuildEntryPanel(Panel: TObjectGI);
var
  Index, MapIndex, RightEdge, MapId, Hours, Minutes, Seconds: Integer;
  TimeText: WideString;
begin
  Index := Panel.UserValue;
  Panel.MouseEnterCallback := EntryMouseEnter;
  Panel.MouseLeaveCallback := EntryMouseLeave;
  Panel.LeftButtonDownCallback := EntryMouseDown;
  Panel.LeftButtonDoubleClickCallback := EntryDoubleClick;
  Entries[Index].Image := TImageGI.Create(Panel);
  with Entries[Index].Image do
  begin
    SetPosition(Classes.Point(0, 0));
    SetDepth(10);
    if Entries[Index].Access <= UnlockedAccess then
    begin
      if not Entries[Index].AlternateBackground then
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotNormal')
      else
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotNormal2');
    end
    else
      SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotDisabled');
    SetSize(GetContentSize);
    Panel.SetSize(ClientSize);
    SetActive(True);
  end;
  RightEdge := GiScalePixels(313);
  if (Entries[Index].Side and 4) <> 0 then
    with TImageGI.Create(Panel) do
    begin
      SetDepth(9);
      if Entries[Index].Access <= UnlockedAccess then
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconKeller')
      else
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconKellerD');
      SetSize(GetContentSize);
      SetPosition(Classes.Point(RightEdge - ClientSize.X, Panel.ClientSize.Y div 2 - ClientSize.Y div 2));
      SetActive(True);
      RightEdge := RightEdge - ClientSize.X - 1;
    end;
  if (Entries[Index].Side and 2) <> 0 then
    with TImageGI.Create(Panel) do
    begin
      SetDepth(9);
      if Entries[Index].Access <= UnlockedAccess then
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconTerron')
      else
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconTerronD');
      SetSize(GetContentSize);
      SetPosition(Classes.Point(RightEdge - ClientSize.X, Panel.ClientSize.Y div 2 - ClientSize.Y div 2));
      SetActive(True);
      RightEdge := RightEdge - ClientSize.X - 1;
    end;
  if (Entries[Index].Side and 1) <> 0 then
    with TImageGI.Create(Panel) do
    begin
      SetDepth(9);
      if Entries[Index].Access <= UnlockedAccess then
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconBlazer')
      else
        SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'IconBlazerD');
      SetSize(GetContentSize);
      SetPosition(Classes.Point(RightEdge - ClientSize.X, Panel.ClientSize.Y div 2 - ClientSize.Y div 2));
      SetActive(True);
      RightEdge := RightEdge - ClientSize.X - 1;
    end;
  MapIndex := Entries[Index].MapIndex;
  if (MapIndex >= 0) and (MapIndex <= High(RobotMapDefinitions)) then
  begin
    MapId := RobotMapDefinitions[MapIndex].Id;
    if (MapId >= 0) and (MapId < (High(CompletionData) + 1) div 2) then
    begin
      MapIndex := CompletionData[MapId * 2 + 1];
      if MapIndex <> 0 then
        with TImageGI.Create(Panel) do
        begin
          SetPosition(Classes.Point(0, 0));
          SetDepth(9);
          if MapIndex = 1 then
            SetImagePath('GI,Bm.FormRewards.' + GiResourceSuffix + '_06')
          else
            SetImagePath('GI,Bm.FormRewards.' + GiResourceSuffix + '_13');
          SetSize(GetContentSize);
          SetPosition(Classes.Point(Panel.ClientSize.X - ClientSize.X - GiScalePixels(10), Panel.ClientSize.Y div 2 - ClientSize.Y div 2));
          SetActive(True);
        end;
    end;
  end;
  with TLabelGI.Create(Panel) do
  begin
    if GiResourceVariant = 1 then
    begin
      SetPosition(Classes.Point(11, 0));
      SetSize(Classes.Point(RightEdge - LocalPosition.X, Panel.ClientSize.Y));
    end
    else
    begin
      SetPosition(Classes.Point(14, 0));
      SetSize(Classes.Point(RightEdge - LocalPosition.X, Panel.ClientSize.Y));
    end;
    SetDepth(7);
    SetFontName(NormalFontName);
    SetTextAlignX(taxLeft);
    SetTextAlignY(tayCenterEx);
    SetText(Entries[Index].Name);
    if Entries[Index].Access <= UnlockedAccess then
      SetTextColor(RobotMapNameColor)
    else
      SetTextColor(CurrentPixelFormat.PackRgbBytes(112, 112, 112));
  end;
  with TLabelGI.Create(Panel) do
  begin
    if GiResourceVariant = 1 then
    begin
      SetPosition(Classes.Point(252, 0));
      SetSize(Classes.Point(109, Panel.ClientSize.Y));
    end
    else
    begin
      SetPosition(Classes.Point(323, 0));
      SetSize(Classes.Point(140, Panel.ClientSize.Y));
    end;
    SetDepth(7);
    SetFontName(NormalFontName);
    SetTextAlignX(taxRight);
    SetTextAlignY(tayCenterEx);
    MapIndex := Entries[Index].MapIndex;
    repeat
      if (MapIndex >= 0) and (MapIndex <= High(RobotMapDefinitions)) then
      begin
        MapId := RobotMapDefinitions[MapIndex].Id;
        if (MapId >= 0) and (MapId < (High(CompletionData) + 1) div 2) and (CompletionData[MapId * 2 + 1] <> 0) then
        begin
          RightEdge := CompletionData[MapId * 2];
          Hours := RightEdge div 3600;
          Minutes := (RightEdge - Hours * 3600) div 60;
          Seconds := RightEdge - Hours * 3600 - Minutes * 60;
          if Hours < 10 then
            TimeText := TimeText + '0';
          TimeText := TimeText + WideString(IntToStr(Hours)) + ':';
          if Minutes < 10 then
            TimeText := TimeText + '0';
          TimeText := TimeText + WideString(IntToStr(Minutes)) + ':';
          if Seconds < 10 then
            TimeText := TimeText + '0';
          TimeText := TimeText + WideString(IntToStr(Seconds));
          TimeText := ReplaceAllWideString(LocalizedText('FormLoadRobot.Time'), '<Val>', TimeText);
          SetText(TimeText);
          Break;
        end;
      end;
      if Entries[Index].Length < 0 then
        SetText('')
      else
        SetText(LocalizedText(WideString('FormLoadRobot.Length' + IntToStr(Entries[Index].Length))));
    until True;
    if Entries[Index].Access <= UnlockedAccess then
      SetTextColor(RobotMapNameColor)
    else
      SetTextColor(CurrentPixelFormat.PackRgbBytes(112, 112, 112));
  end;
end;

procedure TfLoadRobot.SelectEntry(Index: Integer);
var
  Previous: Integer;
  Panel: TPanelScrollBarGI;
  EntryPanel: TObjectGI;
begin
  Previous := SelectedIndex;
  SelectedIndex := Index;
  if SelectedIndex >= High(Entries) + 1 then
    SelectedIndex := -1;
  if (SelectedIndex >= 0) and (Entries[SelectedIndex].Access > UnlockedAccess) then
    SelectedIndex := -1;
  UpdateEntryImage(Previous);
  UpdateEntryImage(SelectedIndex);
  if (Index < 0) or (Index > High(Entries)) then
  begin
    UpdateSelectionDetails;
    Exit;
  end;
  if SelectedIndex >= 0 then
  begin
    Panel := GetByName('PanelSlot') as TPanelScrollBarGI;
    EntryPanel := Entries[SelectedIndex].Image.Parent;
    Panel.ScrollRectIntoView(EntryPanel.GetLocalBounds);
  end;
  UpdateSelectionDetails;
end;

procedure TfLoadRobot.UpdateEntryImage(Index: Integer);
var
  Image: TImageGI;
begin
  if (Index < 0) or (Index > High(Entries)) then
    Exit;
  Image := Entries[Index].Image;
  if Entries[Index].Access > UnlockedAccess then
    Exit;
  if SelectedIndex = Index then
    Image.SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotActive')
  else if HoveredIndex = Index then
    Image.SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotOnMouse')
  else if not Entries[Index].AlternateBackground then
    Image.SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotNormal')
  else
    Image.SetImagePath('GI,Bm.FormLoadRobot.' + GiResourceSuffix + 'SlotNormal2');
end;

procedure TfLoadRobot.EntryMouseEnter(Sender: TObjectGI);
var
  Previous: Integer;
begin
  if BattlePending then
    Exit;
  if HoveredIndex = Sender.UserValue then
    Exit;
  Previous := HoveredIndex;
  HoveredIndex := Sender.UserValue;
  UpdateEntryImage(Previous);
  UpdateEntryImage(HoveredIndex);
end;

procedure TfLoadRobot.EntryMouseLeave(Sender: TObjectGI);
var
  Previous: Integer;
begin
  if BattlePending then
    Exit;
  if HoveredIndex = -1 then
    Exit;
  Previous := HoveredIndex;
  HoveredIndex := -1;
  UpdateEntryImage(Previous);
  UpdateEntryImage(HoveredIndex);
end;

procedure TfLoadRobot.EntryMouseDown(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
begin
  if BattlePending then
    Exit;
  SoundManager.PlaySound('Sound.ButtonClick');
  SelectEntry(Sender.UserValue);
end;

procedure TfLoadRobot.EntryDoubleClick(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
begin
  StartClick(nil);
end;

procedure TfLoadRobot.CategoryClick(Sender: TObjectGI);
var
  NewCategory: Integer;
  Panel: TPanelScrollBarGI;
begin
  NewCategory := ExtractDigitsToIntW(Sender.ControlName);
  (GetByName('ButGroup0') as TGraphButtonGI).SetDown(NewCategory = 0);
  (GetByName('ButGroup1') as TGraphButtonGI).SetDown(NewCategory = 1);
  (GetByName('ButGroup2') as TGraphButtonGI).SetDown(NewCategory = 2);
  if Category = NewCategory then
    Exit;
  Panel := GetByName('PanelSlot') as TPanelScrollBarGI;
  Panel.ScrollRectIntoView(Classes.Rect(0, 0, 1, 1));
  Category := NewCategory;
  SelectedIndex := -1;
  RebuildEntries;
  SelectEntry(0);
end;

procedure TfLoadRobot.DifficultyClick(Sender: TObjectGI);
var
  NewDifficulty: Integer;
begin
  NewDifficulty := ExtractDigitsToIntW(Sender.ControlName);
  (GetByName('Dif1') as TGraphButtonGI).SetDown(NewDifficulty = 1);
  (GetByName('Dif2') as TGraphButtonGI).SetDown(NewDifficulty = 2);
  (GetByName('Dif3') as TGraphButtonGI).SetDown(NewDifficulty = 3);
  if Difficulty <> NewDifficulty then
    Difficulty := NewDifficulty;
end;

procedure TfLoadRobot.StartClick(Sender: TObjectGI);
begin
  if BattlePending then
    Exit;
  if (SelectedIndex < 0) or (SelectedIndex > High(Entries)) then
    Exit;
  BattlePending := True;
  RequestedScreenId := screenLoadRobot;
  LoadPanel.SelectBackgroundStyle(3);
  LoadPanel.RefreshBackgroundImages;
  LoadPanel.StartClosingShutters;
end;

procedure LoadMapPreview(Image: TGraphBufGI; const Entry: TfLoadRobotSlot);
var
  Path: UnicodeString;
  F: TFileEC;
  Buffer: TBufEC;
begin
  Path := ChangeFileExt(UnicodeString(Entry.FileName), '.jpg');
  if CountDelimitedPartsW(Entry.FileName, '\/') = 1 then
    Path := 'Matrix\Map\' + Path;
  // Loose previews live beside the discovered map. Package keys stay relative.
  if Entry.MapIndex < 0 then
    Path := NativeGamePath(IncludeTrailingPathDelimiter(RobotDataRoot) + Path);
  Buffer := nil;
  F := TFileEC.Create;
  try
    F.SetFileName(Path);
    if not F.TryAcquireReadHandle(False) then
      Exit;
    Buffer := TBufEC.Create;
    Buffer.SetSize(F.GetSize);
    F.ReadBuffer(Buffer.Data, Buffer.DataSize);
    Image.GraphBuf.LoadImageRgb(Buffer);
    Image.SourceHasPerPixelAlpha := False;
    if (Image.ClientSize.X <> Image.GraphBuf.Width) or (Image.ClientSize.Y <> Image.GraphBuf.Height) then
      Image.GraphBuf.RescaleRgb(Image.ClientSize.X, Image.ClientSize.Y);
    Image.GraphBuf.ConvertRgbTo565;
    Image.SetActive(True);
    Image.Invalidate;
  finally
    Buffer.Free;
    F.Free;
  end;
end;

procedure TfLoadRobot.UpdateSelectionDetails;
var
  Text: WideString;
  Success: Boolean;
  Image: TGraphBufGI;
begin
  with GetByName('ButStart') as TGraphButtonGI do
    SetDisabled((SelectedIndex < 0) or (SelectedIndex > High(Entries)));
  Image := GetByName('ImageMap') as TGraphBufGI;
  Image.SetActive(False);
  if (SelectedIndex >= 0) and (SelectedIndex <= High(Entries)) then
    try
      LoadMapPreview(Image, Entries[SelectedIndex]);
    except
      on E: Exception do
      begin
        if GameExceptionPreventsRecovery(E) then
          raise;
        LogCurrentGameException('robots', 'Loading battle preview ' + Entries[SelectedIndex].FileName, gllWarning);
      end;
    end;
  with GetByName('MessageText') as TLabelGI do
  begin
    SetActive(False);
    if (SelectedIndex >= 0)
        and (SelectedIndex <= High(Entries))
        and (Entries[SelectedIndex].MapIndex >= 0)
        and (Entries[SelectedIndex].MapIndex <= High(RobotMapDefinitions)) then
    begin
      SetActive(True);
      Text := RobotMapDefinitions[Entries[SelectedIndex].MapIndex].GovTextStart;
      ReplaceTextToken(Text, '<Star>', LocalizedText('FormLoadRobot.PStar'), BrightBlueColorTag);
      ReplaceTextToken(Text, '<Planet>', LocalizedText('FormLoadRobot.PPlanet'), BrightBlueColorTag);
      ReplaceTextToken(Text, '<Player>', LocalizedText('FormLoadRobot.PPlayer'), BrightBlueColorTag);
      ReplaceTextToken(Text, '<Money>', WideString(IntToStr(1000)), BrightBlueColorTag);
      SetText(Text);
      Text := RobotMapDefinitions[Entries[SelectedIndex].MapIndex].FromAuthor;
      if Text <> '' then
        SetText(GetText + #13#10 + ' ' + #13#10 + Text);
    end;
  end;
  with GetByName('MessageWindow') as TPanelScrollBarGI do
  begin
    SetScrollOffset(Classes.Point(0, 0));
    UpdateScrollRanges;
    VerticalScrollBar.SetActive(
        FindByNameRecursive('MessageText').Active and ((FindByNameRecursive('MessageText') as TLabelGI).ClientSize.Y > ClientSize.Y)
    );
    VerticalScrollBar.SetSmallChange((FindByNameRecursive('MessageText') as TLabelGI).GetLineHeight);
    VerticalScrollBar.SetLargeChange(ClientSize.Y);
    VerticalScrollBar.SetPageSize(ClientSize.Y);
  end;
  Success := False;
  with GetByName('Dif2') as TGraphButtonGI do
  begin
    SetDisabled(False);
    if (SelectedIndex >= 0)
        and (SelectedIndex <= High(Entries))
        and (Entries[SelectedIndex].MapIndex >= 0)
        and (Entries[SelectedIndex].MapIndex <= High(RobotMapDefinitions)) then
    begin
      if RobotMapDefinitions[Entries[SelectedIndex].MapIndex].ReinforcementsDisabled then
      begin
        if Down then
        begin
          SetDown(False);
          Success := True;
        end;
        SetDisabled(True);
      end;
    end;
  end;
  if Success then
    (GetByName('Dif1') as TGraphButtonGI).SetDown(True);
end;

function TfLoadRobot.LoadCompletionData: Boolean;
var
  Buffer: TBufEC;
  I, Count: Integer;
  FileName: WideString;
begin
  CompletionData := nil;
  FileName := GetGameUserDirectory + 'robotcomplate.dat';
  if not SysUtils.FileExists(NativeGamePath(FileName)) then
    Exit(True);
  Result := False;
  Buffer := TBufEC.Create;
  try
    try
      Buffer.LoadFromWideFilePath(PWideChar(FileName));
      if (Buffer.DataSize < 8) or (Buffer.ComputeCrc32Range(4, Buffer.DataSize) <> Buffer.GetUInt32) then
        Exit;
      Count := Buffer.GetInt32;
      if (Count < 0) or Odd(Count) or (Count > (Buffer.DataSize - 8) div SizeOf(Integer)) then
        Exit;
      SetLength(CompletionData, Count);
      for I := 0 to Count - 1 do
        CompletionData[I] := Buffer.GetInt32;
      Result := True;
    except
      if GameExceptionPreventsRecovery(ExceptObject) then
        raise;
      LogCurrentGameException('robots', 'Reading planetary battle completion', gllWarning);
      CompletionData := nil;
    end;
  finally
    Buffer.Free;
  end;
end;

procedure TfLoadRobot.SaveCompletionData;
var
  Buffer: TBufEC;
  F: TFileEC;
  I: Integer;
begin
  Buffer := TBufEC.Create;
  F := nil;
  try
    Buffer.AddDWord(0);
    Buffer.AddInteger(Length(CompletionData));
    for I := 0 to High(CompletionData) do
      Buffer.AddIntegerValue(CompletionData[I]);
    PCardinal(Buffer.Data)^ := Buffer.ComputeCrc32Range(4, Buffer.DataSize);
    F := TFileEC.Create;
    F.SetFileName(GetGameUserDirectory + 'robotcomplate.dat');
    F.CreateNew;
    F.WriteBuffer(Buffer.Data, Buffer.DataSize);
  finally
    F.Free;
    Buffer.Free;
  end;
end;

procedure TfLoadRobot.RecordCompletion(MapId, Score, Level: Integer);
var
  Count, Index: Integer;
begin
  Count := (High(CompletionData) + 1) div 2;
  if MapId >= Count then
  begin
    SetLength(CompletionData, 2 * (MapId + 1));
    for Index := 2 * Count to High(CompletionData) do
      CompletionData[Index] := 0;
  end;
  if CompletionData[2 * MapId + 1] > Level then
    Exit;
  if (CompletionData[2 * MapId] = 0) or (CompletionData[2 * MapId + 1] < Level) then
    CompletionData[2 * MapId] := Score
  else
    CompletionData[2 * MapId] := Min(CompletionData[2 * MapId], Score);
  CompletionData[2 * MapId + 1] := Level;
end;

procedure TfLoadRobot.RecordVictory(MapId, BattleDifficulty, SignedTimeMs: Integer);
begin
  // MatrixGame negates the winner's time. Campaign skips and recovered
  // victories have no measured time and must not replace a personal best.
  if (MapId < 0) or (SignedTimeMs > -1000) then
    Exit;
  try
    if not LoadCompletionData then
      Exit;
    RecordCompletion(MapId, -(SignedTimeMs div 1000), 1 + Ord(BattleDifficulty = 1));
    SaveCompletionData;
  except
    if GameExceptionPreventsRecovery(ExceptObject) then
      raise;
    LogCurrentGameException('robots', 'Saving planetary battle completion', gllWarning);
  end;
end;

function TfLoadRobot.GetUnlockedAccess: Integer;
var
  I, MapIndex, Access, Count, Completed, MapId: Integer;
begin
  Result := 0;
  I := 0;
  while I <= High(Entries) do
  begin
    Access := Entries[I].Access;
    Count := 0;
    Completed := 0;
    while I + Count <= High(Entries) do
    begin
      if Entries[I + Count].Access <> Access then
        Break;
      MapIndex := Entries[I + Count].MapIndex;
      if (MapIndex >= 0) and (MapIndex <= High(RobotMapDefinitions)) then
      begin
        MapId := RobotMapDefinitions[MapIndex].Id;
        if (MapId >= 0) and (MapId < (High(CompletionData) + 1) div 2) then
          if (MapId < (High(CompletionData) + 1) div 2) and (CompletionData[MapId * 2 + 1] <> 0) then
            Inc(Completed);
      end;
      Inc(Count);
    end;
    Result := Access;
    if (Access > 0) and (Completed < Count - 1) then
      Break;
    Inc(I, Count);
  end;
  if Result = 0 then
    Result := 1;
end;

function TfLoadRobot.GetCompletionCounts: TPoint;
var
  I, CompletionIndex: Integer;
begin
  LoadCompletionData;
  Result.X := 0;
  Result.Y := 0;
  for I := 0 to High(RobotMapDefinitions) do
  begin
    if RobotMapDefinitions[I].Group > -1 then
      Inc(Result.Y);
    CompletionIndex := RobotMapDefinitions[I].Id;
    if (CompletionIndex >= 0) and (RobotMapDefinitions[I].Group > -1) then
      if (High(CompletionData) + 1) div 2 > CompletionIndex then
        if CompletionData[CompletionIndex * 2 + 1] <> 0 then
          Inc(Result.X);
  end;
end;

function TfLoadRobot.GetCompletionSummary: WideString;
var
  Counts: TPoint;
  I, Total: Integer;
begin
  Counts := GetCompletionCounts;
  Total := 0;
  for I := 0 to High(RobotMapDefinitions) do
    if RobotMapDefinitions[I].Group in [0, 1, 2] then
      Inc(Total);
  Result := IntToStr(Counts.X) + '/' + IntToStr(Total);
end;

procedure TfLoadRobot.SelectMusic;
begin
end;

end.
