unit GameAudio;

{$MODE DELPHI}
{$POINTERMATH ON}

interface

uses
  DirectSound;

function CreateGameSound: IDirectSound;
procedure CheckGameSoundFailure(const Sound: IDirectSound);

implementation

uses
  Classes,
  SysUtils,
  Math,
  SDL2,
  GameDiagnostics,
  GameSDLDiagnostics,
  GameEvents,
  EC_Thread;

const
  MixerFrames = 1024;

type
  TGameSound = class;
  TGameAudioMixer = class;
  TGameSoundBuffer = class(TInterfacedObject, IDirectSoundBuffer, IDirectSoundNotify)
  private
    Owner: TGameSound;
    OwnerReference: IDirectSound;
    Data: array of Byte;
    Wave: TSoundWaveFormat;
    Playing, Looping: Boolean;
    Cursor: Double;
    VolumeDb, PanDb: Integer;
    LeftGain, RightGain: Single;
    Notifications: array of TDSPositionNotify;
    procedure UpdateGains;
    procedure MarkStopped;
    function Sample(Frame, Channel: Integer): Single;
    procedure NotifyRange(FirstByte, AfterByte: Cardinal);
    procedure Mix(Output: PSingle; Frames: Integer);
  public
    constructor Create(AOwner: TGameSound; const Format: TSoundWaveFormat; ByteCount: Cardinal);
    destructor Destroy; override;
    function GetCurrentPosition(PlayCursor: PCardinal; WriteCursor: PCardinal): LongInt; stdcall;
    function GetStatus(out Status: Cardinal): LongInt; stdcall;
    function Lock(
        Offset: Cardinal;
        Bytes: Cardinal;
        Audio1: PPointer;
        Bytes1: PCardinal;
        Audio2: PPointer;
        Bytes2: PCardinal;
        Flags: Cardinal
    ): LongInt; stdcall;
    function Play(Reserved1: Cardinal; Reserved2: Cardinal; Flags: Cardinal): LongInt; stdcall;
    function SetCurrentPosition(Position: Cardinal): LongInt; stdcall;
    function SetVolume(Volume: Integer): LongInt; stdcall;
    function SetPan(Pan: Integer): LongInt; stdcall;
    function Stop: LongInt; stdcall;
    function Unlock(Audio1: Pointer; Bytes1: Cardinal; Audio2: Pointer; Bytes2: Cardinal): LongInt; stdcall;
    function SetNotificationPositions(Count: Cardinal; Positions: PDSPositionNotify): LongInt; stdcall;
  end;
  TGameSound = class(TInterfacedObject, IDirectSound)
    Device: Cardinal;
    Buffers: TFPList;
    MixerLock: TRTLCriticalSection;
    MixerLockReady: Boolean;
    Mixer: TGameAudioMixer;
    BufferStopped: Boolean;
    procedure CheckFailure;
    function ConsumeBufferStops: Boolean;
    procedure Lock;
    procedure Unlock;
    procedure Mix(Samples: PSingle; Frames: Integer);
    constructor Create;
    destructor Destroy; override;
    function CreateSoundBuffer(const Format: TSoundWaveFormat; ByteCount: Cardinal; out Buffer: IDirectSoundBuffer): LongInt; stdcall;
  end;

  TGameAudioMixer = class(TThreadEC)
    Owner: TGameSound;
    constructor Create(AOwner: TGameSound);
    procedure Execute; override;
  end;

procedure TGameSound.Mix(Samples: PSingle; Frames: Integer);
var
  Index: Integer;
begin
  FillChar(Samples^, Frames * 2 * SizeOf(Single), 0);
  // Buffer edits, destruction and mixing share the same critical section.
  for Index := 0 to Buffers.Count - 1 do
    TGameSoundBuffer(Buffers[Index]).Mix(Samples, Frames);
  for Index := 0 to Frames * 2 - 1 do
    Samples[Index] := EnsureRange(Samples[Index], -1.0, 1.0);
end;

constructor TGameAudioMixer.Create(AOwner: TGameSound);
begin
  inherited Create('audio-mixer');
  Owner := AOwner;
end;

procedure TGameAudioMixer.Execute;
var
  PCM: array[0..MixerFrames * 2 - 1] of Single;
begin
  while not IsStopRequested do
  begin
    if SDL_GetQueuedAudioSize(Owner.Device) > SizeOf(PCM) then
    begin
      Sleep(2);
      Continue;
    end;
    Owner.Lock;
    try
      Owner.Mix(@PCM[0], MixerFrames);
    finally
      Owner.Unlock;
    end;
    // SDL owns the queued copy. Never wait for its audio thread while holding
    // the game mixer lock or invoking notification handlers.
    CheckGameSDL(SDL_QueueAudio(Owner.Device, @PCM[0], SizeOf(PCM)), 'SDL_QueueAudio');
  end;
end;

procedure TGameSound.CheckFailure;
begin
  if Mixer <> nil then
    Mixer.CheckFailure;
end;

procedure CheckGameSoundFailure(const Sound: IDirectSound);
begin
  if Sound <> nil then
    Sound.CheckFailure;
end;

procedure TGameSound.Lock;
begin
  EnterCriticalSection(MixerLock);
end;

procedure TGameSound.Unlock;
begin
  LeaveCriticalSection(MixerLock);
end;

function TGameSound.ConsumeBufferStops: Boolean;
begin
  // Take all stops from one mixer block together. A stop during the
  // caller's cleanup pass stays pending for its next pass.
  Lock;
  try
    Result := BufferStopped;
    BufferStopped := False;
  finally
    Unlock;
  end;
end;

constructor TGameSound.Create;
var
  Desired: TSDL_AudioSpec;
begin
  inherited Create;
  InitCriticalSection(MixerLock);
  MixerLockReady := True;
  Buffers := TFPList.Create;
  InstallGameSDLDiagnostics;
  CheckGameSDL(SDL_InitSubSystem(SDL_INIT_AUDIO), 'SDL_InitSubSystem(audio)');
  Desired := Default(TSDL_AudioSpec);
  Desired.Frequency := 44100;
  Desired.Format := AUDIO_F32SYS;
  Desired.Channels := 2;
  Desired.Samples := MixerFrames;
  // A nil callback selects SDL's queue. Keep at most two mixer blocks queued
  // (about 46 ms at 44.1 kHz), using the same path on every platform.
  Device := SDL_OpenAudioDevice(nil, 0, @Desired, nil, 0);
  if Device = 0 then
    RaiseGameSDLError('SDL_OpenAudioDevice(default, 44100 Hz, stereo, float32)');
  Mixer := TGameAudioMixer.Create(Self);
  Mixer.Start;
  SDL_PauseAudioDevice(Device, 0);
  LogGameMessage(gllInfo, 'audio', 'SDL output: stereo float32 at ' + IntToStr(Desired.Frequency) + ' Hz');
end;

destructor TGameSound.Destroy;
begin
  // Join before closing the SDL device, even after a reported mixer failure.
  FreeAndNil(Mixer);
  if Device <> 0 then
    SDL_CloseAudioDevice(Device);
  if MixerLockReady then
    DoneCriticalSection(MixerLock);
  Buffers.Free;
  SDL_QuitSubSystem(SDL_INIT_AUDIO);
  inherited Destroy;
end;

constructor TGameSoundBuffer.Create(AOwner: TGameSound; const Format: TSoundWaveFormat; ByteCount: Cardinal);
begin
  inherited Create;
  Owner := AOwner;
  OwnerReference := AOwner;
  Wave := Format;
  SetLength(Data, ByteCount);
  if Wave.BitsPerSample = 8 then
    if Length(Data) > 0 then
      FillChar(Data[0], Length(Data), $80);
  UpdateGains;
  Owner.Lock;
  try
    Owner.Buffers.Add(Self);
  finally
    Owner.Unlock;
  end;
end;

destructor TGameSoundBuffer.Destroy;
begin
  Owner.Lock;
  try
    Owner.Buffers.Remove(Self);
  finally
    Owner.Unlock;
  end;
  inherited Destroy;
end;

procedure TGameSoundBuffer.UpdateGains;
var
  Gain: Single;
begin
  if VolumeDb <= -10000 then
    Gain := 0
  else
    Gain := Power(10, VolumeDb / 2000);
  LeftGain := Gain;
  RightGain := Gain;
  if PanDb > 0 then
    LeftGain := Gain * Power(10, -PanDb / 2000)
  else if PanDb < 0 then
    RightGain := Gain * Power(10, PanDb / 2000);
end;

function TGameSoundBuffer.Sample(Frame, Channel: Integer): Single;
var
  Offset: Integer;
  Value16: SmallInt;
  Value24: Integer;
  FloatBits: Cardinal;
begin
  if Wave.Channels = 1 then
    Channel := 0;
  Offset := Frame * Wave.BlockAlign + Channel * (Wave.BitsPerSample div 8);
  case Wave.BitsPerSample of
    8:
      Result := (Integer(Data[Offset]) - 128) / 128;
    16:
      begin
        Move(Data[Offset], Value16, SizeOf(Value16));
        Result := LEtoN(Value16) / 32768;
      end;
    24:
      begin
        Value24 := Integer(Data[Offset]) or (Integer(Data[Offset + 1]) shl 8) or (Integer(Data[Offset + 2]) shl 16);
        if (Value24 and $800000) <> 0 then
          Dec(Value24, $1000000);
        Result := Value24 / 8388608;
      end;
    32:
      begin
        Move(Data[Offset], FloatBits, SizeOf(FloatBits));
        FloatBits := LEtoN(FloatBits);
        // Keep non-finite samples out of the shared mix.
        if (FloatBits and $7F800000) = $7F800000 then
          Exit(0);
        Move(FloatBits, Result, SizeOf(Result));
      end;
  else
    Result := 0;
  end;
end;

procedure TGameSoundBuffer.MarkStopped;
begin
  // Called with the mixer locked. Releasing a finished buffer calls
  // Stop again and must not request another cleanup pass.
  if Playing then
  begin
    Playing := False;
    Owner.BufferStopped := True;
  end;
end;

procedure TGameSoundBuffer.NotifyRange(FirstByte, AfterByte: Cardinal);
var
  Notice: Integer;
begin
  for Notice := 0 to High(Notifications) do
    if (Notifications[Notice].Offset >= FirstByte) and (Notifications[Notice].Offset < AfterByte) then
    begin
      // Stop here, before another sample can wrap into stale ring data.
      // The decoder thread may not run until after this mixer block.
      if Notifications[Notice].StopPlayback then
      begin
        MarkStopped;
        Cursor := 0;
      end;
      SetGameEvent(Notifications[Notice].EventHandle);
    end;
end;

procedure TGameSoundBuffer.Mix(Output: PSingle; Frames: Integer);
var
  Index, FrameCount, Frame, NextFrame, Channel, LastFrame: Integer;
  OldByte, NewByte: Cardinal;
  Fraction, Step, Value: Double;
  Wrapped: Boolean;
begin
  if not Playing then
    Exit;
  FrameCount := Length(Data) div Wave.BlockAlign;
  if FrameCount = 0 then
    Exit;
  // During the final drain only the end marker remains. Resampling must
  // never interpolate the last valid frame with data beyond the marker.
  LastFrame := -1;
  if (Length(Notifications) = 1) and Notifications[0].StopPlayback then
    LastFrame := Notifications[0].Offset div Wave.BlockAlign;
  Step := Wave.SamplesPerSecond / 44100;
  for Index := 0 to Frames - 1 do
  begin
    Frame := Trunc(Cursor);
    NextFrame := Frame + 1;
    if Frame = LastFrame then
      NextFrame := Frame
    else if NextFrame >= FrameCount then
      if Looping then
        NextFrame := 0
      else
        NextFrame := Frame;
    Fraction := Cursor - Frame;
    for Channel := 0 to 1 do
    begin
      Value := Sample(Frame, Channel) * (1 - Fraction) + Sample(NextFrame, Channel) * Fraction;
      if Channel = 0 then
        Value := Value * LeftGain
      else
        Value := Value * RightGain;
      Output[Index * 2 + Channel] := Output[Index * 2 + Channel] + Value;
    end;
    OldByte := Frame * Wave.BlockAlign;
    Cursor := Cursor + Step;
    Wrapped := Cursor >= FrameCount;
    NewByte := Min(Trunc(Cursor), FrameCount) * Wave.BlockAlign;
    if Length(Notifications) <> 0 then
    begin
      NotifyRange(OldByte, NewByte);
      if not Playing then
        Break;
    end;
    if Wrapped then
    begin
      if not Looping then
      begin
        MarkStopped;
        Cursor := 0;
        Break;
      end;
      while Cursor >= FrameCount do
        Cursor := Cursor - FrameCount;
      NewByte := Trunc(Cursor) * Wave.BlockAlign;
      NotifyRange(0, NewByte);
      if not Playing then
        Break;
    end;
  end;
end;

function TGameSoundBuffer.GetCurrentPosition(PlayCursor: PCardinal; WriteCursor: PCardinal): LongInt;
var
  Position: Cardinal;
begin
  Owner.Lock;
  try
    Position := Trunc(Cursor) * Wave.BlockAlign;
    if PlayCursor <> nil then
      PlayCursor^ := Position;
    // The mixer consumes PCM while holding this lock. Lock/Unlock exclude
    // mixing during refill; the SDL queue holds already mixed samples.
    if WriteCursor <> nil then
      WriteCursor^ := Position;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.GetStatus(out Status: Cardinal): LongInt;
begin
  Owner.Lock;
  try
    Status := Ord(Playing) * DSBSTATUS_PLAYING;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.Lock(
    Offset, Bytes: Cardinal;
    Audio1: PPointer;
    Bytes1: PCardinal;
    Audio2: PPointer;
    Bytes2: PCardinal;
    Flags: Cardinal
): LongInt;
var
  First: Cardinal;
begin
  if Flags and DSBLOCK_ENTIREBUFFER <> 0 then
  begin
    Offset := 0;
    Bytes := Length(Data);
  end;
  if (Length(Data) = 0) or (Offset >= Cardinal(Length(Data))) or (Bytes > Cardinal(Length(Data))) or (Audio1 = nil) or (Bytes1 = nil) then
    Exit(DSERR_INVALIDPARAM);
  First := Min(Bytes, Cardinal(Length(Data)) - Offset);
  if (First <> Bytes) and ((Audio2 = nil) or (Bytes2 = nil)) then
    Exit(DSERR_INVALIDPARAM);
  Owner.Lock;
  Audio1^ := @Data[Offset];
  Bytes1^ := First;
  if Audio2 <> nil then
    if First < Bytes then
      Audio2^ := @Data[0]
    else
      Audio2^ := nil;
  if Bytes2 <> nil then
    Bytes2^ := Bytes - First;
  Result := DS_OK;
end;
function TGameSoundBuffer.Unlock(Audio1: Pointer; Bytes1: Cardinal; Audio2: Pointer; Bytes2: Cardinal): LongInt;
begin
  Owner.Unlock;
  Result := DS_OK;
end;
function TGameSoundBuffer.Play(Reserved1, Reserved2, Flags: Cardinal): LongInt;
begin
  Owner.Lock;
  try
    Looping := Flags and DSBPLAY_LOOPING <> 0;
    Playing := True;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.SetCurrentPosition(Position: Cardinal): LongInt;
begin
  if (Wave.BlockAlign = 0) or (Position >= Cardinal(Length(Data))) then
    Exit(DSERR_INVALIDPARAM);
  Owner.Lock;
  try
    Cursor := Position div Wave.BlockAlign;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.SetVolume(Volume: Integer): LongInt;
begin
  Owner.Lock;
  try
    VolumeDb := EnsureRange(Volume, -10000, 0);
    UpdateGains;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.SetPan(Pan: Integer): LongInt;
begin
  Owner.Lock;
  try
    PanDb := EnsureRange(Pan, -10000, 10000);
    UpdateGains;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.Stop: LongInt;
begin
  Owner.Lock;
  try
    MarkStopped;
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;
function TGameSoundBuffer.SetNotificationPositions(Count: Cardinal; Positions: PDSPositionNotify): LongInt;
begin
  if (Count <> 0) and (Positions = nil) then
    Exit(DSERR_INVALIDPARAM);
  Owner.Lock;
  try
    SetLength(Notifications, Count);
    if Count <> 0 then
      Move(Positions^, Notifications[0], Count * SizeOf(TDSPositionNotify));
  finally
    Owner.Unlock;
  end;
  Result := DS_OK;
end;

function TGameSound.CreateSoundBuffer(
    const Format: TSoundWaveFormat;
    ByteCount: Cardinal;
    out Buffer: IDirectSoundBuffer
): LongInt;
begin
  Buffer := nil;
  if not (((Format.FormatTag = WAVE_FORMAT_PCM) and (Format.BitsPerSample in [8, 16, 24]))
      or ((Format.FormatTag = WAVE_FORMAT_IEEE_FLOAT) and (Format.BitsPerSample = 32))) then
    Exit(DSERR_BADFORMAT);
  if not (Format.Channels in [1, 2])
      or (Format.SamplesPerSecond = 0)
      or (Format.BlockAlign <> Format.Channels * (Format.BitsPerSample div 8)) then
    Exit(DSERR_BADFORMAT);
  Buffer := TGameSoundBuffer.Create(Self, Format, ByteCount);
  Result := DS_OK;
end;

function CreateGameSound: IDirectSound;
begin
  Result := TGameSound.Create;
end;

end.
