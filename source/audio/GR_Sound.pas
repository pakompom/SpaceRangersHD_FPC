unit GR_Sound;

{$I GameOptions.inc}

interface

uses
  GameEvents,
  EC_Struct,
  DirectSound,
  SyncObjs,
  VorbisFile;

type

  TStreamWrite = (swPrime, swRefill);
  TStreamWake = (swReady, swStopped, swFade, swTimeout);

  PSoundWaveFormat = ^TSoundWaveFormat;

  TSoundBuffer = class;

  TSoundBufferControl = class;

  TSoundControl = class;

  TSoundBufferControl = class(TObjectEx)
    SoundPath: WideString;
    SoundGroup: Integer;
    Looping: Boolean;
    Buffer: TSoundBuffer;
    Volume: Single;
    Pan: Single;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure Configure(const Path: WideString; Group: Integer; ALooping: Boolean);
    procedure SetVolume(Value: Single);
    procedure SetPan(Value: Single);
    procedure Play;
    function IsPlaying: Boolean;
  end;

  TSoundBufferKind = (sbEffect, sbStream);

  TSoundBuffer = class(TObjectEx)
    Prev: TSoundBuffer;
    Next: TSoundBuffer;
    AutoRelease: Boolean;
    Streaming: Boolean;
    DirectBuffer: IDirectSoundBuffer;
    Notify: IDirectSoundNotify;
    StreamEvents: array of TGameEventHandle;
    BufferBytes: Integer;
    WaveFormat: TSoundWaveFormat;
    Volume: Single;
    VolumeScale: Single;
    FadingOut: Boolean;
    SoundGroup: Integer;
    Controller: TSoundBufferControl;
    WriteOffset: Integer;
    LastPlayCursor: Cardinal;
    constructor Create(Kind: TSoundBufferKind);
    destructor Destroy; override;
    procedure Clear;
    procedure Init(ByteCount: Integer; Format: PSoundWaveFormat);
    procedure InitStream(ChunkBytes: Integer; Format: PSoundWaveFormat);
    procedure ClearBuf;
    procedure Write(Data: Pointer; ByteCount: Cardinal; Format: PSoundWaveFormat);
    function WriteStream(Mode: TStreamWrite; var Decoder: TOggWorker): Boolean;
    procedure Play(Looping: Boolean);
    function WaitForStream(Stop, Fade, StartPlayback: TGameEventHandle; Timeout: Cardinal): TStreamWake;
    function IsPlaying: Boolean;
    procedure SetVolume(Value: Single);
    procedure SetVolumeScale(Value: Single);
    procedure SetPan(Value: Single);
  end;

  TSoundControl = class(TObjectEx)
    FirstBuffer: TSoundBuffer;
    LastBuffer: TSoundBuffer;
    DirectSound: IDirectSound;
    Lock: TCriticalSection;
    LastFadeTick: Cardinal;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure StopUncontrolledSounds;
    function AddBuffer(Kind: TSoundBufferKind = sbEffect): TSoundBuffer;
    procedure RemoveBuffer(Buffer: TSoundBuffer);
    function SuppressGroup(Group: Integer; Volume: Single): Boolean;
    procedure RemoveFinishedBuffers;
    procedure ApplyVolumes(MusicOnly: Boolean = False);
    procedure UpdateFades;
    procedure PlaySound(const Path: WideString);
    function PlayEffect(const Path: WideString; Group: Integer; Volume: Single; Pan: Single): TSoundBuffer;
    function PlayLoop(const Path: WideString; Group: Integer; Volume: Single; Pan: Single): TSoundBuffer;
    procedure SignalStop;
  end;

implementation

uses
  GlobalsV,
  SysUtils,
  GR_Main,
  GameSystem,
  GameDiagnostics,
  EC_Cache,
  EC_CacheSound,
  GameAudio,
  EC_Mem,
  Math;

const
  UnsignedPcmSilence = $80;
  StreamChunkCount = 3;
  StopSlot = 0;
  FirstChunkSlot = 1;

function SoundErrorText(Code: Integer): AnsiString;
begin
  Result := '';
  case Code of
    DS_OK: Result := 'DS_OK';
    DSERR_INVALIDPARAM: Result := 'DSERR_INVALIDPARAM';
    DSERR_GENERIC: Result := 'DSERR_GENERIC';
    DSERR_BADFORMAT: Result := 'DSERR_BADFORMAT';
    DSERR_UNSUPPORTED: Result := 'DSERR_UNSUPPORTED';
  else
    Result := 'unknown audio status $' + IntToHex(Cardinal(Code), 8);
  end;
end;

procedure CheckSoundStatus(Status: Integer; const Operation: UnicodeString);
begin
  if Status <> DS_OK then
    raise EGameDiagnosticException.Create(
        'Audio ' + Operation + ': ' + SoundErrorText(Status) + ' (status=$' + IntToHex(Cardinal(Status), 8) + ')');
end;

constructor TSoundBufferControl.Create;
begin
  inherited Create;
end;

destructor TSoundBufferControl.Destroy;
begin
  Clear;
  inherited Destroy;
end;

procedure TSoundBufferControl.Clear;
begin
  if Buffer <> nil then
  begin
    Buffer.Controller := nil;
    Buffer.Clear;
    Buffer := nil;
    Volume := 0;
    Pan := 0;
  end;
end;

procedure TSoundBufferControl.Configure(const Path: WideString; Group: Integer; ALooping: Boolean);
begin
  if SoundPath <> Path then
  begin
    Clear;
    SoundGroup := Group;
    SoundPath := Path;
    Looping := ALooping;
  end;
end;

procedure TSoundBufferControl.SetVolume(Value: Single);
begin
  if Volume = Value then
    Exit;
  if Looping then
  begin
    if Value = 0 then
    begin
      if Buffer <> nil then
        Clear;
    end
    else
    begin
      Volume := Value;
      if Buffer = nil then
      begin
        Buffer := SoundManager.PlayLoop(SoundPath, SoundGroup, Volume, Pan);
        if Buffer <> nil then
          Buffer.Controller := Self;
      end
      else
        Buffer.SetVolumeScale(Volume);
    end;
  end
  else
  begin
    Volume := Value;
    if Buffer <> nil then
      Buffer.SetVolumeScale(Volume);
  end;
end;

procedure TSoundBufferControl.SetPan(Value: Single);
begin
  if Pan = Value then
    Exit;
  Pan := Value;
  if Looping then
  begin
    if Buffer = nil then
    begin
      Buffer := SoundManager.PlayLoop(SoundPath, SoundGroup, Volume, Pan);
      if Buffer <> nil then
        Buffer.Controller := Self;
    end
    else
      Buffer.SetPan(Pan);
  end
  else if Buffer <> nil then
    Buffer.SetPan(Pan);
end;

procedure TSoundBufferControl.Play;
begin
  if Looping then
    Exit;
  if Buffer <> nil then
    Clear;
  Buffer := SoundManager.PlayEffect(SoundPath, SoundGroup, Volume, Pan);
  if Buffer <> nil then
    Buffer.Controller := Self;
end;

function TSoundBufferControl.IsPlaying: Boolean;
begin
  Result := False;
  if Buffer <> nil then
    Result := Buffer.IsPlaying;
end;

constructor TSoundBuffer.Create(Kind: TSoundBufferKind);
var
  i: Integer;
begin
  inherited Create;
  Volume := 1;
  VolumeScale := 1;
  // Shutdown can arrive before InitStream or between tracks. Keep the manual
  // stop event across Clear and reset only chunk notifications on Play.
  if Kind = sbStream then
  begin
    SetLength(StreamEvents, FirstChunkSlot + StreamChunkCount);
    for i := 0 to High(StreamEvents) do
      StreamEvents[i] := CreateGameEvent(i = StopSlot, False);
  end;
end;

destructor TSoundBuffer.Destroy;
var
  Event: TGameEventHandle;
begin
  Clear;
  for Event in StreamEvents do
    CloseGameEvent(Event);
  inherited Destroy;
end;

procedure TSoundBuffer.Clear;
begin
  SoundManager.Lock.Enter;
  try
    if Controller <> nil then
    begin
      Controller.Buffer := nil;
      Controller.Volume := 0;
      Controller := nil;
    end;
    if DirectBuffer <> nil then
      DirectBuffer.Stop;
    Notify := nil;
    DirectBuffer := nil;
    BufferBytes := 0;
    Streaming := False;
    FillChar(WaveFormat, SizeOf(WaveFormat), 0);
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.Init(ByteCount: Integer; Format: PSoundWaveFormat);
var
  Status: Integer;
begin
  SoundManager.Lock.Enter;
  try
    Clear;
    BufferBytes := ByteCount;
    WaveFormat := Format^;
    Status := SoundManager.DirectSound.CreateSoundBuffer(WaveFormat, ByteCount, DirectBuffer);
    CheckSoundStatus(Status, 'CreateSoundBuffer(effect)');
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.InitStream(ChunkBytes: Integer; Format: PSoundWaveFormat);
var
  Status: Integer;
  Positions: array[0..StreamChunkCount - 1] of TDSPositionNotify;
  i: Integer;
begin
  SoundManager.Lock.Enter;
  try
    if StreamEvents = nil then
      raise EGameDiagnosticException.Create('InitStream requires a streaming buffer');
    Clear;
    WriteOffset := 0;
    LastPlayCursor := 0;
    BufferBytes := ChunkBytes;
    WaveFormat := Format^;
    Status := SoundManager.DirectSound.CreateSoundBuffer(WaveFormat, ChunkBytes * StreamChunkCount, DirectBuffer);
    CheckSoundStatus(Status, 'CreateSoundBuffer(stream)');
    Status := DirectBuffer.QueryInterface(IDirectSoundNotify, Notify);
    CheckSoundStatus(Status, 'QueryInterface(stream notifications)');
    for i := 0 to High(Positions) do
    begin
      Positions[i].EventHandle := StreamEvents[FirstChunkSlot + i];
      if i = 0 then
        Positions[i].Offset := ChunkBytes * StreamChunkCount - 1
      else
        Positions[i].Offset := i * ChunkBytes - 1;
    end;
    Status := Notify.SetNotificationPositions(Length(Positions), @Positions[0]);
    CheckSoundStatus(Status, 'SetNotificationPositions(stream)');
    ClearBuf;
    SetVolume(MusicVolume * MusicVolumeScale);
    SetVolumeScale(1);
    Streaming := True;
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.ClearBuf;
var
  Data: Pointer;
  Bytes: Cardinal;
  Status: Integer;
begin
  SoundManager.Lock.Enter;
  try
    Data := nil;
    Bytes := 0;
    if DirectBuffer = nil then
      Exit;
    Status := DirectBuffer.Lock(0, 0, @Data, @Bytes, nil, nil, DSBLOCK_ENTIREBUFFER);
    CheckSoundStatus(Status, 'Lock(clear buffer)');
    if WaveFormat.BitsPerSample = 8 then
      System.FillChar(Pointer(Data)^, Bytes, UnsignedPcmSilence)
    else
      FillChar(Data^, Bytes, 0);
    Status := DirectBuffer.Unlock(Data, Bytes, nil, 0);
    CheckSoundStatus(Status, 'Unlock(clear buffer)');
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.Write(Data: Pointer; ByteCount: Cardinal; Format: PSoundWaveFormat);
var
  Dest: Pointer;
  Bytes: Cardinal;
  Status: Integer;
begin
  SoundManager.Lock.Enter;
  try
    if (Cardinal(BufferBytes) < ByteCount) or not CompareMem(@WaveFormat, Format, SizeOf(WaveFormat)) or Streaming then
      Init(ByteCount, Format);
    if DirectBuffer = nil then
      Exit;
    Dest := nil;
    Bytes := 0;
    Status := DirectBuffer.Lock(0, ByteCount, @Dest, @Bytes, nil, nil, DSBLOCK_ENTIREBUFFER);
    CheckSoundStatus(Status, 'Lock(write effect)');
    System.Move(Pointer(Data)^, Pointer(Dest)^, ByteCount);
    Status := DirectBuffer.Unlock(Dest, Bytes, nil, 0);
    CheckSoundStatus(Status, 'Unlock(write effect)');
  finally
    SoundManager.Lock.Leave;
  end;
end;

function TSoundBuffer.WriteStream(Mode: TStreamWrite; var Decoder: TOggWorker): Boolean;
var
  Offset: Integer;
  Dest: Pointer;
  LockedBytes: Cardinal;
  Status, ReadBytes, WantedBytes: Integer;
  Temp: Pointer;
  PlayCursor, WriteCursor, PlayedChunkStart: Cardinal;
begin
  SoundManager.Lock.Enter;
  Result := False;
  try
    if not Streaming then
      Exit;
    if DirectBuffer = nil then
      Exit;
    if Mode = swPrime then
    begin
      Offset := 0;
      WantedBytes := BufferBytes * StreamChunkCount;
    end
    else
    begin
      DirectBuffer.GetCurrentPosition(@PlayCursor, @WriteCursor);
      PlayedChunkStart := PlayCursor div Cardinal(BufferBytes) * Cardinal(BufferBytes);
      if LastPlayCursor = PlayedChunkStart then
      begin
        Result := True;
        Exit;
      end;
      LastPlayCursor := PlayedChunkStart;
      if Cardinal(WriteOffset) >= PlayedChunkStart then
      begin
        if Cardinal(WriteOffset) >= WriteCursor then
        begin
          WantedBytes := BufferBytes * StreamChunkCount - WriteOffset;
          Offset := WriteOffset;
          WriteOffset := 0;
        end
        else
        begin
          Offset := (Cardinal(BufferBytes) + WriteCursor - 1) div Cardinal(BufferBytes) * Cardinal(BufferBytes);
          if BufferBytes * StreamChunkCount <= Offset then
          begin
            Offset := 0;
            WantedBytes := PlayedChunkStart;
            WriteOffset := PlayedChunkStart;
          end
          else
          begin
            WriteOffset := 0;
            WantedBytes := BufferBytes * StreamChunkCount - Offset;
          end;
        end;
      end
      else
      begin
        Offset := WriteOffset;
        WantedBytes := PlayedChunkStart - Cardinal(Offset);
        if WantedBytes <= 0 then
        begin
          Result := True;
          Exit;
        end;
        Inc(WriteOffset, WantedBytes);
      end;
    end;
    ReadBytes := WantedBytes;
    Temp := AllocEC(ReadBytes);
    try
      if ReadVorbisSamples(Decoder, Temp, ReadBytes) = 0 then
        ReadBytes := 0;
      if ReadBytes > 0 then
      begin
        Dest := nil;
        LockedBytes := 0;
        Status := DirectBuffer.Lock(Offset, ReadBytes, @Dest, @LockedBytes, nil, nil, 0);
        CheckSoundStatus(Status, 'Lock(write stream)');
        System.Move(Pointer(Temp)^, Pointer(Dest)^, ReadBytes);
        if BufferBytes > ReadBytes then
        begin
          if WaveFormat.BitsPerSample = 8 then
            System.FillChar(Pointer(PAnsiChar(Dest) + ReadBytes)^, BufferBytes - ReadBytes, UnsignedPcmSilence)
          else
            FillChar(Pointer(PAnsiChar(Dest) + ReadBytes)^, BufferBytes - ReadBytes, 0);
        end;
        Status := DirectBuffer.Unlock(Dest, LockedBytes, nil, 0);
        CheckSoundStatus(Status, 'Unlock(write stream)');
      end;
    finally
      FreeEC(Temp);
    end;
  finally
    SoundManager.Lock.Leave;
  end;
  Result := ReadBytes >= WantedBytes;
end;

procedure TSoundBuffer.Play(Looping: Boolean);
var
  Status, i: Integer;
begin
  SoundManager.Lock.Enter;
  try
    if DirectBuffer = nil then
      Exit;
    if not Streaming then
    begin
      if Looping then
        Status := DirectBuffer.Play(0, 0, DSBPLAY_LOOPING)
      else
        Status := DirectBuffer.Play(0, 0, 0);
      CheckSoundStatus(Status, 'Play(effect)');
    end
    else
    begin
      for i := FirstChunkSlot to High(StreamEvents) do
        ResetGameEvent(StreamEvents[i]);
      Status := DirectBuffer.Play(0, 0, DSBPLAY_LOOPING);
      CheckSoundStatus(Status, 'Play(stream)');
    end;
  finally
    SoundManager.Lock.Leave;
  end;
end;

function TSoundBuffer.WaitForStream(Stop, Fade, StartPlayback: TGameEventHandle; Timeout: Cardinal): TStreamWake;
var
  Events: array[0..2 + StreamChunkCount] of TGameEventHandle;
  Count, Index: Integer;
begin
  // Wait-any takes the first ready event. Shutdown survives track changes. The
  // worker's own stop and fade signals also interrupt deferred playback.
  Events[0] := StreamEvents[StopSlot];
  Events[1] := Stop;
  Events[2] := Fade;
  if StartPlayback <> 0 then
  begin
    Events[3] := StartPlayback;
    Count := 4;
  end
  else
  begin
    for Index := 0 to StreamChunkCount - 1 do
      Events[3 + Index] := StreamEvents[FirstChunkSlot + Index];
    Count := Length(Events);
  end;
  case WaitGameEvents(Count, @Events[0], False, Timeout) of
    WAIT_OBJECT_0, WAIT_OBJECT_0 + 1: Result := swStopped;
    WAIT_OBJECT_0 + 2: Result := swFade;
    WAIT_OBJECT_0 + 3..WAIT_OBJECT_0 + 2 + StreamChunkCount: Result := swReady;
    WAIT_TIMEOUT: Result := swTimeout;
  else
    raise EGameDiagnosticException.Create('Waiting for music stream');
  end;
end;

function TSoundBuffer.IsPlaying: Boolean;
var
  Flags: Cardinal;
  Status: Integer;
begin
  SoundManager.Lock.Enter;
  Result := False;
  try
    if DirectBuffer = nil then
      Exit;
    Status := DirectBuffer.GetStatus(Flags);
    CheckSoundStatus(Status, 'GetStatus(buffer)');
  finally
    SoundManager.Lock.Leave;
  end;
  Result := (Flags and DSBSTATUS_PLAYING) = DSBSTATUS_PLAYING;
end;

procedure TSoundBuffer.SetVolume(Value: Single);
var
  Status: Integer;
  Minimum: Single;
  Operation: UnicodeString;
begin
  SoundManager.Lock.Enter;
  try
    Volume := Value;
    if DirectBuffer = nil then
      Exit;
    Minimum := -3000;
    if Value = 0 then
      Status := DirectBuffer.SetVolume(DSBVOLUME_MIN)
    else
      Status := DirectBuffer.SetVolume(Round((0 - Minimum) * (Volume * VolumeScale) + Minimum));
    if Status <> DS_OK then
    begin
      Operation := 'SetVolume(value=' + FloatToStr(Value) + ', scale=' + FloatToStr(VolumeScale) + ')';
      if Controller <> nil then
        Operation := Operation + ' for ' + Controller.SoundPath;
      CheckSoundStatus(Status, Operation);
    end;
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.SetVolumeScale(Value: Single);
begin
  // ApplyVolumes can update the base volume while the music worker fades.
  SoundManager.Lock.Enter;
  try
    VolumeScale := EnsureRange(Value, 0, 1);
    SetVolume(Volume);
  finally
    SoundManager.Lock.Leave;
  end;
end;

procedure TSoundBuffer.SetPan(Value: Single);
var
  Status, Pan: Integer;
begin
  SoundManager.Lock.Enter;
  try
    if DirectBuffer = nil then
      Exit;
    Pan := Round(10000 * Value);
    if Pan < DSBPAN_LEFT then
      Pan := DSBPAN_LEFT
    else if Pan > DSBPAN_RIGHT then
      Pan := DSBPAN_RIGHT;
    Status := DirectBuffer.SetPan(Pan);
    CheckSoundStatus(Status, 'SetPan(buffer)');
  finally
    SoundManager.Lock.Leave;
  end;
end;

constructor TSoundControl.Create;
begin
  inherited Create;
  Lock := TCriticalSection.Create;
  if SoundEnabled or MusicEnabled then
    try
      DirectSound := CreateGameSound;
    except
      LogCurrentGameException('audio', 'Initialization failed; continuing without sound or music', gllWarning);
      SoundEnabled := False;
      MusicEnabled := False;
    end;
end;

destructor TSoundControl.Destroy;
begin
  Clear;
  DirectSound := nil;
  Lock.Free;
  inherited Destroy;
end;

procedure TSoundControl.Clear;
begin
  while FirstBuffer <> nil do
    RemoveBuffer(FirstBuffer);
end;

procedure TSoundControl.StopUncontrolledSounds;
var
  NextBuffer, Buffer: TSoundBuffer;
begin
  Lock.Enter;
  try
    NextBuffer := FirstBuffer;
    while NextBuffer <> nil do
    begin
      Buffer := NextBuffer;
      NextBuffer := NextBuffer.Next;
      if (Buffer.Controller = nil) and not Buffer.Streaming and Buffer.IsPlaying then
        RemoveBuffer(Buffer);
    end;
  finally
    Lock.Leave;
  end;
end;

function TSoundControl.AddBuffer(Kind: TSoundBufferKind): TSoundBuffer;
var
  Buffer: TSoundBuffer;
begin
  Lock.Enter;
  try
    Buffer := TSoundBuffer.Create(Kind);
    if LastBuffer <> nil then
      LastBuffer.Next := Buffer;
    Buffer.Prev := LastBuffer;
    Buffer.Next := nil;
    LastBuffer := Buffer;
    if FirstBuffer = nil then
      FirstBuffer := Buffer;
  finally
    Lock.Leave;
  end;
  Result := Buffer;
end;

procedure TSoundControl.RemoveBuffer(Buffer: TSoundBuffer);
begin
  Lock.Enter;
  try
    if Buffer.Prev <> nil then
      Buffer.Prev.Next := Buffer.Next;
    if Buffer.Next <> nil then
      Buffer.Next.Prev := Buffer.Prev;
    if LastBuffer = Buffer then
      LastBuffer := Buffer.Prev;
    if FirstBuffer = Buffer then
      FirstBuffer := Buffer.Next;
    Buffer.Free;
  finally
    Lock.Leave;
  end;
end;

function TSoundControl.SuppressGroup(Group: Integer; Volume: Single): Boolean;
var
  Buffer: TSoundBuffer;
begin
  Result := False;
  Lock.Enter;
  try
    Buffer := FirstBuffer;
    while Buffer <> nil do
    begin
      if Buffer.SoundGroup = Group then
      begin
        if Buffer.VolumeScale >= Volume then
        begin
          Result := True;
          Exit;
        end;
        Buffer.FadingOut := True;
        if Buffer.Controller <> nil then
        begin
          Buffer.Controller.Buffer := nil;
          Buffer.Controller.Volume := 0;
          Buffer.Controller := nil;
        end;
      end;
      Buffer := Buffer.Next;
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TSoundControl.RemoveFinishedBuffers;
var
  NextBuffer, Buffer: TSoundBuffer;
begin
  Lock.Enter;
  try
    NextBuffer := FirstBuffer;
    while NextBuffer <> nil do
    begin
      Buffer := NextBuffer;
      NextBuffer := NextBuffer.Next;
      if Buffer.AutoRelease and not Buffer.IsPlaying then
        RemoveBuffer(Buffer);
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TSoundControl.ApplyVolumes(MusicOnly: Boolean);
var
  Buffer: TSoundBuffer;
begin
  Lock.Enter;
  try
    Buffer := FirstBuffer;
    while Buffer <> nil do
    begin
      if Buffer.Streaming then
        Buffer.SetVolume(MusicVolume * MusicVolumeScale)
      else if not MusicOnly then
        Buffer.SetVolume(SoundVolume);
      Buffer := Buffer.Next;
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TSoundControl.UpdateFades;
var
  NextBuffer, Buffer: TSoundBuffer;
  NewVolume: Single;
  Tick: Cardinal;
begin
  Tick := GameTickCount;
  if Tick - LastFadeTick < 10 then
    Exit;
  LastFadeTick := Tick;
  Lock.Enter;
  try
    NextBuffer := FirstBuffer;
    while NextBuffer <> nil do
    begin
      Buffer := NextBuffer;
      NextBuffer := NextBuffer.Next;
      if Buffer.FadingOut then
      begin
        NewVolume := Max(0, Buffer.VolumeScale - 0.05);
        if NewVolume > 0.05 then
          Buffer.SetVolumeScale(NewVolume)
        else
          RemoveBuffer(Buffer);
      end;
    end;
  finally
    Lock.Leave;
  end;
end;

procedure TSoundControl.PlaySound(const Path: WideString);
var
  Control: TCSoundControlEC;
  Sound: TCSoundEC;
  Buffer: TSoundBuffer;
begin
  if Path = '' then
    Exit;
  if not SoundEnabled then
    Exit;
  Control := nil;
  RemoveFinishedBuffers;
  try
    Control := TCSoundControlEC.Create;
    Control.SetCacheKey(Path);
    Sound := AcquireCachedSound(Control);
    Buffer := AddBuffer;
    Buffer.AutoRelease := True;
    Buffer.Write(Sound.SampleData, Sound.SampleDataSize, @Sound.Format);
    Buffer.SetVolume(SoundVolume);
    Buffer.SetVolumeScale(1);
    Buffer.Play(False);
  finally
    if Control <> nil then
    begin
      Control.Release;
      Control.Free;
    end;
  end;
end;

function TSoundControl.PlayEffect(const Path: WideString; Group: Integer; Volume, Pan: Single): TSoundBuffer;
var
  Control: TCSoundControlEC;
  Sound: TCSoundEC;
  Buffer: TSoundBuffer;
begin
  Result := nil;
  if Path = '' then
    Exit;
  if not SoundEnabled then
    Exit;
  Control := nil;
  RemoveFinishedBuffers;
  if (Group <> 0) and SuppressGroup(Group, Volume) then
    Exit;
  try
    Control := TCSoundControlEC.Create;
    Control.SetCacheKey(Path);
    Sound := AcquireCachedSound(Control);
    Buffer := AddBuffer;
    Buffer.SoundGroup := Group;
    Buffer.AutoRelease := True;
    Buffer.Write(Sound.SampleData, Sound.SampleDataSize, @Sound.Format);
    Buffer.SetVolume(SoundVolume);
    Buffer.SetVolumeScale(Volume);
    Buffer.SetPan(Pan);
    Buffer.Play(False);
    Result := Buffer;
  finally
    if Control <> nil then
    begin
      Control.Release;
      Control.Free;
    end;
  end;
end;

function TSoundControl.PlayLoop(const Path: WideString; Group: Integer; Volume, Pan: Single): TSoundBuffer;
var
  Control: TCSoundControlEC;
  Sound: TCSoundEC;
  Buffer: TSoundBuffer;
begin
  Result := nil;
  if Path = '' then
    Exit;
  if not SoundEnabled then
    Exit;
  Control := nil;
  RemoveFinishedBuffers;
  if (Group <> 0) and SuppressGroup(Group, Volume) then
    Exit;
  try
    Control := TCSoundControlEC.Create;
    Control.SetCacheKey(Path);
    Sound := AcquireCachedSound(Control);
    Buffer := AddBuffer;
    Buffer.SoundGroup := Group;
    Buffer.AutoRelease := True;
    Buffer.Write(Sound.SampleData, Sound.SampleDataSize, @Sound.Format);
    Buffer.SetVolume(SoundVolume);
    Buffer.SetVolumeScale(Volume);
    Buffer.SetPan(Pan);
    Buffer.Play(True);
    Result := Buffer;
  finally
    if Control <> nil then
    begin
      Control.Release;
      Control.Free;
    end;
  end;
end;

procedure TSoundControl.SignalStop;
var
  Buffer: TSoundBuffer;
begin
  Lock.Enter;
  try
    Buffer := FirstBuffer;
    while Buffer <> nil do
    begin
      if Buffer.StreamEvents <> nil then
        SetGameEvent(Buffer.StreamEvents[StopSlot]);
      Buffer := Buffer.Next;
    end;
  finally
    Lock.Leave;
  end;
end;

end.
