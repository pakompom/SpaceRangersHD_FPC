unit EC_CacheSound;

{$I GameOptions.inc}

interface

uses
  Classes,
  DirectSound,
  EC_Buf,
  EC_Cache;

type

  TCSoundControlEC = class;

  TCSoundEC = class;

  TCSoundControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCSoundEC = class(TCacheDataEC)
    Format: TSoundWaveFormat;
    SampleData: Pointer;
    SampleDataSize: Cardinal;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
  end;

function AcquireCachedSound(Control: TCacheControlEC): TCSoundEC;

implementation

uses
  EC_Mem,
  GR_Main;

const
  RiffId = $46464952; // little-endian 'RIFF'
  WaveId = $45564157; // 'WAVE'
  WaveFormatChunkId = $20746D66; // 'fmt '
  WaveDataChunkId = $61746164; // little-endian 'data'
  WaveChunkHeaderSize = 2 * SizeOf(Cardinal);

procedure TCSoundControlEC.QueueLoadIfMissing(PendingLoads: TList);
var
  Control: TCSoundControlEC;
begin
  if RetainCount > 0 then
    Exit;
  if BoundData <> nil then
    Exit;
  if HasEmptyCacheKey then
    Exit;
  if GlobalCache.FindDataByKeyAndClass(CacheKey, TCSoundEC) = nil then
  begin
    Control := TCSoundControlEC.Create;
    GlobalCache.ResetControl(Control);
    Control.SetCacheKey(CacheKey);
    PendingLoads.Add(Control);
  end;
end;

function TCSoundControlEC.CreateData: TCacheDataEC;
begin
  Result := TCSoundEC.Create;
end;

function AcquireCachedSound(Control: TCacheControlEC): TCSoundEC;
begin
  Result := Control.AcquireDataFromConfig(TCSoundEC) as TCSoundEC;
end;

function TCSoundControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireCachedSound(Self);
end;

constructor TCSoundEC.Create;
begin
  inherited Create;
end;

destructor TCSoundEC.Destroy;
begin
  if SampleData <> nil then
  begin
    FreeEC(SampleData);
    SampleData := nil;
  end;
  inherited Destroy;
end;

procedure TCSoundEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
var
  ChunkId, ChunkSize: Cardinal;
  NextChunk: Integer;
begin
  if SourceBuffer.GetUInt32 <> RiffId then
    RaiseWideMessage('Expected RIFF sound file');
  // Some original Sound.pkg effects include the eight-byte RIFF header in the size.
  // Bound each chunk by the actual resource length.
  SourceBuffer.GetUInt32;
  if SourceBuffer.GetUInt32 <> WaveId then
    RaiseWideMessage('Expected WAVE sound file');

  // Metadata can precede fmt or separate it from data. RIFF pads odd chunks to a word boundary.
  Format := Default(TSoundWaveFormat);
  while SourceBuffer.DataSize - SourceBuffer.Position >= WaveChunkHeaderSize do
  begin
    ChunkId := SourceBuffer.GetUInt32;
    ChunkSize := SourceBuffer.GetUInt32;
    if ChunkSize > Cardinal(SourceBuffer.DataSize - SourceBuffer.Position) then
      RaiseWideMessage('Truncated WAVE chunk');
    NextChunk := SourceBuffer.Position + Integer(ChunkSize);
    case ChunkId of
      WaveFormatChunkId:
        begin
          if ChunkSize < 16 then
            RaiseWideMessage('Truncated WAVE format');
          Format.FormatTag := SourceBuffer.GetWord;
          Format.Channels := SourceBuffer.GetWord;
          Format.SamplesPerSecond := SourceBuffer.GetUInt32;
          Format.AverageBytesPerSecond := SourceBuffer.GetUInt32;
          Format.BlockAlign := SourceBuffer.GetWord;
          Format.BitsPerSample := SourceBuffer.GetWord;
        end;
      WaveDataChunkId:
        begin
          if (Format.FormatTag = 0) or (ChunkSize = 0) then
            RaiseWideMessage('Missing WAVE format or samples');
          if SampleData <> nil then
          begin
            FreeEC(SampleData);
            SampleData := nil;
          end;
          SampleDataSize := ChunkSize;
          SampleData := AllocEC(SampleDataSize);
          SourceBuffer.ReadBytes(SampleData, SampleDataSize);
          Exit;
        end;
    end;
    if NextChunk >= SourceBuffer.DataSize then
      Break;
    SourceBuffer.SetPosition(NextChunk + Integer(ChunkSize and 1));
  end;
  RaiseWideMessage('Missing WAVE data');
end;

end.
