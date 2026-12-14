unit EC_Cache;

{$I GameOptions.inc}

interface

uses
  GameEvents,
  GameDiagnostics,
  EC_Data,
  EC_Buf,
  EC_Struct,
  SyncObjs,
  Classes;

type

  TCacheControlEC = class;

  TCacheDataEC = class;

  TCacheEC = class;

  TCacheDataClass = Pointer;
  TCacheControlClass = class of TCacheControlEC;

  TCacheControlEC = class(TObjectEx)
    PrevBoundControl: TCacheControlEC;
    NextBoundControl: TCacheControlEC;
    BoundData: TCacheDataEC;
    CacheKey: WideString;
    RetainCount: Integer;
    procedure Reset; virtual;
    procedure SetCacheKey(const NewKey: WideString); virtual;
    procedure QueueLoadIfMissing(PendingLoads: TList); virtual;
    function CreateData: TCacheDataEC; virtual;
    function AcquireData: TCacheDataEC; virtual;
    procedure Release; virtual;
    destructor Destroy; override;
    function HasEmptyCacheKey: Boolean;
    function AcquireDataFromConfig(CacheDataClass: TCacheDataClass): TCacheDataEC;
    function AcquireDataFromDirectKey(CacheDataClass: TCacheDataClass): TCacheDataEC;
    procedure EvictData(CacheDataClass: TCacheDataClass);
  protected
    procedure QueueMissingData(PendingLoads: TList; DataClass: TCacheDataClass);
  private
    function AcquireCachedData(CacheDataClass: TCacheDataClass; FromConfig: Boolean): TCacheDataEC;
  end;

  TCacheDataEC = class(TObjectEx)
    PrevData: TCacheDataEC;
    NextData: TCacheDataEC;
    FirstBoundControl: TCacheControlEC;
    LastBoundControl: TCacheControlEC;
    CacheKey: WideString;
    ResidentBytes: Integer;
    Loading: Boolean;
    LoadCompleteEvent: TGameEventHandle;
    LoadFailure: TGameExceptionReport;
    function IsPinned: Boolean;
    procedure CheckLoadFailure;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); virtual;
    procedure LoadFromKey(const Key: WideString); virtual;
    constructor Create;
    destructor Destroy; override;
    procedure AppendControl(Control: TCacheControlEC);
    procedure UnlinkControl(Control: TCacheControlEC);
  end;

  TCacheEC = class(TObjectEx)
    CacheLock: TCriticalSection;
    MostRecentData: TCacheDataEC;
    LeastRecentData: TCacheDataEC;
    DataRoot: TDataEC;
    ResidentBytes: Integer;
    ResidentByteLimit: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure SetDataRoot(Root: TDataEC);
    procedure AddDataToLruHead(Data: TCacheDataEC);
    procedure RemoveAndFreeData(Data: TCacheDataEC);
    function FindDataByKeyAndClass(const Key: WideString; CacheDataClass: TCacheDataClass): TCacheDataEC;
    procedure TouchData(Data: TCacheDataEC);
    procedure TrimToBudget(BudgetBytes: Integer);
    procedure QueueNamedLoadIfMissing(PendingLoads: TList; const CacheKind: WideString; const Key: WideString);
  private
    procedure QueueLoad(PendingLoads: TList; const Key: WideString; DataClass: TCacheDataClass; ControlClass: TCacheControlClass);
  end;

procedure EvictMainMenuShipCachesWhenAddressSpaceHigh;

procedure EvictRuinsAndGovernmentCaches;

procedure EvictStarAndBackgroundCaches;

procedure EvictBlockChildrenFromCache(BlockPath: WideString; CacheDataClass: TCacheDataClass);

implementation

uses
  GameSystem,
  EC_CacheSound,
  EC_CacheBitmap,
  EC_CacheTBitmap,
  EC_CacheAlphaBitmap,
  EC_CacheGAI,
  EC_CacheGI,
  EC_CachePlanetTempl,
  GR_Main,
  EC_Str,
  GlobalsV,
  SysUtils,
  Types;

destructor TCacheControlEC.Destroy;
begin
  Reset;
  inherited Destroy;
end;

procedure TCacheControlEC.Reset;
begin
  if BoundData <> nil then
  begin
    GlobalCache.CacheLock.Enter;
    try
      // A concurrent trim may already have detached this control.
      if BoundData <> nil then
        BoundData.UnlinkControl(Self);
    finally
      GlobalCache.CacheLock.Leave;
    end;
  end;
  RetainCount := 0;
  CacheKey := '';
end;

procedure TCacheControlEC.SetCacheKey(const NewKey: WideString);
begin
  Reset;
  CacheKey := NewKey;
  if FontSmoothingEnabled then
  begin
    if NewKey = SmallFontName then
      CacheKey := SmoothSmallFontName
    else if NewKey = SmallBoldFontName then
      CacheKey := SmoothSmallBoldFontName
    else if NewKey = NormalFontName then
      CacheKey := SmoothNormalFontName
    else if NewKey = NormalBoldFontName then
      CacheKey := SmoothNormalBoldFontName;
  end;
end;

function TCacheControlEC.HasEmptyCacheKey: Boolean;
begin
  Result := CacheKey = '';
end;

procedure TCacheControlEC.QueueMissingData(PendingLoads: TList; DataClass: TCacheDataClass);
begin
  if (BoundData = nil) and not HasEmptyCacheKey then
    GlobalCache.QueueLoad(PendingLoads, CacheKey, DataClass, TCacheControlClass(ClassType));
end;

procedure TCacheControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
end;

function TCacheControlEC.CreateData: TCacheDataEC;
begin
  Result := nil;
end;

function TCacheControlEC.AcquireDataFromConfig(CacheDataClass: TCacheDataClass): TCacheDataEC;
begin
  Result := AcquireCachedData(CacheDataClass, True);
end;

function TCacheControlEC.AcquireDataFromDirectKey(CacheDataClass: TCacheDataClass): TCacheDataEC;
begin
  Result := AcquireCachedData(CacheDataClass, False);
end;

procedure LoadConfigData(Data: TCacheDataEC);
var
  Buffer: TBufEC;
  PartCount: Integer;
  Path, LoadOption: WideString;
begin
  PartCount := CountDelimitedPartsW(Data.CacheKey, '?');
  if PartCount < 2 then
  begin
    Path := Data.CacheKey;
    LoadOption := '';
  end
  else
  begin
    Path := ExtractDelimitedPartW(Data.CacheKey, 0, '?');
    LoadOption := ExtractDelimitedRangeW(Data.CacheKey, 1, PartCount - 1, '?');
  end;
  Buffer := TBufEC.Create;
  try
    GlobalCache.DataRoot.ReadBufferByPath(Path, Buffer);
    Data.LoadFromConfigBuffer(Buffer, LoadOption);
  finally
    Buffer.Free;
  end;
end;

procedure LoadCacheEntry(Data: TCacheDataEC; FromConfig: Boolean);
begin
  try
    if CacheLoadLoggingEnabled then
      LogGameMessage(gllDebug, 'resources', 'Loading ' + Data.CacheKey);
    if FromConfig then
      LoadConfigData(Data)
    else
      Data.LoadFromKey(Data.CacheKey);
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'Loading cached resource ' + Data.CacheKey);
      Data.LoadFailure := CaptureGameException('');
      raise;
    end;
  end;
end;

function TCacheControlEC.AcquireCachedData(CacheDataClass: TCacheDataClass; FromConfig: Boolean): TCacheDataEC;
var
  Data: TCacheDataEC;
  MustLoad: Boolean;
begin
  GlobalCache.CacheLock.Enter;
  try
    Data := BoundData;
    MustLoad := False;
    if Data = nil then
    begin
      Data := GlobalCache.FindDataByKeyAndClass(CacheKey, CacheDataClass);
      MustLoad := Data = nil;
      if MustLoad then
      begin
        Data := CreateData;
        Data.CacheKey := CacheKey;
        Data.Loading := True;
        GlobalCache.AddDataToLruHead(Data);
      end;
      Data.AppendControl(Self);
      BoundData := Data;
    end;
    // Pin both the loader and any waiters before dropping the cache lock.
    Inc(RetainCount);
    try
      if MustLoad then
      begin
        GlobalCache.CacheLock.Leave;
        try
          LoadCacheEntry(Data, FromConfig);
        finally
          GlobalCache.CacheLock.Enter;
          Inc(GlobalCache.ResidentBytes, Data.ResidentBytes);
          Data.Loading := False;
          SetGameEvent(Data.LoadCompleteEvent);
        end;
      end
      else if Data.Loading then
      begin
        // Most loads have no waiters. Only create an event for a real overlap.
        if Data.LoadCompleteEvent = 0 then
          Data.LoadCompleteEvent := CreateGameEvent(True, False);
        GlobalCache.CacheLock.Leave;
        try
          if WaitGameEvent(Data.LoadCompleteEvent, INFINITE) <> WAIT_OBJECT_0 then
            raise Exception.Create('Failed to wait for cached resource ' + Data.CacheKey);
        finally
          GlobalCache.CacheLock.Enter;
        end;
      end;
      Data.CheckLoadFailure;
      if RetainCount = 1 then
        GlobalCache.TouchData(Data);
      if GlobalCache.ResidentBytes >= GlobalCache.ResidentByteLimit then
        GlobalCache.TrimToBudget(GlobalCache.ResidentByteLimit);
      Result := Data;
    except
      Dec(RetainCount);
      raise;
    end;
  finally
    GlobalCache.CacheLock.Leave;
  end;
end;

function TCacheControlEC.AcquireData: TCacheDataEC;
begin
  Result := nil;
end;

procedure TCacheControlEC.Release;
begin
  if GlobalCache = nil then
    Exit;
  GlobalCache.CacheLock.Enter;
  try
    if RetainCount > 0 then
      Dec(RetainCount);
  finally
    GlobalCache.CacheLock.Leave;
  end;
end;

procedure TCacheControlEC.EvictData(CacheDataClass: TCacheDataClass);
var
  Data: TCacheDataEC;
begin
  GlobalCache.CacheLock.Enter;
  try
    Data := BoundData;
    if Data = nil then
      Data := GlobalCache.FindDataByKeyAndClass(CacheKey, CacheDataClass);
    if (Data <> nil) and not Data.IsPinned then
    begin
      Dec(GlobalCache.ResidentBytes, Data.ResidentBytes);
      GlobalCache.RemoveAndFreeData(Data);
    end;
  finally
    GlobalCache.CacheLock.Leave;
  end;
end;

function TCacheDataEC.IsPinned: Boolean;
var
  Control: TCacheControlEC;
begin
  Control := FirstBoundControl;
  while Control <> nil do
  begin
    if Control.RetainCount > 0 then
      Exit(True);
    Control := Control.NextBoundControl;
  end;
  Result := False;
end;

procedure TCacheDataEC.CheckLoadFailure;
begin
  if LoadFailure <> nil then
    raise EGameDiagnosticException.Create(LoadFailure.Clone);
end;

constructor TCacheDataEC.Create;
begin
  inherited Create;
end;

destructor TCacheDataEC.Destroy;
begin
  // Keep the completion event alive while other cache users can wait on it.
  // The original closed it immediately after signalling, racing those waiters.
  CloseGameEvent(LoadCompleteEvent);
  LoadFailure.Free;
  while FirstBoundControl <> nil do
    UnlinkControl(LastBoundControl);
  inherited Destroy;
end;

procedure TCacheDataEC.AppendControl(Control: TCacheControlEC);
begin
  if (LastBoundControl <> nil) then
  begin
    LastBoundControl.NextBoundControl := Control;
  end;
  Control.PrevBoundControl := LastBoundControl;
  Control.NextBoundControl := nil;
  LastBoundControl := Control;
  if (FirstBoundControl = nil) then
  begin
    FirstBoundControl := Control;
  end;
end;

procedure TCacheDataEC.UnlinkControl(Control: TCacheControlEC);
begin
  if (Control.PrevBoundControl <> nil) then
  begin
    Control.PrevBoundControl.NextBoundControl := Control.NextBoundControl;
  end;
  if (Control.NextBoundControl <> nil) then
  begin
    Control.NextBoundControl.PrevBoundControl := Control.PrevBoundControl;
  end;
  if (LastBoundControl = Control) then
  begin
    LastBoundControl := Control.PrevBoundControl;
  end;
  if (FirstBoundControl = Control) then
  begin
    FirstBoundControl := Control.NextBoundControl;
  end;
  Control.PrevBoundControl := nil;
  Control.NextBoundControl := nil;
  Control.BoundData := nil;
end;

procedure TCacheDataEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
begin
end;

procedure TCacheDataEC.LoadFromKey(const Key: WideString);
begin
end;

constructor TCacheEC.Create;
begin
  inherited Create;
  CacheLock := TCriticalSection.Create;
end;

destructor TCacheEC.Destroy;
begin
  Clear;
  CacheLock.Free;
  inherited Destroy;
end;

procedure TCacheEC.Clear;
begin
  while (MostRecentData <> nil) do
  begin
    RemoveAndFreeData(LeastRecentData);
  end;
  ResidentBytes := 0;
end;

procedure TCacheEC.SetDataRoot(Root: TDataEC);
begin
  Clear;
  DataRoot := Root;
end;

procedure TCacheEC.AddDataToLruHead(Data: TCacheDataEC);
begin
  if (MostRecentData <> nil) then
  begin
    MostRecentData.PrevData := Data;
  end;
  Data.PrevData := nil;
  Data.NextData := MostRecentData;
  MostRecentData := Data;
  if (LeastRecentData = nil) then
  begin
    LeastRecentData := Data;
  end;
end;

procedure TCacheEC.RemoveAndFreeData(Data: TCacheDataEC);
begin
  if (Data <> nil) then
  begin
    if (Data.PrevData <> nil) then
    begin
      Data.PrevData.NextData := Data.NextData;
    end;
    if (Data.NextData <> nil) then
    begin
      Data.NextData.PrevData := Data.PrevData;
    end;
    if (LeastRecentData = Data) then
    begin
      LeastRecentData := Data.PrevData;
    end;
    if (MostRecentData = Data) then
    begin
      MostRecentData := Data.NextData;
    end;
    Data.Free;
  end;
end;

function TCacheEC.FindDataByKeyAndClass(const Key: WideString; CacheDataClass: TCacheDataClass): TCacheDataEC;
begin
  // Preload queries only check existence. Callers using the returned data
  // must hold the cache lock until they pin it.
  CacheLock.Enter;
  try
    Result := MostRecentData;
    while Result <> nil do
    begin
      if (Pointer(Result.ClassType) = CacheDataClass) and (Result.CacheKey = Key) then
        Exit;
      Result := Result.NextData;
    end;
  finally
    CacheLock.Leave;
  end;
end;

procedure TCacheEC.TouchData(Data: TCacheDataEC);
begin
  if (Data <> MostRecentData) then
  begin
    if (Data.PrevData <> nil) then
    begin
      Data.PrevData.NextData := Data.NextData;
    end;
    if (Data.NextData <> nil) then
    begin
      Data.NextData.PrevData := Data.PrevData;
    end;
    if (LeastRecentData = Data) then
    begin
      LeastRecentData := Data.PrevData;
    end;
    if (MostRecentData = Data) then
    begin
      MostRecentData := Data.NextData;
    end;
    AddDataToLruHead(Data);
  end;
end;

procedure TCacheEC.TrimToBudget(BudgetBytes: Integer);
var
  Data, Removed: TCacheDataEC;
begin
  CacheLock.Enter;
  try
    Data := LeastRecentData;
    while (Data <> nil) and (ResidentBytes >= BudgetBytes) do
    begin
      Removed := Data;
      Data := Data.PrevData;
      if not Removed.IsPinned then
      begin
        Dec(ResidentBytes, Removed.ResidentBytes);
        RemoveAndFreeData(Removed);
      end;
    end;
  finally
    CacheLock.Leave;
  end;
end;

procedure TCacheEC.QueueLoad(PendingLoads: TList; const Key: WideString; DataClass: TCacheDataClass; ControlClass: TCacheControlClass);
var
  Control: TCacheControlEC;
begin
  if FindDataByKeyAndClass(Key, DataClass) <> nil then
    Exit;
  Control := ControlClass.Create;
  Control.SetCacheKey(Key);
  PendingLoads.Add(Control);
end;

procedure TCacheEC.QueueNamedLoadIfMissing(PendingLoads: TList; const CacheKind: WideString; const Key: WideString);
begin
  if CacheKind = 'Alpha' then
    QueueLoad(PendingLoads, Key, TCAlphaBitmapEC, TCAlphaBitmapControlEC)
  else if CacheKind = 'Bitmap' then
    QueueLoad(PendingLoads, Key, TCBitmapEC, TCBitmapControlEC)
  else if CacheKind = 'Trans' then
    QueueLoad(PendingLoads, Key, TCTBitmapEC, TCTBitmapControlEC)
  else if CacheKind = 'GI' then
    QueueLoad(PendingLoads, Key, TCGiEC, TCGiControlEC)
  else if CacheKind = 'GAI' then
    QueueLoad(PendingLoads, Key, TCGaiEC, TCGaiControlEC)
  else if CacheKind = 'Sound' then
    QueueLoad(PendingLoads, Key, TCSoundEC, TCSoundControlEC)
  else if CacheKind = 'PlanetTempl' then
    QueueLoad(PendingLoads, Key, TCPlanetTemplEC, TCPlanetTemplControlEC);
end;

procedure EvictMainMenuShipCachesWhenAddressSpaceHigh;
var
  i: Integer;
  Control: TCacheControlEC;
  Status: TMemoryStatusEx;
begin
  Status.Length := SizeOf(Status);
  QueryGameMemory(Status);
  if (Status.TotalVirtual - Status.AvailVirtual) >= $30000000 then
  begin
    Control := TCacheControlEC.Create;
    for i := 1 to 3 do
    begin
      Control.SetCacheKey('Bm.FormMain3.2ShipA' + IntToStr(i));
      Control.EvictData(TCGaiEC);
    end;
    for i := 1 to 3 do
    begin
      Control.SetCacheKey('Bm.FormMain3.2Ship' + IntToStr(i));
      Control.EvictData(TCGiEC);
    end;
    for i := 1 to 3 do
    begin
      Control.SetCacheKey('Bm.FormMain3.AnimGaalShip0' + IntToStr(i) + 'A');
      Control.EvictData(TCGaiEC);
    end;
    for i := 1 to 3 do
    begin
      Control.SetCacheKey('Bm.FormMain3.AnimGaalShip0' + IntToStr(i));
      Control.EvictData(TCGiEC);
    end;
    Control.SetCacheKey('Bm.FormMain3.2BG');
    Control.EvictData(TCGiEC);
    Control.Free;
  end;
end;

procedure EvictRuinsAndGovernmentCaches;
begin
  EvictBlockChildrenFromCache('Bm.FormRuins', TCGaiEC);
  EvictBlockChildrenFromCache('Bm.GovHD', TCGaiEC);
  EvictBlockChildrenFromCache('Bm.Gov', TCGaiEC);
end;

procedure EvictStarAndBackgroundCaches;
begin
  EvictBlockChildrenFromCache('Bm.Star', TCGaiEC);
  EvictBlockChildrenFromCache('Bm.BGO', TCGaiEC);
end;

procedure EvictBlockChildrenFromCache(BlockPath: WideString; CacheDataClass: TCacheDataClass);
var
  i: Integer;
  Control: TCacheControlEC;
  Data: TDataEC;
begin
  Data := CacheDataRoot;
  for i := 0 to CountDelimitedPartsW(BlockPath, '.') - 1 do
    Data := Data.GetData(ExtractDelimitedPartW(BlockPath, i, '.'));
  Control := TCacheControlEC.Create;
  for i := 0 to Data.IndexedEntryCount - 1 do
  begin
    Control.SetCacheKey(BlockPath + '.' + Data.IndexedEntries[i].Name);
    Control.EvictData(CacheDataClass);
  end;
  Control.Free;
end;

end.
