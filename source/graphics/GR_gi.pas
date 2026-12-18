unit GR_gi;

{$I GameOptions.inc}

interface

uses
  EC_Buf,
  EC_Struct,
  GR_GraphBuf,
  Types;

type

  TgiGR = class;

  PointerToTGaiFrameEntry = ^TGaiFrameEntry;

  PointerToTGaiSequenceFrameEntry = ^TGaiSequenceFrameEntry;

  PointerToTGaiSequenceTableHeader = ^TGaiSequenceTableHeader;

  PointerToTgiHeaderGR = ^TgiHeaderGR;

  PointerToTgiPlaneGR = ^TgiPlaneGR;

  PointerToTGaiHeader = ^TGaiHeader;

  TGaiHeader = packed record
    Magic: array[0..3] of AnsiChar;
    Version: Integer;
    Bounds: TRect;
    FrameCount: Integer;
    Flags: Cardinal;
    SequenceTableOffset: Integer;
    SequenceTableSize: Integer;
    Gap28: array[0..7] of Byte;
  end;

  PGaiHeader = PointerToTGaiHeader;

  TGaiFrameEntry = packed record
    DataOffset: Integer;
    DataSize: Integer;
  end;

  PGaiFrameEntry = PointerToTGaiFrameEntry;

  TGaiSequenceTableHeader = packed record
    SequenceCount: Integer;
    Gap4: array[0..3] of Byte;
  end;

  PGaiSequenceTableHeader = PointerToTGaiSequenceTableHeader;

  TGaiSequenceDirectoryEntry = packed record
    SequenceDataOffset: Integer;
    Gap4: array[0..3] of Byte;
  end;

  TGaiSequenceFrameEntry = packed record
    SourceFrameIndex: Integer;
    FrameDelay: Integer;
  end;

  PGaiSequenceFrameEntry = PointerToTGaiSequenceFrameEntry;

  TGaiSequenceDataBlock = packed record
    FrameCount: Integer;
  end;

  TgiHeaderGR = packed record
    Magic: array[0..3] of AnsiChar;
    Version: Integer;
    Bounds: TRect;
    RedMask: Cardinal;
    GreenMask: Cardinal;
    BlueMask: Cardinal;
    AlphaMask: Cardinal;
    Format: Integer;
    PlaneCount: Integer;
    ClipRectCount: Integer;
    ClipRectTableOffset: Integer;
    Gap38: array[0..7] of Byte;
  end;

  PgiHeaderGR = PointerToTgiHeaderGR;

  TgiPlaneGR = packed record
    DataOffset: Integer;
    DataSize: Integer;
    Bounds: TRect;
    Gap18: array[0..7] of Byte;
  end;

  PgiPlaneGR = PointerToTgiPlaneGR;

  TgiGR = class(TObjectEx)
  private
    function GetRawPlane(out PixelBytes: Integer): PgiPlaneGR;
    procedure DrawLayers(Dest: Pointer; Pitch, X, Y: Integer; Clip: PRect);
  public
    Data: Pointer;
    DataSize: Integer;
    UsesExternalData: Boolean;
    Header: PgiHeaderGR;
    constructor Create;
    destructor Destroy; override;
    procedure ClearData;
    function IsEmpty: Boolean;
    procedure LoadFrameBytes(BufferPtr: Pointer; ByteCount: Integer);
    procedure LoadRawGiBytes(BufferPtr: Pointer; ByteCount: Integer);
    procedure TakeRawGiBuffer(SourceBuffer: TBufEC);
    procedure LoadCompressedGiBytes(BufferPtr: Pointer; ByteCount: Integer);
    function GetBoundsRect: TRect;
    function GetContentSize: TPoint;
    function GetTopLeft: TPoint;
    function GetFormat: Integer;
    function GetPlane(PlaneIndex: Integer): PgiPlaneGR;
    procedure DrawTo565(Dest: Pointer; Pitch, X, Y: Integer; const Clip: TRect);
    function HitTest16(X, Y: Integer): Boolean;
    procedure DecodeToGraphBuf(GraphBuf: TGraphBufGR; Keep16BitPixels: Boolean);
    procedure DecodeRawRegion(
        Destination: Pointer;
        PitchBytes: Integer;
        SourceX: Integer;
        SourceY: Integer;
        Width: Integer;
        Height: Integer;
        Keep16BitPixels: Boolean
    );
    procedure DecodeFrame(Canvas: TGraphBufGR; const Origin: TPoint);
    procedure DecodeToPixels(Destination: Pointer; PitchBytes: Integer; Keep16BitPixels: Boolean);
  end;

implementation

uses
  SysUtils,
  Classes,
  EC_Mem,
  EC_Zlib,
  GR_Native,
  GR_Main,
  GlobalsV;

constructor TgiGR.Create;
begin
  inherited Create;
end;

destructor TgiGR.Destroy;
begin
  ClearData;
  inherited Destroy;
end;

procedure TgiGR.ClearData;
begin
  if (Data <> nil) and not UsesExternalData then
    FreeEC(Data);
  Data := nil;
  DataSize := 0;
  UsesExternalData := False;
  Header := nil;
end;

function TgiGR.IsEmpty: Boolean;
begin
  Result := Header = nil;
end;

procedure TgiGR.LoadFrameBytes(BufferPtr: Pointer; ByteCount: Integer);
begin
  if (BufferPtr = nil) or (ByteCount < 2) then
    ClearData
  else if ReadWordEC(BufferPtr) = $4C5A then
    LoadCompressedGiBytes(BufferPtr, ByteCount)
  else if ByteCount >= SizeOf(TgiHeaderGR) then
    LoadRawGiBytes(BufferPtr, ByteCount)
  else
    ClearData;
end;

procedure TgiGR.LoadRawGiBytes(BufferPtr: Pointer; ByteCount: Integer);
begin
  ClearData;
  Data := BufferPtr;
  DataSize := ByteCount;
  UsesExternalData := True;
  Header := Data;
end;

procedure TgiGR.TakeRawGiBuffer(SourceBuffer: TBufEC);
begin
  ClearData;
  DataSize := SourceBuffer.DataSize;
  Data := SourceBuffer.DetachData;
  UsesExternalData := False;
  Header := Data;
end;

procedure TgiGR.LoadCompressedGiBytes(BufferPtr: Pointer; ByteCount: Integer);
begin
  ClearData;
  if ByteCount < 8 then
    Exit;
  DataSize := ExpandZL01(nil, 0, BufferPtr, ByteCount);
  if DataSize < SizeOf(TgiHeaderGR) then
  begin
    DataSize := 0;
    Exit;
  end;
  Data := AllocEC(DataSize);
  DataSize := ExpandZL01(Data, DataSize, BufferPtr, ByteCount);
  if DataSize = 0 then
  begin
    FreeEC(Data);
    Data := nil;
  end
  else
  begin
    Header := Data;
    UsesExternalData := False;
  end;
end;

function TgiGR.GetBoundsRect: TRect;
begin
  Result := Header.Bounds;
end;

function TgiGR.GetContentSize: TPoint;
begin
  Result.X := Header.Bounds.Right - Header.Bounds.Left;
  Result.Y := Header.Bounds.Bottom - Header.Bounds.Top;
end;

function TgiGR.GetTopLeft: TPoint;
begin
  Result.X := Header.Bounds.Left;
  Result.Y := Header.Bounds.Top;
end;

function TgiGR.GetFormat: Integer;
begin
  Result := Header.Format;
end;

function TgiGR.GetPlane(PlaneIndex: Integer): PgiPlaneGR;
begin
  if (PlaneIndex < 0) or (PlaneIndex >= Header.PlaneCount) or (PlaneIndex >= (DataSize - SizeOf(TgiHeaderGR)) div SizeOf(TgiPlaneGR)) then
    raise Exception.Create('Invalid GI plane index');
  Result := AddPointerOffset(Data, SizeOf(TgiHeaderGR) + PlaneIndex * SizeOf(TgiPlaneGR));
  if (Result.DataOffset < 0) or (Result.DataSize < 0) or (Result.DataSize > DataSize - Result.DataOffset) then
    raise Exception.Create('Invalid GI plane size');
end;

// Both destinations use the same order. Format 2 supplies inverse alpha first,
// then premultiplied color and finally the fully opaque pixels.
procedure TgiGR.DrawLayers(Dest: Pointer; Pitch, X, Y: Integer; Clip: PRect);

  procedure DrawPlane(Index: Integer; Layer: TGiLayer);
  var
    Plane: PgiPlaneGR;
    Source: Pointer;
    DX, DY: Integer;
    Size: TPoint;
  begin
    Plane := GetPlane(Index);
    if Plane.DataOffset = 0 then
      Exit;
    Source := AddPointerOffset(Data, Plane.DataOffset);
    DX := Plane.Bounds.Left - Header.Bounds.Left;
    DY := Plane.Bounds.Top - Header.Bounds.Top;
    if Clip <> nil then
    begin
      if not DrawGiLayer565(Dest, Pitch, X + DX, Y + DY, Source, Plane.DataSize, Ord(Layer), Clip^) then
        raise Exception.Create('Invalid GI sprite');
    end
    else
    begin
      Size := GetContentSize;
      if (DX < 0)
          or (DY < 0)
          or (DX >= Size.X)
          or (DY >= Size.Y)
          or not DecodeGiLayer(
              AddPointerOffset(Dest, DY * Pitch + DX * 4),
              Pitch,
              Source,
              Plane.DataSize,
              Size.X - DX,
              Size.Y - DY,
              Ord(Layer)) then
        raise Exception.Create('Invalid GI layer');
    end;
  end;

begin
  case Header.Format of
    1: DrawPlane(0, giOpaque);
    2:
    begin
      DrawPlane(2, giAlpha);
      DrawPlane(1, giPremultiplied);
      DrawPlane(0, giOpaque);
    end;
    3:
    begin
      DrawPlane(0, giIndexed);
      DrawPlane(1, giIndexedAlpha);
    end;
  end;
end;

// A raw plane can omit transparent margins. Its bounds give the stored
// dimensions while the GI header describes the complete image.
function TgiGR.GetRawPlane(out PixelBytes: Integer): PgiPlaneGR;
begin
  Result := GetPlane(0);
  if Header.Format = 4 then
    PixelBytes := 1
  else if Header.AlphaMask = 0 then
    PixelBytes := SizeOf(Word)
  else
    PixelBytes := SizeOf(TColorRGBA);
  if Result.DataOffset = 0 then
    Exit(nil);
  if (Result.Bounds.Width <= 0)
      or (Result.Bounds.Height <= 0)
      or (Result.Bounds.Width > Result.DataSize div PixelBytes div Result.Bounds.Height) then
    raise Exception.Create('Invalid raw GI plane');
end;

// Minimap, visual centering and picking use the original RGB565 pixel values.
// Delta frames need a full BGRA animation canvas and cannot be clipped here.
procedure TgiGR.DrawTo565(Dest: Pointer; Pitch, X, Y: Integer; const Clip: TRect);
var
  Plane: PgiPlaneGR;
  Source: Pointer;
  InclusiveClip, Visible: TRect;
  Width, Height, SX, SY, Row, Column, PixelBytes: Integer;
  Palette: PByte;
  Entry: PColorRGBA;
  Line: PWord;

begin
  if IsEmpty then
    Exit;
  if Header.Format in [0, 4] then
  begin
    Plane := GetRawPlane(PixelBytes);
    if Plane = nil then
      Exit;
    Width := Plane.Bounds.Width;
    Height := Plane.Bounds.Height;
    Inc(X, Plane.Bounds.Left - Header.Bounds.Left);
    Inc(Y, Plane.Bounds.Top - Header.Bounds.Top);
    if not IntersectRects(Visible, Clip, Classes.Rect(X, Y, X + Width, Y + Height)) then
      Exit;
    Source := AddPointerOffset(Data, Plane.DataOffset);
    SX := Visible.Left - X;
    SY := Visible.Top - Y;
    if PixelBytes = 1 then
    begin
      // The on-disk palette remains RGBA, shared with the texture decoder.
      Palette := AddPointerOffset(Data, GetPlane(1).DataOffset);
      for Row := Visible.Top to Visible.Bottom - 1 do
      begin
        Line := AddPointerOffset(Dest, Row * Pitch);
        for Column := Visible.Left to Visible.Right - 1 do
        begin
          Entry := AddPointerOffset(Palette, PByte(Source)[(Row - Y) * Width + Column - X] * SizeOf(TColorRGBA));
          Line[Column] := CurrentPixelFormat.PackRgbBytes(Entry.R, Entry.G, Entry.B);
        end;
      end;
    end
    else if PixelBytes = 2 then
      CopyPixels565(
          Dest,
          Pitch,
          Visible.Left,
          Visible.Top,
          Source,
          Width * PixelBytes,
          SX,
          SY,
          Visible.Right - Visible.Left,
          Visible.Bottom - Visible.Top
      )
    else
      BlendBgraTo565(
          Dest,
          Pitch,
          Visible.Left,
          Visible.Top,
          Source,
          Width * PixelBytes,
          SX,
          SY,
          Visible.Right - Visible.Left,
          Visible.Bottom - Visible.Top
      );
    Exit;
  end;
  InclusiveClip := Classes.Rect(Clip.Left, Clip.Top, Clip.Right - 1, Clip.Bottom - 1);
  DrawLayers(Dest, Pitch, X, Y, @InclusiveClip);
end;

function TgiGR.HitTest16(X, Y: Integer): Boolean;
var
  Pixel: Word;
begin
  if (X < 0) or (Y < 0) or (X >= GetContentSize.X) or (Y >= GetContentSize.Y) then
    Exit(False);
  // GI picking tests the color drawn over black. Opaque black and faint
  // edges that round to zero in RGB565 let the click pass through.
  Pixel := 0;
  DrawTo565(@Pixel, SizeOf(Pixel), -X, -Y, Classes.Rect(0, 0, 1, 1));
  Result := Pixel <> 0;
end;

procedure TgiGR.DecodeToGraphBuf(GraphBuf: TGraphBufGR; Keep16BitPixels: Boolean);
var
  Size: TPoint;
begin
  Size := GetContentSize;
  case Header.Format of
    0..4:
    begin
      GraphBuf.AllocateRgbaTight(Size.X, Size.Y);
      if Header.Format in [1..3] then
        GraphBuf.ClearPixels;
    end;
    // Delta formats update the previous frame in place.
    5, 6:
      if (GraphBuf = nil) or (Size.X > GraphBuf.Width) or (Size.Y > GraphBuf.Height) then
        Exit;
  else
    Exit;
  end;
  DecodeToPixels(GraphBuf.GetPixels, GraphBuf.PitchBytes, Keep16BitPixels);
end;

procedure TgiGR.DecodeRawRegion(Destination: Pointer; PitchBytes, SourceX, SourceY, Width, Height: Integer; Keep16BitPixels: Boolean);
var
  Plane: PgiPlaneGR;
  Y, SourcePitch, PixelBytes, DestBytes: Integer;
  Size: TPoint;
  Source: PByte;
  Region, Visible: TRect;
begin
  Plane := GetRawPlane(PixelBytes);
  if Plane = nil then
    Exit;
  Size := GetContentSize;
  if (Width <= 0)
      or (Height <= 0)
      or (SourceX < 0)
      or (SourceY < 0)
      or (Size.X < Width)
      or (Size.Y < Height)
      or (SourceX > Size.X - Width)
      or (SourceY > Size.Y - Height) then
    raise Exception.Create('Invalid raw GI region');
  SourcePitch := Plane.Bounds.Width * PixelBytes;
  if not Types.EqualRect(Plane.Bounds, Header.Bounds) then
  begin
    // Tiles and layout crops use image coordinates. Clear only this region
    // of the destination, then place the overlapping pixels at their offset.
    DestBytes := SizeOf(TColorRGBA);
    if Keep16BitPixels and (PixelBytes = 2) then
      DestBytes := PixelBytes;
    for Y := 0 to Height - 1 do
      FillChar((PByte(Destination) + Y * PitchBytes)^, Width * DestBytes, 0);
    Region := Classes.Rect(SourceX, SourceY, SourceX + Width, SourceY + Height);
    Types.OffsetRect(Region, Header.Bounds.Left, Header.Bounds.Top);
    if not IntersectRects(Visible, Region, Plane.Bounds) then
      Exit;
    Destination := AddPointerOffset(Destination, (Visible.Top - Region.Top) * PitchBytes + (Visible.Left - Region.Left) * DestBytes);
    SourceX := Visible.Left - Plane.Bounds.Left;
    SourceY := Visible.Top - Plane.Bounds.Top;
    Width := Visible.Width;
    Height := Visible.Height;
  end;
  Source := AddPointerOffset(Data, Plane.DataOffset + SourceY * SourcePitch + SourceX * PixelBytes);
  if PixelBytes = 1 then
    ExpandPaletteToBgra(Destination, PitchBytes, Width, Height, Source, SourcePitch, AddPointerOffset(Data, GetPlane(1).DataOffset))
  else if (PixelBytes = 2) and not Keep16BitPixels then
    Expand565ToBgra(Source, SourcePitch, Destination, PitchBytes, Width, Height)
  else
    for Y := 0 to Height - 1 do
      Move((Source + Y * SourcePitch)^, (PByte(Destination) + Y * PitchBytes)^, Width * PixelBytes);
end;

procedure TgiGR.DecodeFrame(Canvas: TGraphBufGR; const Origin: TPoint);
var
  X, Y: Integer;
  Size: TPoint;
begin
  if IsEmpty then
    Exit;
  X := Header.Bounds.Left - Origin.X;
  Y := Header.Bounds.Top - Origin.Y;
  Size := GetContentSize;
  if (X < 0) or (Y < 0) or (Size.X <= 0) or (Size.Y <= 0) or (X > Canvas.Width - Size.X) or (Y > Canvas.Height - Size.Y) then
    Exit;
  DecodeToPixels(AddPointerOffset(Canvas.GetPixels, Y * Canvas.PitchBytes + X * 4), Canvas.PitchBytes, False);
end;

procedure TgiGR.DecodeToPixels(Destination: Pointer; PitchBytes: Integer; Keep16BitPixels: Boolean);
var
  Plane: PgiPlaneGR;
  Size: TPoint;
begin
  // A delta frame can occupy only part of the destination canvas.
  Size := GetContentSize;
  if Header.Format in [0, 4] then
    DecodeRawRegion(Destination, PitchBytes, 0, 0, Size.X, Size.Y, Keep16BitPixels)
  else if Header.Format in [1..3] then
    DrawLayers(Destination, PitchBytes, 0, 0, nil)
  else if Header.Format in [5, 6] then
  begin
    Plane := GetPlane(0);
    if not ApplyFrameDelta(
        Destination,
        PitchBytes,
        AddPointerOffset(Data, Plane.DataOffset),
        Plane.DataSize,
        Size.X,
        Size.Y,
        Header.Format) then
      raise Exception.Create('Invalid GI frame delta');
  end;
end;

end.
