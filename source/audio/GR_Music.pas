unit GR_Music;

{$I GameOptions.inc}

interface

uses
  GameEvents,
  EC_Thread,
  EC_FileStream,
  VorbisFile,
  GR_Sound,
  SyncObjs;

type
  // A music worker can be reused before the caller wakes. Each request owns
  // its signals until both the worker and any callers have released it.
  IMusicPlayback = interface
    function Started: TGameEventHandle;
    function Finished: TGameEventHandle;
  end;

  TMusicUnit = class(TThreadEC)
  private
    Decoder: TOggWorker;
    RequestedFileName: WideString;
    Buffer: TSoundBuffer;
    DecodeLock: TCriticalSection;
    Stream: TFileStreamEC;
    StartPlaybackEvent, FadeEvent: TGameEventHandle;
    Playback: IMusicPlayback;
    Retiring: Boolean;
    procedure Clear;
    procedure LoadFile(const FileName: WideString);
    procedure Retire(Immediate: Boolean);
    function HasPlayback: Boolean;
    function GetFileName: WideString;
    procedure PlayStream;
  public
    procedure Execute; override;
    constructor Create;
    destructor Destroy; override;
  end;

  TMusicControl = class(TThreadEC)
  private
    QueueChanged: TGameEventHandle;
    ControlLock: TCriticalSection;
    Current, Queued: TMusicUnit;
    LastFileName, FCategoryOverride: WideString;
    function GetCategoryOverride: WideString;
    procedure SetCategoryOverride(const Value: WideString);
    function QueueFile(const FileName: WideString): IMusicPlayback;
    function QueueCategory(const Category: WideString; UseOverride, AvoidRepeat: Boolean): IMusicPlayback;
    procedure StopMusic(Immediate, Wait: Boolean);
  public
    procedure Execute; override;
    constructor Create;
    destructor Destroy; override;
    procedure PlayFile(const FileName: WideString);
    procedure PlayCategory(const Category: WideString; UseOverride: Boolean = True);
    function PlayCategoryAndWait(const Category: WideString; UseOverride: Boolean = True): Boolean;
    procedure RequestFadeOut;
    procedure StopImmediately;
    procedure StopImmediatelyAndWait;
    function HasSelectedMusic: Boolean;
    function IsPlaying: Boolean;
    function GetCurrentFileName: WideString;
    property CategoryOverride: WideString read GetCategoryOverride write SetCategoryOverride;
  end;

implementation

uses
  GlobalsV,
  SysUtils,
  GameDiagnostics,
  DirectSound,
  EC_Str,
  EC_BlockPar,
  GR_Main;

const
  MusicChunkBytes = 2 * VorbisOutputBytesPerSecond;
  MusicEndFadeThresholdBytes = $C800;
  VolumeTickMs = 100;

type
  TMusicPlayback = class(TInterfacedObject, IMusicPlayback)
  private
    StartEvent, FinishEvent: TGameEventHandle;
  public
    constructor Create;
    destructor Destroy; override;
    function Started: TGameEventHandle;
    function Finished: TGameEventHandle;
  end;

constructor TMusicPlayback.Create;
begin
  inherited Create;
  StartEvent := CreateGameEvent(True, False);
  FinishEvent := CreateGameEvent(True, False);
end;

destructor TMusicPlayback.Destroy;
begin
  CloseGameEvent(StartEvent);
  CloseGameEvent(FinishEvent);
  inherited Destroy;
end;

function TMusicPlayback.Started: TGameEventHandle;
begin
  Result := StartEvent;
end;

function TMusicPlayback.Finished: TGameEventHandle;
begin
  Result := FinishEvent;
end;

constructor TMusicUnit.Create;
begin
  inherited Create('music');
  StartPlaybackEvent := CreateGameEvent(False, False);
  FadeEvent := CreateGameEvent(False, False);
  DecodeLock := TCriticalSection.Create;
  Decoder := TOggWorker.Create(@DecodeLock);
  Buffer := SoundManager.AddBuffer(sbStream);
end;

destructor TMusicUnit.Destroy;
begin
  RequestStop;
  // Destruction waits for completion without re-raising a pending worker error.
  WaitGameEvent(IdleEvent, INFINITE);
  Clear;
  CloseGameEvent(StartPlaybackEvent);
  CloseGameEvent(FadeEvent);
  if Buffer <> nil then
    SoundManager.RemoveBuffer(Buffer);
  Decoder.Free;
  DecodeLock.Free;
  inherited Destroy;
end;

procedure TMusicUnit.Clear;
begin
  if Decoder <> nil then
    Decoder.CloseStream;
  if Buffer <> nil then
    Buffer.Clear;
  FreeAndNil(Stream);
end;

procedure TMusicUnit.LoadFile(const FileName: WideString);
begin
  // The controller calls this only on an idle unit. Never reset a pending
  // shutdown or a stop that arrived while the decoder was opening.
  RequestedFileName := FileName;
  Playback := TMusicPlayback.Create;
  Retiring := False;
  ResetGameEvent(StartPlaybackEvent);
  ResetGameEvent(FadeEvent);
  SetPriority(ThreadPriorityLowest);
  Start;
end;

procedure TMusicUnit.Retire(Immediate: Boolean);
begin
  // Serialize cancellation with the final decision to start the buffer. A
  // repeated fade must neither restart the ramp nor hide an immediate stop.
  Lock.Enter;
  try
    if Retiring and not Immediate then
      Exit;
    Retiring := True;
    if Immediate then
      RequestStop
    else
      SetGameEvent(FadeEvent);
  finally
    Lock.Leave;
  end;
end;

function TMusicUnit.HasPlayback: Boolean;
begin
  // Finished releases stop waiters just before TThreadEC publishes IdleEvent.
  // The slot cannot be reused yet, but it no longer has a selected track.
  CheckFailure;
  Result := (Playback <> nil) and (WaitGameEvent(Playback.Finished, 0) = WAIT_TIMEOUT);
end;

function TMusicUnit.GetFileName: WideString;
begin
  if HasPlayback then
    Result := RequestedFileName
  else
    Result := '';
end;

procedure TMusicUnit.PlayStream;
var
  Intro, Ended, FadeAtNextChunk: Boolean;
  VolumeStep: Single;
  NextTick, NowTick: QWord;
  Timeout: Cardinal;
begin
  Intro := (RequestedFileName = 'music\1c.dat') or (RequestedFileName = 'music\logo.dat') or (RequestedFileName = 'music\intro.dat');
  if Intro then
  begin
    Buffer.SetVolumeScale(1);
    VolumeStep := 0;
  end
  else
  begin
    Buffer.SetVolumeScale(0);
    VolumeStep := 0.1;
  end;
  Lock.Enter;
  try
    if Retiring or StopRequested then
      Exit;
    Buffer.Play(False);
    SetGameEvent(Playback.Started);
  finally
    Lock.Leave;
  end;
  NextTick := GetTickCount64 + VolumeTickMs;
  FadeAtNextChunk := False;
  Ended := False;
  repeat
    // Keep the 100 ms ramp cadence even when chunk notifications arrive
    // between ticks. At full volume the worker only wakes for real events.
    Timeout := INFINITE;
    if VolumeStep <> 0 then
    begin
      NowTick := GetTickCount64;
      if NowTick >= NextTick then
      begin
        Buffer.SetVolumeScale(Buffer.VolumeScale + VolumeStep);
        if Buffer.VolumeScale = 0 then
          Exit;
        if Buffer.VolumeScale = 1 then
          VolumeStep := 0;
        NextTick := NowTick + VolumeTickMs;
        Continue;
      end;
      Timeout := NextTick - NowTick;
    end;
    case Buffer.WaitForStream(StopEvent, FadeEvent, 0, Timeout) of
      swStopped: Exit;
      swTimeout: Continue;
      swFade:
      begin
        if Intro or (Buffer.VolumeScale = 0) then
          Exit;
        if VolumeStep >= 0 then
        begin
          VolumeStep := -0.1;
          NextTick := GetTickCount64 + VolumeTickMs;
        end;
      end;
      swReady:
      begin
        if Ended then
          Exit;
        // The decoder reads ahead. Preserve the final chunk of music when
        // fading at EOF, while explicit fade requests interrupt immediately.
        if FadeAtNextChunk and (VolumeStep >= 0) then
        begin
          VolumeStep := -0.1;
          NextTick := GetTickCount64 + VolumeTickMs;
        end;
        Ended := not Buffer.WriteStream(swRefill, Decoder);
        FadeAtNextChunk := not Intro and Stream.EndOfFile and (Stream.FillAvailable + Stream.ReadAvailable <= MusicEndFadeThresholdBytes);
      end;
    end;
  until False;
end;

procedure TMusicUnit.Execute;
var
  Format: TSoundWaveFormat;
begin
  try
    try
      if IsStopRequested then
        Exit;
      Stream := TFileStreamEC.Create($400FF, RequestedFileName);
      if IsStopRequested or (OpenVorbisStream(Decoder, Format, Stream) = 0) then
        Exit;
      Buffer.InitStream(MusicChunkBytes, @Format);
      if IsStopRequested or not Buffer.WriteStream(swPrime, Decoder) then
        Exit;
      if Buffer.WaitForStream(StopEvent, FadeEvent, StartPlaybackEvent, INFINITE) <> swReady then
        Exit;
      SetPriority(ThreadPriorityAboveNormal);
      PlayStream;
    except
      LogCurrentGameException('audio', 'Music playback stopped: ' + RequestedFileName, gllWarning);
    end;
  finally
    try
      Clear;
    finally
      // Short clips, invalid streams, cancellations and cleanup failures
      // must also release a movie waiting for this specific attempt.
      SetGameEvent(Playback.Finished);
    end;
  end;
end;

constructor TMusicControl.Create;
begin
  inherited Create('music-control');
  ControlLock := TCriticalSection.Create;
  if MusicEnabled then
  begin
    QueueChanged := CreateGameEvent(False, False);
    Current := TMusicUnit.Create;
    Queued := TMusicUnit.Create;
    SetPriority(ThreadPriorityAboveNormal);
    Start;
  end;
end;

destructor TMusicControl.Destroy;
begin
  RequestStop;
  WaitGameEvent(IdleEvent, INFINITE);
  if Current <> nil then
    Current.RequestStop;
  if Queued <> nil then
    Queued.RequestStop;
  Current.Free;
  Queued.Free;
  CloseGameEvent(QueueChanged);
  ControlLock.Free;
  inherited Destroy;
end;

procedure TMusicControl.Execute;
var
  Events: array[0..2] of TGameEventHandle;
  Count: Integer;
  Previous: TMusicUnit;
begin
  Events[0] := StopEvent;
  Events[1] := QueueChanged;
  repeat
    ControlLock.Enter;
    try
      if IsStopRequested then
        Exit;
      Count := 2;
      // Wakes can describe a superseded request. Recheck both slots under
      // the lock and only wait on Current while a successor needs its slot.
      if Queued.IsRunning and not Queued.IsStopRequested then
      begin
        if Current.IsRunning then
        begin
          Events[2] := Current.IdleEvent;
          Count := 3;
        end
        else
        begin
          Previous := Current;
          Current := Queued;
          Queued := Previous;
          LastFileName := Current.RequestedFileName;
          SetGameEvent(Current.StartPlaybackEvent);
        end;
      end;
    finally
      ControlLock.Leave;
    end;
    if WaitGameEvents(Count, @Events[0], False, INFINITE) = WAIT_FAILED then
      raise EGameDiagnosticException.Create('Waiting for music queue');
  until False;
end;

function TMusicControl.QueueFile(const FileName: WideString): IMusicPlayback;
begin
  // ControlLock serializes selection and promotion. A cancelled decoder can
  // finish under this lock because it waits on StopEvent as well as promotion.
  if not MusicEnabled or (FileName = '') or IsStopRequested then
    Exit(nil);
  CheckFailure;
  if Queued.IsRunning then
  begin
    Queued.RequestStop;
    Queued.WaitForIdle(INFINITE);
  end;
  Queued.LoadFile(FileName);
  Result := Queued.Playback;
  if Current.IsRunning then
    Current.Retire(False);
  SetGameEvent(QueueChanged);
  LogGameMessage(gllDebug, 'audio', 'Queued music playback: ' + FileName);
end;

procedure TMusicControl.PlayFile(const FileName: WideString);
begin
  ControlLock.Enter;
  try
    QueueFile(FileName);
  finally
    ControlLock.Leave;
  end;
end;

function ChooseMusicFile(const Category, CurrentFile: WideString): WideString;
var
  Block: TBlockParEC;
  Count, Index, Weight: Integer;
begin
  Result := '';
  try
    Block := MainDataConfig.GetBlockByPath('Music.' + Category);
    Count := Block.GetParamCount;
    for Index := 0 to Count - 1 do
      if (Block.GetParamValue(Index) <> '') and (TrimWideString(LowerCaseWideString(Block.GetParamValue(Index))) = CurrentFile) then
        Exit(CurrentFile);
    Weight := 0;
    for Index := 0 to Count - 1 do
      if Block.GetParamValue(Index) <> '' then
        Inc(Weight, ExtractDigitsToIntW(Block.GetParamName(Index)));
    if Weight <= 0 then
      Exit;
    Weight := Random(Weight);
    for Index := 0 to Count - 1 do
      if Block.GetParamValue(Index) <> '' then
      begin
        Dec(Weight, ExtractDigitsToIntW(Block.GetParamName(Index)));
        if Weight < 0 then
          Exit(TrimWideString(LowerCaseWideString(Block.GetParamValue(Index))));
      end;
  except
    LogCurrentGameException('audio', 'Selecting music category ' + Category, gllWarning);
  end;
end;

function TMusicControl.QueueCategory(const Category: WideString; UseOverride, AvoidRepeat: Boolean): IMusicPlayback;
var
  Attempts: Integer;
  Chosen, CurrentFile: WideString;
begin
  Result := nil;
  if not MusicEnabled then
    Exit;
  ControlLock.Enter;
  try
    // A -> B -> A during A's fade needs a new A. Reusing the retiring
    // request would report a stale start and leave B queued.
    if Current.Retiring then
    begin
      CurrentFile := '';
      AvoidRepeat := False;
    end
    else
      CurrentFile := Current.GetFileName;
    if not UseOverride or (FCategoryOverride = '') then
    begin
      Chosen := ChooseMusicFile(Category, CurrentFile);
      if AvoidRepeat and (Chosen <> '') and (Chosen <> CurrentFile) and (Chosen = LastFileName) then
        Chosen := ChooseMusicFile('All', CurrentFile);
    end
    else
      for Attempts := 1 to 21 do
      begin
        Chosen := ChooseMusicFile(FCategoryOverride, CurrentFile);
        if not AvoidRepeat or (Chosen = '') or (Chosen = CurrentFile) or (Chosen <> LastFileName) then
          Break;
      end;
    if Chosen = '' then
      Exit;
    if Chosen = CurrentFile then
      Result := Current.Playback
    else
      Result := QueueFile(Chosen);
  finally
    ControlLock.Leave;
  end;
end;

procedure TMusicControl.PlayCategory(const Category: WideString; UseOverride: Boolean);
begin
  QueueCategory(Category, UseOverride, True);
end;

function TMusicControl.PlayCategoryAndWait(const Category: WideString; UseOverride: Boolean): Boolean;
var
  Request: IMusicPlayback;
  Events: array[0..3] of TGameEventHandle;
begin
  // A replayed movie needs its own soundtrack even if it just finished.
  Request := QueueCategory(Category, UseOverride, False);
  if Request = nil then
    Exit(False);
  // Start the video clock only once this request has played or failed.
  // Release ControlLock before waiting so promotion and cancellation can run.
  Events[0] := Request.Started;
  Events[1] := Request.Finished;
  Events[2] := StopEvent;
  Events[3] := IdleEvent;
  case WaitGameEvents(Length(Events), @Events, False, INFINITE) of
    WAIT_OBJECT_0: Result := True;
    WAIT_OBJECT_0 + 1, WAIT_OBJECT_0 + 2: Result := False;
    WAIT_OBJECT_0 + 3:
    begin
      CheckFailure;
      Result := False;
    end;
  else
    raise EGameDiagnosticException.Create('Waiting for music playback');
  end;
end;

procedure TMusicControl.StopMusic(Immediate, Wait: Boolean);
var
  Pending, Playing: IMusicPlayback;
begin
  if not MusicEnabled then
    Exit;
  ControlLock.Enter;
  try
    // A request for silence must also drop any successor. Replacing music
    // instead signals only the outgoing track in QueueFile.
    if Queued.IsRunning then
    begin
      Pending := Queued.Playback;
      Queued.RequestStop;
      SetGameEvent(QueueChanged);
    end;
    if Current.IsRunning then
    begin
      Playing := Current.Playback;
      Current.Retire(Immediate);
    end;
  finally
    ControlLock.Leave;
  end;
  if Wait then
  begin
    if Pending <> nil then
      if WaitGameEvent(Pending.Finished, INFINITE) <> WAIT_OBJECT_0 then
        raise EGameDiagnosticException.Create('Waiting for queued music to stop');
    if Playing <> nil then
      if WaitGameEvent(Playing.Finished, INFINITE) <> WAIT_OBJECT_0 then
        raise EGameDiagnosticException.Create('Waiting for music to stop');
  end;
end;

procedure TMusicControl.RequestFadeOut;
begin
  StopMusic(False, False);
end;

procedure TMusicControl.StopImmediately;
begin
  StopMusic(True, False);
end;

procedure TMusicControl.StopImmediatelyAndWait;
begin
  StopMusic(True, True);
end;

function TMusicControl.GetCategoryOverride: WideString;
begin
  ControlLock.Enter;
  try
    Result := FCategoryOverride;
  finally
    ControlLock.Leave;
  end;
end;

procedure TMusicControl.SetCategoryOverride(const Value: WideString);
begin
  ControlLock.Enter;
  try
    FCategoryOverride := Value;
  finally
    ControlLock.Leave;
  end;
end;

function TMusicControl.GetCurrentFileName: WideString;
begin
  ControlLock.Enter;
  try
    if Current <> nil then
      Result := Current.GetFileName
    else
      Result := '';
  finally
    ControlLock.Leave;
  end;
end;

function TMusicControl.HasSelectedMusic: Boolean;
begin
  ControlLock.Enter;
  try
    CheckFailure;
    Result := (Current <> nil) and (Current.HasPlayback or Queued.HasPlayback);
  finally
    ControlLock.Leave;
  end;
end;

function TMusicControl.IsPlaying: Boolean;
begin
  ControlLock.Enter;
  try
    Result := (Current <> nil) and Current.Buffer.IsPlaying;
  finally
    ControlLock.Leave;
  end;
end;

end.
