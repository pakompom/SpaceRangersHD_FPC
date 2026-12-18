unit GameAVI;

{$MODE DELPHI}

interface

uses
  Classes;

type
  // The game's cinematics use one Xvid video stream in a RIFF AVI container.
  // Index chunk offsets, keeping compressed frame data in the file until needed.
  TGameAVI = class
  private
    Input: TFileStream;
    Decoder: Pointer;
    CompressedFrame: array of Byte;
    Frames: array of record
      Offset: Int64;
      Size: Cardinal;
    end;
    FrameUsed, StreamCount, VideoStream: Integer;
    procedure Scan(Last: Int64; InMovie: Boolean; StreamIndex: Integer; Depth: Integer);
    function ReadWord32: Cardinal;
  public
    Width, Height: Integer;
    FramesPerSecond: Double;
    constructor Create(const FileName: UnicodeString);
    destructor Destroy; override;
    procedure DecodeFrame(Index: Integer; Pixels: Pointer; Pitch: Integer);
    property FrameCount: Integer read FrameUsed;
  end;

implementation

uses
  SysUtils,
  GameSystem,
  GameGPU;

const
  MaxFrameSize = $180000;
  BitstreamPadding = 8;

function VideoOpen(Width, Height: Integer): Pointer; cdecl; external GameGpuLibrary name 'sr_video_open';
procedure VideoClose(Decoder: Pointer); cdecl; external GameGpuLibrary name 'sr_video_close';
function VideoDecode(
    Decoder, Data: Pointer;
    Size: Integer;
    Pixels: Pointer;
    Pitch: Integer
): LongBool; cdecl; external GameGpuLibrary name 'sr_video_decode';

function TGameAVI.ReadWord32: Cardinal;
begin
  Input.ReadBuffer(Result, SizeOf(Result));
  Result := LEtoN(Result);
end;

procedure TGameAVI.Scan(Last: Int64; InMovie: Boolean; StreamIndex: Integer; Depth: Integer);
var
  ID, Size, ListType, Kind, Scale, Rate: Cardinal;
  Next, Start: Int64;
  Index: Integer;
begin
  if Depth > 16 then
    raise EReadError.Create('AVI lists nested too deeply');
  while Input.Position + 8 <= Last do
  begin
    ID := ReadWord32;
    Size := ReadWord32;
    Start := Input.Position;
    Next := Start + Size;
    if Next > Last then
      raise EReadError.Create('Truncated AVI chunk');
    if (ID = $5453494C) or (ID = $46464952) then // LIST / RIFF
    begin
      if Size < 4 then
        raise EReadError.Create('Invalid AVI list');
      ListType := ReadWord32;
      Index := StreamIndex;
      if ListType = $6C727473 then // strl
      begin
        Index := StreamCount;
        Inc(StreamCount);
      end;
      Scan(Next, InMovie or (ListType = $69766F6D), Index, Depth + 1);
    end
    else if (ID = $68727473) and (Size >= 56) then // strh
    begin
      Kind := ReadWord32;
      if (Kind = $73646976) and (VideoStream < 0) then // vids
      begin
        VideoStream := StreamIndex;
        Input.Position := Start + 20;
        Scale := ReadWord32;
        Rate := ReadWord32;
        if (Scale = 0) or (Rate = 0) then
          raise EReadError.Create('Invalid AVI frame rate');
        FramesPerSecond := Rate / Scale;
      end;
    end
    else if (ID = $66727473) and (StreamIndex = VideoStream) and (Size >= 40) then // strf
    begin
      ReadWord32; // BITMAPINFOHEADER size
      Width := Integer(ReadWord32);
      Height := Abs(Integer(ReadWord32));
    end
    else if InMovie and ((ID shr 16 = $6364) or (ID shr 16 = $6264)) then // ##dc / ##db
    begin
      Index := (Integer(ID and $FF) - Ord('0')) * 10 + Integer((ID shr 8) and $FF) - Ord('0');
      if Index = VideoStream then
      begin
        if FrameUsed = Length(Frames) then
          SetLength(Frames, FrameUsed + 1024);
        Frames[FrameUsed].Offset := Start;
        Frames[FrameUsed].Size := Size;
        Inc(FrameUsed);
      end;
    end;
    // RIFF chunk payloads are padded to even bytes; the padding is not frame data.
    Input.Position := Next + (Size and 1);
  end;
end;

constructor TGameAVI.Create(const FileName: UnicodeString);
var
  Size: Cardinal;
begin
  inherited Create;
  VideoStream := -1;
  Input := TFileStream.Create(UTF8Encode(NativeGamePath(FileName)), fmOpenRead or fmShareDenyNone);
  if ReadWord32 <> $46464952 then
    raise EReadError.Create('Not an AVI file');
  Size := ReadWord32;
  if ReadWord32 <> $20495641 then
    raise EReadError.Create('Not an AVI file');
  if Int64(Size) + 8 > Input.Size then
    raise EReadError.Create('Truncated AVI file');
  Scan(Int64(Size) + 8, False, -1, 0);
  // Only RIFF AVIX can continue the movie. Some mods leave nonzero padding after the last RIFF.
  while Input.Position + 12 <= Input.Size do
  begin
    if ReadWord32 <> $46464952 then
      Break;
    Size := ReadWord32;
    if ReadWord32 <> $58495641 then
      Break;
    if (Size < 4) or (Input.Position + Size - 4 > Input.Size) then
      raise EReadError.Create('Truncated AVI segment');
    Scan(Input.Position + Size - 4, False, -1, 0);
  end;
  if (VideoStream < 0) or (Width <= 0) or (Height <= 0) or (FrameUsed = 0) then
    raise EReadError.Create('AVI has no usable video stream');
  Decoder := VideoOpen(Width, Height);
  if Decoder = nil then
    raise EReadError.Create('Cannot create Xvid decoder');
  // Keep the original compressed frame limit and allow Xvid's bit reader to look ahead.
  SetLength(CompressedFrame, MaxFrameSize + BitstreamPadding);
end;

destructor TGameAVI.Destroy;
begin
  if Decoder <> nil then
    VideoClose(Decoder);
  Input.Free;
  inherited Destroy;
end;

procedure TGameAVI.DecodeFrame(Index: Integer; Pixels: Pointer; Pitch: Integer);
var
  Size: Cardinal;
begin
  if (Index < 0) or (Index >= FrameUsed) then
    raise EReadError.Create('AVI frame out of range');
  Size := Frames[Index].Size;
  if Size <= 1 then
    Exit;
  if Size > MaxFrameSize then
    raise EReadError.Create('AVI frame exceeds decode buffer');
  Input.Position := Frames[Index].Offset;
  Input.ReadBuffer(CompressedFrame[0], Size);
  FillChar(CompressedFrame[Size], BitstreamPadding, 0);
  if not VideoDecode(Decoder, @CompressedFrame[0], Size, Pixels, Pitch) then
    raise EReadError.Create('AVI decode');
end;

end.
