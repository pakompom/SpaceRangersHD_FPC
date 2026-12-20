unit DirectSound;

{$I GameOptions.inc}

interface

uses
  GameEvents;

const

  WAVE_FORMAT_PCM = 1;
  WAVE_FORMAT_IEEE_FLOAT = 3;

  DS_OK = 0;

  DSERR_INVALIDPARAM = -2147024809;
  DSERR_GENERIC = -2147467259;
  DSERR_BADFORMAT = -2005401500;
  DSERR_UNSUPPORTED = -2147467263;

  DSBPLAY_LOOPING = 1;

  DSBLOCK_ENTIREBUFFER = 2;

  DSBSTATUS_PLAYING = 1;

  DSBVOLUME_MIN = -10000;

  DSBPAN_LEFT = -10000;

  DSBPAN_RIGHT = 10000;

type

  IDirectSoundBuffer = interface;

  TSoundWaveFormat = record
    FormatTag: Word;
    Channels: Word;
    SamplesPerSecond: Cardinal;
    AverageBytesPerSecond: Cardinal;
    BlockAlign: Word;
    BitsPerSample: Word;
    ExtraSize: Word;
  end;

  PDSPositionNotify = ^TDSPositionNotify;

  TDSPositionNotify = record
    Offset: Cardinal;
    EventHandle: TGameEventHandle;
    StopPlayback: Boolean;
  end;

  IDirectSound = interface(IInterface)
    procedure CheckFailure;
    function ConsumeBufferStops: Boolean;
    function CreateSoundBuffer(const Format: TSoundWaveFormat; ByteCount: Cardinal; out Buffer: IDirectSoundBuffer): LongInt; stdcall;
  end;

  IDirectSoundBuffer = interface(IInterface)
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
  end;

  IDirectSoundNotify = interface(IInterface)
    ['{B0210783-89CD-11D0-AF08-00A0C925CD16}']
    function SetNotificationPositions(Count: Cardinal; Positions: PDSPositionNotify): LongInt; stdcall;
  end;

implementation

end.
