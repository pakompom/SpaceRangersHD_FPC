unit GR_Native;

{$I GameOptions.inc}

interface

uses
  Types,
  GameGPU;

function InflateBlock(
    Dest: Pointer;
    Expected: Integer;
    Source: Pointer;
    Size: Integer
): Integer; cdecl; external GameGpuLibrary name 'sr_inflate';

// Readers borrow the input buffer and consume their context on success or failure.
// Cancel a read if allocating the destination fails.
type
  TImageReader = type Pointer;

function BeginImageRead(
    Source: Pointer;
    SourceSize: Integer;
    out Width, Height: Integer
): TImageReader; cdecl; external GameGpuLibrary name 'OKGF_ReadStart_Buf';
function BeginIndexedImageRead(
    Source: Pointer;
    SourceSize: Integer;
    out Width, Height, PaletteCount, BytesPerPixel: Integer
): TImageReader; cdecl; external GameGpuLibrary name 'OKGF_ReadStartPal_Buf';
procedure CancelImageRead(Context: TImageReader); cdecl; external GameGpuLibrary name 'okgf_cancel_read';
function ReadImagePixels(
    Context: TImageReader;
    Pixels: Pointer;
    Pitch, BytesPerPixel: Integer
): LongBool; cdecl; external GameGpuLibrary name 'OKGF_Read';
function ReadIndexedImagePixels(
    Context: TImageReader;
    Pixels: Pointer;
    Pitch: Integer;
    Palette: Pointer
): LongBool; cdecl; external GameGpuLibrary name 'OKGF_ReadPal';
function WritePng(
    FileName: PAnsiChar;
    Pixels: Pointer;
    Pitch, Width, Height: Integer
): LongBool; cdecl; external GameGpuLibrary name 'OKGF_Write_PNG_File';
function WriteBmp(
    FileName: PAnsiChar;
    Pixels: Pointer;
    Pitch, Width, Height: Integer
): LongBool; cdecl; external GameGpuLibrary name 'OKGF_Write_BMP_File';

// constref matches the C pointer ABI. Glyph and GI clips include the last
// pixel on each axis, while line and trapezium clips use ordinary TRect bounds.
procedure DrawGlyphMask(
    Dest: Pointer;
    Pitch, X, Y: Integer;
    Source: Pointer;
    Color: Cardinal;
    constref Clip: TRect
); cdecl; external GameGpuLibrary name 'OKGR_MaskBuf_DrawClip_DWORD';
procedure DrawGlyphAlpha(
    Dest: Pointer;
    Pitch, X, Y: Integer;
    Source: Pointer;
    constref Clip: TRect;
    Color: Cardinal
); cdecl; external GameGpuLibrary name 'OKGR_TransBuf_FillAlphaClip_RGBA';

type
  TGiLayer = (giOpaque, giPremultiplied, giAlpha, giIndexed, giIndexedAlpha);

function DecodeGiLayer(
    Dest: Pointer;
    Pitch: Integer;
    Source: Pointer;
    Size, Width, Height, Layer: Integer
): LongBool; cdecl; external GameGpuLibrary name 'decode_gi_layer';
function DrawGiLayer565(
    Dest: Pointer;
    Pitch, X, Y: Integer;
    Source: Pointer;
    Size, Layer: Integer;
    constref Clip: TRect
): LongBool; cdecl; external GameGpuLibrary name 'draw_gi_layer_565';
function ApplyFrameDelta(
    Dest: Pointer;
    Pitch: Integer;
    Source: Pointer;
    Size, Width, Height, Format: Integer
): LongBool; cdecl; external GameGpuLibrary name 'apply_frame_delta';

procedure BlendBgraTo565(
    Dest: Pointer;
    DestPitch, DestX, DestY: Integer;
    Source: Pointer;
    SourcePitch, SourceX, SourceY, Width, Height: Integer
); cdecl; external GameGpuLibrary name 'OKGR_AlphaSimpleBuf_Draw_16';
procedure BlendPixel16(Pixel: Pointer; Color: Word; Alpha: Byte); cdecl; external GameGpuLibrary name 'OKGR_PixelAlpha_16';
procedure PackRgb565(Source, Dest: Pointer; Pitch, Width, Height: Integer); cdecl; external GameGpuLibrary name 'OKGF_ConvertRGBto565';
procedure Expand565ToBgra(
    Source: Pointer;
    SourcePitch: Integer;
    Dest: Pointer;
    DestPitch, Width, Height: Integer
); cdecl; external GameGpuLibrary name 'OKGF_Convert565toBGRA';
function RescaleLanczos(
    Dest: Pointer;
    Width, Height, DestPitch: Integer;
    Source: Pointer;
    SourceWidth, SourceHeight, SourcePitch, BytesPerPixel: Integer
): LongBool; cdecl; external GameGpuLibrary name 'rescale_lanczos';

function ClipLine(var X1, Y1, X2, Y2: Integer; constref Clip: TRect): Integer; cdecl; external GameGpuLibrary name 'OKGR_Line_Clip';
function ClipGradientLine(
    var X1, Y1: Integer;
    var Color1: Cardinal;
    var X2, Y2: Integer;
    var Color2: Cardinal;
    constref Clip: TRect
): Integer; cdecl; external GameGpuLibrary name 'OKGR_LineColor_Clip';
procedure FillTrapezium32(
    Pixels: Pointer;
    Pitch, X1, X2, Y1, X3, X4, Y2: Integer;
    Color: Cardinal;
    constref Clip: TRect
); cdecl; external GameGpuLibrary name 'OKGR_FillTrapezium_DWORD';

function RotatedImageBounds(
    Width, Height, CenterX, CenterY, Angle: Integer;
    out Bounds: TRect
): LongBool; cdecl; external GameGpuLibrary name 'rotated_image_bounds';
function RotateAtmosphereMask(
    Dest: Pointer;
    DestWidth, DestHeight, DestPitch: Integer;
    Source: Pointer;
    Width, Height, Pitch, Angle: Integer
): LongBool; cdecl; external GameGpuLibrary name 'rotate_atmosphere_mask';

function CreatePlanetLight(
    Pixels, Palette: Pointer;
    Width, Height, Pitch: Integer
): Pointer; cdecl; external GameGpuLibrary name 'create_planet_light';
procedure FreePlanetLight(Light: Pointer); cdecl; external GameGpuLibrary name 'free_planet_light';
function RotatePlanetLight(Light: Pointer; Angle: Integer): LongBool; cdecl; external GameGpuLibrary name 'rotate_planet_light';

function BuildPlanetTemplate(
    Source: Pointer;
    Pitch, Diameter, TextureWidth, TextureHeight: Integer;
    out ByteCount: Integer
): Pointer; cdecl; external GameGpuLibrary name 'build_planet_template';
procedure FreePlanetTemplate(Template: Pointer); cdecl; external GameGpuLibrary name 'free_planet_template';
function DrawPlanetLayer(
    Dest: Pointer;
    Width, Height, Pitch: Integer;
    Template, Light, Pixels, Palette, Shades: Pointer;
    MapWidth, MapHeight, MapPitch, PixelSize, MapOffset: Integer;
    Cloud, Classic: LongBool
): LongBool; cdecl; external GameGpuLibrary name 'draw_planet_layer';

function MultiplyByte(A, B: Byte): Byte; inline;

// Source and destination are separate images. Coordinates are in RGB565 pixels.
procedure CopyPixels565(
    Dest: Pointer;
    DestPitch, DestX, DestY: Integer;
    Source: Pointer;
    SourcePitch, SourceX, SourceY, Width, Height: Integer;
    HalfAlpha: Boolean = False
);

implementation

function MultiplyByte(A, B: Byte): Byte;
begin
  Result := (Cardinal(A) * B + 127) div 255;
end;

procedure CopyPixels565(
    Dest: Pointer;
    DestPitch, DestX, DestY: Integer;
    Source: Pointer;
    SourcePitch, SourceX, SourceY, Width, Height: Integer;
    HalfAlpha: Boolean
);
var
  Src, Dst: PWord;
  Row, X: Integer;
begin
  Src := PWord(PByte(Source) + SourcePitch * SourceY) + SourceX;
  Dst := PWord(PByte(Dest) + DestPitch * DestY) + DestX;
  for Row := 1 to Height do
  begin
    // Clear each channel's low bit so the shift cannot spill into its neighbor.
    // Halving before addition preserves the original rounding of both colors.
    if HalfAlpha then
      for X := 0 to Width - 1 do
        Dst[X] := ((Src[X] and $F7DE) shr 1) + ((Dst[X] and $F7DE) shr 1)
    else
      Move(Src^, Dst^, Width * SizeOf(Word));
    Src := PWord(PByte(Src) + SourcePitch);
    Dst := PWord(PByte(Dst) + DestPitch);
  end;
end;

end.
