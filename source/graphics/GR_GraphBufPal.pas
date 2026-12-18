unit GR_GraphBufPal;

{$I GameOptions.inc}

interface

uses
  EC_Buf,
  EC_Struct,
  GR_GraphBuf;

type

  TGraphBufPalGR = class;

  TGraphBufPalGR = class(TObjectEx)
    Width: Integer;
    Height: Integer;
    PitchBytes: Integer;
    BytesPerPixel: Integer;
    Pixels: Pointer;
    PaletteCount: Integer;
    Palette: PColorRGBA;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure AllocateTight(AWidth: Integer; AHeight: Integer; APaletteCount: Integer);
    procedure AllocateBuffer(AWidth: Integer; AHeight: Integer; APaletteCount: Integer; APitchBytes: Integer);
    function GetPaletteColor(Index: Integer): TColorRGBA;
    procedure SetPalette(Source: PColorRGBA; Count: Integer);
    function GetPixelIndex(X: Integer; Y: Integer): Byte;
    procedure LoadImage(Buffer: TBufEC);
    procedure ClearPixels;
    procedure FillPixels(Value: Byte);
  end;

implementation

uses
  EC_Mem,
  GR_Native,
  SysUtils,
  Types;

constructor TGraphBufPalGR.Create;
begin
  inherited Create;
end;

destructor TGraphBufPalGR.Destroy;
begin
  Clear;
  inherited Destroy;
end;

procedure TGraphBufPalGR.Clear;
begin
  if Pixels <> nil then
  begin
    FreeEC(Pixels);
    Pixels := nil;
  end;
  Width := 0;
  Height := 0;
  PitchBytes := 0;
  if Palette <> nil then
  begin
    FreeEC(Palette);
    Palette := nil;
  end;
  PaletteCount := 0;
end;

procedure TGraphBufPalGR.AllocateTight(AWidth, AHeight, APaletteCount: Integer);
begin
  Clear;
  Width := AWidth;
  Height := AHeight;
  PitchBytes := AWidth;
  PaletteCount := APaletteCount;
  Pixels := AllocEC(PitchBytes * Height);
  Palette := AllocEC(APaletteCount * SizeOf(Palette^));
end;

procedure TGraphBufPalGR.AllocateBuffer(AWidth, AHeight, APaletteCount, APitchBytes: Integer);
begin
  Clear;
  Width := AWidth;
  Height := AHeight;
  PitchBytes := APitchBytes;
  if PitchBytes and 3 <> 0 then
    PitchBytes := PitchBytes + 4 - (PitchBytes and 3);
  PaletteCount := APaletteCount;
  Pixels := AllocEC(PitchBytes * Height);
  Palette := AllocEC(APaletteCount * SizeOf(Palette^));
  if (PitchBytes and 3 <> 0) or (PtrUInt(Pixels) and 3 <> 0) then
    raise Exception.Create('TGraphBufPalGR.CreateN');
end;

function TGraphBufPalGR.GetPaletteColor(Index: Integer): TColorRGBA;
begin
  Result := PColorRGBA(AddPointerOffset(Palette, Index * SizeOf(TColorRGBA)))^;
end;

procedure TGraphBufPalGR.SetPalette(Source: PColorRGBA; Count: Integer);
begin
  if PaletteCount <> Count then
  begin
    PaletteCount := Count;
    Palette := ReAllocREC(Palette, PaletteCount * SizeOf(Palette^));
  end;
  System.Move(Pointer(Source)^, Pointer(Palette)^, Count * SizeOf(Source^));
end;

function TGraphBufPalGR.GetPixelIndex(X, Y: Integer): Byte;
var
  Data: PByteArray;
begin
  Data := Pixels;
  Result := Data^[Y * PitchBytes + X];
end;

procedure TGraphBufPalGR.LoadImage(Buffer: TBufEC);
var
  Context: TImageReader;
begin
  Clear;
  Context := BeginIndexedImageRead(Buffer.Data, Buffer.DataSize, Width, Height, PaletteCount, BytesPerPixel);
  if Context = nil then
    raise Exception.Create('Invalid indexed image header');
  try
    if (Width <= 0)
        or (Height <= 0)
        or (BytesPerPixel < 1)
        or (BytesPerPixel > 2)
        or (Width > (High(Integer) div Height - 3) div BytesPerPixel) then
      raise Exception.Create('Invalid indexed image dimensions');
    AllocateBuffer(Width, Height, PaletteCount, Width * BytesPerPixel);
  except
    CancelImageRead(Context);
    raise;
  end;
  if not ReadIndexedImagePixels(Context, Pixels, PitchBytes, Palette) then
    raise Exception.Create('Could not decode indexed image');
end;

procedure TGraphBufPalGR.ClearPixels;
begin
  FillChar(Pixels^, PitchBytes * Height, 0);
end;

procedure TGraphBufPalGR.FillPixels(Value: Byte);
begin
  System.FillChar(Pointer(Pixels)^, PitchBytes * Height, Value);
end;

end.
