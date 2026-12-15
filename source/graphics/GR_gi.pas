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
    procedure LoadRawGiFromBuffer(SourceBuffer: TBufEC);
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
    procedure CreateFromGraphBuf(GraphBuf: TGraphBufGR; StorageMode: Integer);
    procedure CreateFormat2FromGraphBuf(GraphBuf: TGraphBufGR; TopLeft: TPoint);
  end;

implementation

uses
  GameDiagnostics,
  Classes,
  EC_Mem,
  EC_OKGF,
  GR_Main,
  GlobalsV,
  EC_Str;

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

procedure TgiGR.LoadRawGiFromBuffer(SourceBuffer: TBufEC);
begin
  ClearData;
  DataSize := SourceBuffer.DataSize;
  Data := AllocEC(DataSize);
  System.Move(SourceBuffer.Data^, Data^, DataSize);
  UsesExternalData := False;
  Header := Data;
end;

procedure TgiGR.LoadCompressedGiBytes(BufferPtr: Pointer; ByteCount: Integer);
begin
  ClearData;
  if ByteCount < 8 then
    Exit;
  DataSize := OKGF_ZLib_UnCompress(nil, 0, BufferPtr, ByteCount);
  if DataSize = 0 then
    Exit;
  Data := AllocEC(DataSize);
  DataSize := OKGF_ZLib_UnCompress(Data, DataSize, BufferPtr, ByteCount);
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
  Result := Pointer(PlaneIndex * SizeOf(TgiPlaneGR) + SizeOf(TgiHeaderGR) + PAnsiChar(Data));
end;

// Minimap, visual centering and picking use the original RGB565 pixel values.
// Delta frames need a full BGRA animation canvas and cannot be clipped here.
procedure TgiGR.DrawTo565(Dest: Pointer; Pitch, X, Y: Integer; const Clip: TRect);
type
  TPlaneDecoder = procedure(Dest: Pointer; Pitch, X, Y: Integer; Source: Pointer; const Clip: TRect);
var
  Plane: PgiPlaneGR;
  Source: Pointer;
  InclusiveClip, Visible: TRect;
  Width, Height, SX, SY, Row, Column: Integer;
  Palette: PByte;
  Entry: PColorRGBA;
  Line: PWord;

  procedure DrawPlane(Index: Integer; Decode: TPlaneDecoder);
  var
    Layer: PgiPlaneGR;
  begin
    Layer := GetPlane(Index);
    if Layer.DataOffset <> 0 then
      Decode(
          Dest, Pitch, X + Layer.Bounds.Left - Header.Bounds.Left, Y + Layer.Bounds.Top - Header.Bounds.Top,
          AddPointerOffset(Data, Layer.DataOffset), InclusiveClip
      );
  end;

begin
  if IsEmpty then
    Exit;
  Width := GetContentSize.X;
  Height := GetContentSize.Y;
  if Header.Format in [0, 4] then
  begin
    Plane := GetPlane(0);
    if Plane.DataOffset = 0 then
      Exit;
    Inc(X, Plane.Bounds.Left - Header.Bounds.Left);
    Inc(Y, Plane.Bounds.Top - Header.Bounds.Top);
    if not IntersectRects(Visible, Clip, Classes.Rect(X, Y, X + Width, Y + Height)) then
      Exit;
    Source := AddPointerOffset(Data, Plane.DataOffset);
    SX := Visible.Left - X;
    SY := Visible.Top - Y;
    if Header.Format = 4 then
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
    else if Header.AlphaMask = 0 then
      Ex_OKGR_Copy_XY_XY_WORD(Dest, Pitch, Visible.Left, Visible.Top, Source, Width * 2, SX, SY,
          Visible.Right - Visible.Left, Visible.Bottom - Visible.Top)
    else
      Ex_OKGR_AlphaSimpleBuf_Draw_16(Dest, Pitch, Visible.Left, Visible.Top, Source, Width * 4, SX, SY,
          Visible.Right - Visible.Left, Visible.Bottom - Visible.Top);
    Exit;
  end;
  InclusiveClip := Classes.Rect(Clip.Left, Clip.Top, Clip.Right - 1, Clip.Bottom - 1);
  case Header.Format of
    1: DrawPlane(0, Ex_OKGR_TransBuf_DrawClip_WORD);
    2:
    begin
      DrawPlane(2, Ex_OKGR_AlphaBuf_DrawClip_16);
      DrawPlane(1, Ex_OKGR_TransAlphaBuf_DrawClip_WORD);
      DrawPlane(0, Ex_OKGR_TransBuf_DrawClip_WORD);
    end;
    3:
    begin
      DrawPlane(0, Ex_OKGR_AlphaIndexed_CopyDrawClip_WORD);
      DrawPlane(1, Ex_OKGR_AlphaIndexed_AlphaDrawClip_16);
    end;
  end;
end;

function TgiGR.HitTest16(X, Y: Integer): Boolean;
var
  Pixel: Word;
begin
  if (X < 0) or (Y < 0) or (X >= GetContentSize.X) or (Y >= GetContentSize.Y) then
    Exit(False);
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
  Y, SourcePitch: Integer;
begin
  if Header.Format = 0 then
  begin
    Plane := GetPlane(0);
    if Plane.DataOffset <> 0 then
    begin
      if Header.AlphaMask = 0 then
      begin
        SourcePitch := (Header.Bounds.Right - Header.Bounds.Left) * SizeOf(Word);
        if Keep16BitPixels then
          for Y := 0 to Height - 1 do
            System.Move(
                AddPointerOffset(Data, (SourceY + Y) * SourcePitch + SourceX * SizeOf(Word) + Plane.DataOffset)^,
                AddPointerOffset(Destination, PitchBytes * Y)^,
                Width * SizeOf(Word)
            )
        else
          Ex_OKGF_Convert565toBGRA(
              AddPointerOffset(Data, SourceY * SourcePitch + SourceX * SizeOf(Word) + Plane.DataOffset),
              SourcePitch,
              Destination,
              PitchBytes,
              Width,
              Height
          );
      end
      else
      begin
        SourcePitch := (Header.Bounds.Right - Header.Bounds.Left) * SizeOf(TColorRGBA);
        for Y := 0 to Height - 1 do
          System.Move(
              AddPointerOffset(Data, (Y + SourceY) * SourcePitch + SourceX * SizeOf(TColorRGBA) + Plane.DataOffset)^,
              AddPointerOffset(Destination, PitchBytes * Y)^,
              Width * SizeOf(TColorRGBA)
          );
      end;
    end;
  end
  else
    LogGameMessage(gllWarning, 'renderer', 'Unsupported GI image format=' + IntToWideString(Header.Format));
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
  if (X < 0) or (Y < 0) or (Size.X <= 0) or (Size.Y <= 0)
      or (X > Canvas.Width - Size.X) or (Y > Canvas.Height - Size.Y) then
    Exit;
  DecodeToPixels(AddPointerOffset(Canvas.GetPixels, Y * Canvas.PitchBytes + X * 4), Canvas.PitchBytes, False);
end;

procedure TgiGR.DecodeToPixels(Destination: Pointer; PitchBytes: Integer; Keep16BitPixels: Boolean);
var
  Plane, PalettePlane: PgiPlaneGR;
  Size: TPoint;
begin
  // A delta frame can occupy only part of the destination canvas.
  Size := GetContentSize;
  if Header.Format = 0 then
    DecodeRawRegion(Destination, PitchBytes, 0, 0, Size.X, Size.Y, Keep16BitPixels)
  else if Header.Format = 1 then
  begin
    Plane := GetPlane(0);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_TransBuf_Draw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
  end
  else if Header.Format = 2 then
  begin
    Plane := GetPlane(2);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_AlphaBuf_Draw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
    Plane := GetPlane(1);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_TransAlphaBuf_Draw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
    Plane := GetPlane(0);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_TransBuf_Draw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
  end
  else if Header.Format = 3 then
  begin
    Plane := GetPlane(0);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_AlphaIndexed_Draw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
    Plane := GetPlane(1);
    if Plane.DataOffset <> 0 then
      Ex_OKGR_AlphaIndexed_AlphaDraw_RGBA(
          AddPointerOffset(
              Destination,
              (Plane.Bounds.Left - Header.Bounds.Left) * SizeOf(TColorRGBA) + (Plane.Bounds.Top - Header.Bounds.Top) * PitchBytes
          ),
          PitchBytes,
          AddPointerOffset(Data, Plane.DataOffset)
      );
  end
  else if Header.Format = 4 then
  begin
    Plane := GetPlane(0);
    PalettePlane := GetPlane(1);
    ExpandPaletteToBgra(
        Destination,
        PitchBytes,
        Size.X,
        Size.Y,
        AddPointerOffset(Data, Plane.DataOffset),
        Size.X,
        AddPointerOffset(Data, PalettePlane.DataOffset)
    );
  end
  else if Header.Format = 5 then
  begin
    Plane := GetPlane(0);
    Ex_OKGR_F5_DrawRGBA(Destination, PitchBytes, AddPointerOffset(Data, Plane.DataOffset));
  end
  else if Header.Format = 6 then
  begin
    Plane := GetPlane(0);
    Ex_OKGR_F6_DrawRGBA(Destination, PitchBytes, AddPointerOffset(Data, Plane.DataOffset));
  end;
end;

procedure TgiGR.CreateFromGraphBuf(GraphBuf: TGraphBufGR; StorageMode: Integer);
var
  Plane: PgiPlaneGR;
  ByteCount: Cardinal;
  Source: PColorBGRA;
  Dest: PWord;
  X, Y: Integer;
begin
  ClearData;
  ByteCount := GraphBuf.Width * GraphBuf.Height;
  if StorageMode = 0 then
    ByteCount := ByteCount * SizeOf(TColorRGBA)
  else
    ByteCount := ByteCount * SizeOf(Word);
  DataSize := ByteCount + (SizeOf(TgiHeaderGR) + SizeOf(TgiPlaneGR));
  Data := AllocEC(DataSize);
  Header := Data;
  FillChar(Header^, SizeOf(TgiHeaderGR), 0);
  Header.Magic[0] := 'g';
  Header.Magic[1] := 'i';
  Header.Version := 1;
  Header.Bounds := Classes.Rect(0, 0, GraphBuf.Width, GraphBuf.Height);
  Header.PlaneCount := 1;
  Plane := GetPlane(0);
  Plane.DataOffset := SizeOf(TgiHeaderGR) + SizeOf(TgiPlaneGR);
  Plane.DataSize := ByteCount;
  Plane.Bounds := Header.Bounds;
  case StorageMode of
    0:
    begin
      Header.RedMask := $FF0000;
      Header.GreenMask := $FF00;
      Header.BlueMask := $FF;
      Header.AlphaMask := $FF000000;
      GraphBuf.LockTexture(True);
      for Y := 0 to GraphBuf.Height - 1 do
        Move(
            AddPointerOffset(GraphBuf.Pixels, Y * GraphBuf.PitchBytes)^,
            AddPointerOffset(Data, Plane.DataOffset + Y * GraphBuf.Width * SizeOf(TColorRGBA))^,
            GraphBuf.Width * SizeOf(TColorRGBA)
        );
    end;
    1:
    begin
      Header.RedMask := $F800;
      Header.GreenMask := $7E0;
      Header.BlueMask := $1F;
      // Pack BGRA directly without swapping channels in the source twice.
      GraphBuf.LockTexture(True);
      Dest := AddPointerOffset(Data, Plane.DataOffset);
      for Y := 0 to GraphBuf.Height - 1 do
      begin
        Source := AddPointerOffset(GraphBuf.Pixels, Y * GraphBuf.PitchBytes);
        for X := 0 to GraphBuf.Width - 1 do
        begin
          Dest^ := ((Source.R and $F8) shl 8) or ((Source.G and $FC) shl 3) or (Source.B shr 3);
          Inc(Source);
          Inc(Dest);
        end;
      end;
    end;
  end;
end;

procedure TgiGR.CreateFormat2FromGraphBuf(GraphBuf: TGraphBufGR; TopLeft: TPoint);
var
  Plane: PgiPlaneGR;
  ByteCount, Offset: Integer;
begin
  ClearData;
  ByteCount := Ex_OKGR_TransBuf_BuildFromRGBA_16(GraphBuf.GetPixels, GraphBuf.PitchBytes, GraphBuf.Width, GraphBuf.Height, nil);
  Inc(ByteCount, Ex_OKGR_TransAlphaBuf_BuildFromRGBA_16(GraphBuf.GetPixels, GraphBuf.PitchBytes, GraphBuf.Width, GraphBuf.Height, nil));
  Inc(ByteCount, Ex_OKGR_AlphaBuf_BuildFromRGBA(GraphBuf.GetPixels, GraphBuf.PitchBytes, GraphBuf.Width, GraphBuf.Height, nil));
  Offset := SizeOf(TgiHeaderGR) + 3 * SizeOf(TgiPlaneGR);
  DataSize := Offset + ByteCount;
  Data := AllocEC(DataSize);
  Header := Data;
  FillChar(Header^, SizeOf(TgiHeaderGR), 0);
  Header.Magic[0] := 'g';
  Header.Magic[1] := 'i';
  Header.Version := 1;
  Header.Bounds := Classes.Rect(TopLeft.X, TopLeft.Y, TopLeft.X + GraphBuf.Width, TopLeft.Y + GraphBuf.Height);
  Header.Format := 2;
  Header.PlaneCount := 3;
  Header.RedMask := $F800;
  Header.GreenMask := $7E0;
  Header.BlueMask := $1F;
  Plane := GetPlane(0);
  Plane.DataOffset := Offset;
  Plane.DataSize :=
      Ex_OKGR_TransBuf_BuildFromRGBA_16(
          GraphBuf.GetPixels,
          GraphBuf.PitchBytes,
          GraphBuf.Width,
          GraphBuf.Height,
          AddPointerOffset(Data, Offset)
      );
  Plane.Bounds := Header.Bounds;
  Inc(Offset, Plane.DataSize);
  Plane := GetPlane(1);
  Plane.DataOffset := Offset;
  Plane.DataSize :=
      Ex_OKGR_TransAlphaBuf_BuildFromRGBA_16(
          GraphBuf.GetPixels,
          GraphBuf.PitchBytes,
          GraphBuf.Width,
          GraphBuf.Height,
          AddPointerOffset(Data, Offset)
      );
  Plane.Bounds := Header.Bounds;
  Inc(Offset, Plane.DataSize);
  Plane := GetPlane(2);
  Plane.DataOffset := Offset;
  Plane.DataSize :=
      Ex_OKGR_AlphaBuf_BuildFromRGBA(
          GraphBuf.GetPixels,
          GraphBuf.PitchBytes,
          GraphBuf.Width,
          GraphBuf.Height,
          AddPointerOffset(Data, Offset)
      );
  Plane.Bounds := Header.Bounds;
end;

end.
