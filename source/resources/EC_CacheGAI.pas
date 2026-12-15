unit EC_CacheGAI;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_Buf,
  EC_Cache,
  GR_DX,
  GR_gi,
  Types,
  GameGraphics;

type

  TCGaiControlEC = class;

  TCGaiEC = class;

  TCGaiControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCGaiEC = class(TCacheDataEC)
    RawGaiData: Pointer;
    Header: PGaiHeader;
    DecodedFrameGi: TgiGR;
    SequenceTableData: PGaiSequenceTableHeader;
    FrameSurfaceCache: TTextureGR;
    CachedFrameOrigins: array of TPoint;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
    function GetFrameCount: Integer;
    function HasPlaybackFlags: Boolean;
    function GetBoundsRect: TRect;
    function GetCanvasSize: TPoint;
    function GetOrCreateFrameSurface(FrameIndex: Integer): IGameImage;
    procedure DrawFrame(Index, X, Y: Integer; const Clip: TRect);
    procedure DrawSequenceFrame(FrameInSequence, X, Y: Integer; const Clip: TRect);
    function GetFrameOrigin(FrameIndex: Integer): TPoint;
    function LoadFrameGi(FrameIndex: Integer): TgiGR;
    function GetSequenceCount: Integer;
    function GetSequenceFrameCount(SequenceIndex: Integer): Integer;
    procedure FillSequenceFrameIndexTable(SequenceIndex: Integer; DestTable: Pointer; EntryStride: Integer);
    procedure FillSequenceFrameDelayTable(SequenceIndex: Integer; DestTable: Pointer; EntryStride: Integer);
    function GetSequenceFrameIndex(SequenceIndex: Integer; FrameInSequence: Integer): Integer;
    function GetSequenceFrameDelay(SequenceIndex: Integer; FrameInSequence: Integer): Integer;
    procedure ApplyAB2BackgroundFixup(SourceBuffer: TBufEC; const ResourceKey: WideString);
  end;

function AcquireCachedGai(Control: TCacheControlEC): TCGaiEC;

implementation

uses
  GameDiagnostics,
  GlobalsV,
  EC_CacheGI,
  EC_Mem,
  EC_Str,
  EC_Struct,
  GR_Main,
  GR_GraphBuf;

// Native directory indexing adds the two header dwords separately.
function ReadGaiSequenceOffset(const Table: PGaiSequenceTableHeader; const Index: Integer): Cardinal; inline;
begin
  Result := ReadDWordEC(AddPointerOffset(Table, Index * SizeOf(TGaiSequenceDirectoryEntry) + 4 + 4));
end;

procedure TCGaiControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCGaiEC);
end;

function TCGaiControlEC.CreateData: TCacheDataEC;
begin
  Result := TCGaiEC.Create;
end;

function AcquireCachedGai(Control: TCacheControlEC): TCGaiEC;
begin
  Result := Control.AcquireDataFromConfig(TCGaiEC) as TCGaiEC;
end;

function TCGaiControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireCachedGai(Self);
end;

constructor TCGaiEC.Create;
begin
  inherited Create;
  DecodedFrameGi := TgiGR.Create;
  FrameSurfaceCache := nil;
end;

destructor TCGaiEC.Destroy;
begin
  if RawGaiData <> nil then
  begin
    FreeEC(RawGaiData);
    RawGaiData := nil;
  end;
  DecodedFrameGi.Free;
  if FrameSurfaceCache <> nil then
  begin
    FreeTextureCache(FrameSurfaceCache);
    FrameSurfaceCache := nil;
    SetLength(CachedFrameOrigins, 0);
  end;
  inherited Destroy;
end;

function TCGaiEC.GetFrameCount: Integer;
begin
  Result := Header.FrameCount;
end;

function TCGaiEC.HasPlaybackFlags: Boolean;
begin
  Result := Header.Flags <> 0;
end;

function TCGaiEC.GetBoundsRect: TRect;
begin
  Result := Header.Bounds;
end;

function TCGaiEC.GetCanvasSize: TPoint;
begin
  Result := SubtractPoints(Header.Bounds.BottomRight, Header.Bounds.TopLeft);
end;

function TCGaiEC.GetOrCreateFrameSurface(FrameIndex: Integer): IGameImage;
var
  FrameSize: TPoint;
  Frame: TgiGR;
begin
  if FrameSurfaceCache = nil then
    FrameSurfaceCache := CreateTextureCache;
  Result := FrameSurfaceCache.GetSurface(FrameIndex);
  if Result <> nil then
    Exit;
  Frame := LoadFrameGi(FrameIndex);
  if Frame = nil then
    Exit;
  FrameSize := Frame.GetContentSize;
  Result := CreateGiTexture(Frame, 0, 0, FrameSize.X, FrameSize.Y);
  CachedFrameOrigins[FrameIndex] := SubtractPoints(Frame.GetTopLeft, Header.Bounds.TopLeft);
  FrameSurfaceCache.SetSurface(Result, FrameIndex);
end;

procedure TCGaiEC.DrawSequenceFrame(FrameInSequence, X, Y: Integer; const Clip: TRect);
begin
  DrawFrame(GetSequenceFrameIndex(0, FrameInSequence), X - Header.Bounds.Left, Y - Header.Bounds.Top, Clip);
end;

procedure TCGaiEC.DrawFrame(Index, X, Y: Integer; const Clip: TRect);
var
  Texture: IGameImage;
  Origin: TPoint;
begin
  // Loading a GI just for its bounds can decompress it on every draw.
  Texture := GetOrCreateFrameSurface(Index);
  if Texture = nil then
    Exit;
  Origin := CachedFrameOrigins[Index];
  Inc(X, Origin.X + Header.Bounds.Left);
  Inc(Y, Origin.Y + Header.Bounds.Top);
  if (X < Clip.Right) and (Y < Clip.Bottom) and (X + Texture.Width > Clip.Left) and (Y + Texture.Height > Clip.Top) then
    DrawTexture(Texture, X, Y, 255, RgbWhite, @Clip, False);
end;

function TCGaiEC.GetFrameOrigin(FrameIndex: Integer): TPoint;
begin
  Result := CachedFrameOrigins[FrameIndex];
end;

function TCGaiEC.LoadFrameGi(FrameIndex: Integer): TgiGR;
var
  Offset: Integer;
begin
  Result := nil;
  if (FrameIndex < 0) or (Header.FrameCount <= FrameIndex) then
    Exit;
  Offset := ReadDWordEC(AddPointerOffset(RawGaiData, FrameIndex * SizeOf(TGaiFrameEntry) + SizeOf(TGaiHeader)));
  if Offset = 0 then
    Exit;
  DecodedFrameGi.LoadFrameBytes(
      AddPointerOffset(RawGaiData, Offset),
      ReadDWordEC(AddPointerOffset(RawGaiData, FrameIndex * SizeOf(TGaiFrameEntry) + SizeOf(TGaiHeader) + SizeOf(Integer)))
  );
  if not DecodedFrameGi.IsEmpty then
    Result := DecodedFrameGi;
end;

function TCGaiEC.GetSequenceCount: Integer;
begin
  if SequenceTableData = nil then
    Result := 0
  else
    Result := ReadDWordEC(@SequenceTableData.SequenceCount);
end;

function TCGaiEC.GetSequenceFrameCount(SequenceIndex: Integer): Integer;
begin
  Result := ReadDWordEC(AddPointerOffset(SequenceTableData, ReadGaiSequenceOffset(SequenceTableData, SequenceIndex)));
end;

procedure TCGaiEC.FillSequenceFrameIndexTable(SequenceIndex: Integer; DestTable: Pointer; EntryStride: Integer);
var
  Source: Pointer;
  Index, Count: Integer;
begin
  Source := AddPointerOffset(SequenceTableData, ReadGaiSequenceOffset(SequenceTableData, SequenceIndex));
  Count := ReadDWordEC(Source);
  Source := AddPointerOffset(Source, SizeOf(TGaiSequenceDataBlock));
  for Index := 0 to Count - 1 do
  begin
    WriteIntegerEC(DestTable, ReadDWordEC(Source));
    DestTable := AddPointerOffset(DestTable, EntryStride);
    Source := AddPointerOffset(Source, SizeOf(TGaiSequenceFrameEntry));
  end;
end;

procedure TCGaiEC.FillSequenceFrameDelayTable(SequenceIndex: Integer; DestTable: Pointer; EntryStride: Integer);
var
  Source: Pointer;
  Index, Count: Integer;
begin
  Source := AddPointerOffset(SequenceTableData, ReadGaiSequenceOffset(SequenceTableData, SequenceIndex));
  Count := ReadDWordEC(Source);
  Source := AddPointerOffset(Source, SizeOf(TGaiSequenceDataBlock) + SizeOf(Integer));
  for Index := 0 to Count - 1 do
  begin
    WriteIntegerEC(DestTable, ReadDWordEC(Source));
    DestTable := AddPointerOffset(DestTable, EntryStride);
    Source := AddPointerOffset(Source, SizeOf(TGaiSequenceFrameEntry));
  end;
end;

function TCGaiEC.GetSequenceFrameIndex(SequenceIndex, FrameInSequence: Integer): Integer;
begin
  Result :=
      ReadDWordEC(
          AddPointerOffset(
              SequenceTableData,
              ReadGaiSequenceOffset(SequenceTableData, SequenceIndex)
                  + (FrameInSequence * SizeOf(TGaiSequenceFrameEntry) + SizeOf(TGaiSequenceDataBlock))
          )
      );
end;

function TCGaiEC.GetSequenceFrameDelay(SequenceIndex, FrameInSequence: Integer): Integer;
begin
  Result :=
      ReadDWordEC(
          AddPointerOffset(
              SequenceTableData,
              ReadGaiSequenceOffset(SequenceTableData, SequenceIndex)
                  + (FrameInSequence * SizeOf(TGaiSequenceFrameEntry) + SizeOf(TGaiSequenceDataBlock) + SizeOf(Integer))
          )
      );
end;

procedure TCGaiEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
begin
  ApplyAB2BackgroundFixup(SourceBuffer, CacheKey);
  try
    RawGaiData := AllocEC(SourceBuffer.DataSize);
    System.Move(SourceBuffer.Data^, RawGaiData^, SourceBuffer.DataSize);
    ResidentBytes := SourceBuffer.DataSize;
  except
    LogCurrentGameException('resources', 'loading GAI image ' + CacheKey + '; using an empty image', gllWarning);
    RawGaiData := nil;
    ResidentBytes := 0;
  end;
  Header := RawGaiData;
  if (SourceBuffer.DataSize < SizeOf(TGaiHeader)) or (RawGaiData = nil) then
  begin
    LogGameMessage(gllWarning, 'resources', 'GAI image ' + CacheKey + ' has no usable header; using an empty image');
    Header := AllocClearEC(SizeOf(TGaiHeader));
  end;
  if Header.SequenceTableOffset <> 0 then
    SequenceTableData := AddPointerOffset(RawGaiData, Header.SequenceTableOffset);
  SetLength(CachedFrameOrigins, Header.FrameCount);
end;

procedure TCGaiEC.ApplyAB2BackgroundFixup(SourceBuffer: TBufEC; const ResourceKey: WideString);
var
  Image: TgiGR;
  GraphBuf: TGraphBufGR;
  ByteCount, Offset: Integer;
  OldHeader: TGaiHeader;
  LayoutSize: TPoint;

  procedure LogGaiRescaleDone;
  begin
    LogGameMessage(gllDebug, 'resources', 'Rescaled GAI image ' + ResourceKey);
  end;

begin
  if FindTextOffsetW(ResourceKey, 'Bm.FormAB2.2bg') = 0 then
  begin
    System.Move(SourceBuffer.Data^, Pointer(@OldHeader)^, SizeOf(TGaiHeader));
    if OldHeader.FrameCount <> 1 then
      Exit;
    Offset := ReadDWordEC(AddPointerOffset(SourceBuffer.Data, SizeOf(TGaiHeader)));
    ByteCount := ReadDWordEC(AddPointerOffset(SourceBuffer.Data, SizeOf(TGaiHeader) + 4));
    if (Offset = 0) or (ByteCount = 0) then
      Exit;
    Image := TgiGR.Create;
    GraphBuf := nil;
    try
      Image.LoadFrameBytes(AddPointerOffset(SourceBuffer.Data, Offset), ByteCount);
      if Image.IsEmpty then
        Exit;
      GraphBuf := TGraphBufGR.Create(False);
      Image.DecodeToGraphBuf(GraphBuf, False);
      LayoutSize := GetNormalGameLayoutSize;
      GraphBuf.RescaleRgbaLinear(LayoutSize.X, LayoutSize.Y, True, 1, 1);
      Image.CreateFromGraphBuf(GraphBuf, 1);
      OldHeader.Bounds.Right := LayoutSize.X;
      OldHeader.Bounds.Bottom := LayoutSize.Y;
      SourceBuffer.Clear;
      SourceBuffer.AddBytes(@OldHeader, SizeOf(TGaiHeader));
      SourceBuffer.AddDWord(SizeOf(TGaiHeader) + SizeOf(TGaiFrameEntry));
      SourceBuffer.AddDWord(Image.DataSize);
      SourceBuffer.AddBytes(Image.Data, Image.DataSize);
    finally
      GraphBuf.Free;
      Image.Free;
    end;
    LogGaiRescaleDone;
  end;
end;

end.
