unit GI_Planet;

{$I GameOptions.inc}
{$POINTERMATH ON}

interface

uses
  Types,
  Classes,
  EC_CachePalBitmap,
  EC_CachePlanetTempl,
  EC_CacheBitmap,
  GI_MessageLoop,
  GR_DX,
  EC_BlockPar,
  GR_GraphBuf;

type
  TPlanetGI = class(TObjectGI)
  private
    TemplateCache: TCPlanetTemplControlEC;
    // The surface is layer 0. The other three layers are optional clouds.
    Layers: array[0..3] of record
      ImageCache: TCPalBitmapControlEC;
      MapOffset, RenderedOffset: Integer;
    end;
    AtmosphereImageCache, AtmosphereMaskCache: TCBitmapControlEC;
    AtmosphereColor: Cardinal;
    AtmosphereDirty: Boolean;
    Light: Pointer;
    LightAngle: Byte;
    RotatedAngle: Integer;
    MapWidth, MapHeight: Integer;
    TextureCache: TTextureGR;
    LightingChanged, RenderedClassicColors: Boolean;
    procedure LoadLight(const Path: WideString);
    procedure RenderLayer(Index: Integer; Template: TCPlanetTemplEC; Pixels: Pointer; Width, Height, Pitch: Integer);
    procedure RebuildAtmosphere;
  public
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    procedure SetImage(const MaskPath, ImagePath, LightMapPath: WideString; Radius: Integer = 0);
    procedure SetPlanetImage(const ImagePath: WideString; Radius: Integer);
    procedure SetCloudImage(Index: Integer; const Path: WideString);
    procedure SetImageFromTemplate(const TemplateKey, ImagePath: WideString; Radius: Integer);
    procedure SetAtmosphere(const ImagePath, MaskPath: WideString; Color: Cardinal);
    procedure SetSurfaceMapOffset(Value: Integer);
    procedure SetMapOffset(Index, Value: Integer);
    procedure SetLightAngle(Value: Byte);
    procedure RenderSurfaceToBuffer(Buffer: TGraphBufGR);
  end;

implementation

uses
  SysUtils,
  GR_Main,
  GR_Native,
  GR_GraphBufPal,
  GI_Main,
  Globals,
  GlobalsV,
  GameGraphics;

var
  PlanetShades: array[0..63, 0..255] of Byte;

procedure InitPlanetShades;
var
  Level, Component: Integer;
begin
  // All palettes share the same 64 light levels. Integer division matches the
  // original truncation before the classic renderer discarded the low RGB bits.
  for Level := 0 to 63 do
    for Component := 0 to 255 do
      PlanetShades[Level, Component] := (Level * Component) div 63;
end;

constructor TPlanetGI.Create(Owner: TObjectGI);
var
  Index: Integer;
begin
  inherited Create(Owner);
  TemplateCache := TCPlanetTemplControlEC.Create;
  for Index := 0 to High(Layers) do
    Layers[Index].ImageCache := TCPalBitmapControlEC.Create;
  AtmosphereImageCache := TCBitmapControlEC.Create;
  AtmosphereMaskCache := TCBitmapControlEC.Create;
end;

destructor TPlanetGI.Destroy;
var
  Index: Integer;
begin
  TemplateCache.Free;
  for Index := 0 to High(Layers) do
    Layers[Index].ImageCache.Free;
  AtmosphereImageCache.Free;
  AtmosphereMaskCache.Free;
  FreeTextureCache(TextureCache);
  inherited Destroy;
end;

procedure TPlanetGI.Clear;
begin
  FreePlanetLight(Light);
  Light := nil;
  LightAngle := 0;
  inherited Clear;
end;

procedure TPlanetGI.LoadLight(const Path: WideString);
var
  Control: TCPalBitmapControlEC;
  Bitmap: TGraphBufPalGR;
  NewLight: Pointer;
begin
  Control := TCPalBitmapControlEC.Create;
  try
    Control.SetCacheKey(Path);
    Bitmap := AcquireOrCreatePalBitmap(Control).Bitmap;
    try
      NewLight := CreatePlanetLight(Bitmap.Pixels, Bitmap.Palette, Bitmap.Width, Bitmap.Height, Bitmap.PitchBytes);
      if NewLight = nil then
        raise Exception.Create('Failed to build planet light map ' + Path);
      FreePlanetLight(Light);
      Light := NewLight;
      LightAngle := 0;
      RotatedAngle := -1;
      LightingChanged := True;
      AtmosphereDirty := True;
    finally
      Control.Release;
    end;
  finally
    Control.Free;
  end;
end;

procedure TPlanetGI.SetImage(const MaskPath, ImagePath, LightMapPath: WideString; Radius: Integer);
var
  Image: TCPalBitmapEC;
  Diameter: Integer;
begin
  Invalidate;
  Layers[0].ImageCache.SetCacheKey(ImagePath);
  Image := AcquireOrCreatePalBitmap(Layers[0].ImageCache);
  try
    MapWidth := Image.Bitmap.Width;
    MapHeight := Image.Bitmap.Height;
    if (MapWidth < 16) or (MapWidth > 2048) or ((MapWidth and (MapWidth - 1)) <> 0) or (MapWidth div 2 < MapHeight) then
      raise Exception.Create('Invalid planet map dimensions for ' + ImagePath);
    if Radius = 0 then
      Diameter := MapHeight
    else
      Diameter := Radius * 2;
    SetSize(Classes.Point(Diameter + 1, Diameter + 1));
    TemplateCache.SetCacheKey(MaskPath + '?' + IntToStr(MapWidth) + ',' + IntToStr(MapHeight));
  finally
    Layers[0].ImageCache.Release;
  end;
  LoadLight(LightMapPath);
end;

procedure TPlanetGI.SetPlanetImage(const ImagePath: WideString; Radius: Integer);
var
  Suffix: WideString;
begin
  case Radius of
    33: Suffix := '066';
    60, 70, 80, 90, 100: Suffix := IntToStr(Radius * 2);
  else
    // The original template search used its last entry for unlisted radii.
    Suffix := '200';
  end;
  SetImage('Bm.Planet.S.Mask' + Suffix, ImagePath, 'Bm.Planet.S.Light' + Suffix, Radius);
end;

procedure TPlanetGI.SetCloudImage(Index: Integer; const Path: WideString);
var
  Image: TCPalBitmapEC;
begin
  if TextureCache <> nil then
    TextureCache.SetSurface(nil, Index);
  Layers[Index].ImageCache.SetCacheKey(Path);
  Image := AcquireOrCreatePalBitmap(Layers[Index].ImageCache);
  try
    if (MapWidth <> Image.Bitmap.Width) or (MapHeight <> Image.Bitmap.Height) then
      raise Exception.Create('Cloud size incorrect');
  finally
    Layers[Index].ImageCache.Release;
  end;
end;

procedure TPlanetGI.SetImageFromTemplate(const TemplateKey, ImagePath: WideString; Radius: Integer);
begin
  // Orbit updates often leave the satellite in the same size bucket.
  if (Light <> nil) and (TemplateCache.CacheKey = TemplateKey) and (Layers[0].ImageCache.CacheKey = ImagePath) then
    Exit;
  Invalidate;
  Layers[0].ImageCache.SetCacheKey(ImagePath);
  TemplateCache.SetCacheKey(TemplateKey);
  SetSize(Classes.Point(Radius * 2, Radius * 2));
  if Light = nil then
    LoadLight(SatelliteLightMapPath);
  LightingChanged := True;
end;

procedure TPlanetGI.SetAtmosphere(const ImagePath, MaskPath: WideString; Color: Cardinal);
var
  Image: TCBitmapEC;
begin
  AtmosphereColor := Color;
  AtmosphereImageCache.SetCacheKey(ImagePath + '?Gray');
  AtmosphereMaskCache.SetCacheKey(MaskPath + '?Gray');
  Image := AcquireOrCreateBitmap(AtmosphereImageCache);
  try
    SetSize(Classes.Point(Image.Bitmap.Width, Image.Bitmap.Height));
    AtmosphereDirty := True;
  finally
    AtmosphereImageCache.Release;
  end;
end;

procedure TPlanetGI.RebuildAtmosphere;
var
  Image, Mask: TCBitmapEC;
  Texture: IGameImage;
  Locked: TGamePixels;
  Rotated: TBytes;
  Gray, Alpha, Dest: PByte;
  Width, Height, X, Y: Integer;
  Red, Green, Blue, PrecisionMask: Byte;
begin
  Image := AcquireOrCreateBitmap(AtmosphereImageCache);
  Mask := nil;
  try
    Mask := AcquireOrCreateBitmap(AtmosphereMaskCache);
    Width := Image.Bitmap.Width;
    Height := Image.Bitmap.Height;
    SetLength(Rotated, Width * Height);
    if not RotateAtmosphereMask(
        @Rotated[0],
        Width,
        Height,
        Width,
        Mask.Bitmap.GetPixels,
        Mask.Bitmap.Width,
        Mask.Bitmap.Height,
        Mask.Bitmap.PitchBytes,
        LightAngle) then
      raise Exception.Create('Invalid atmosphere mask');
    PrecisionMask := $FF;
    // The old atmosphere palette kept five bits even for green and opacity.
    if ClassicPlanetColors then
      PrecisionMask := $F8;
    Red := AtmosphereColor and PrecisionMask;
    Green := (AtmosphereColor shr 8) and PrecisionMask;
    Blue := (AtmosphereColor shr 16) and PrecisionMask;
    Texture := TextureCache.GetSurface(4);
    if (Texture = nil) or (Texture.Width <> Width) or (Texture.Height <> Height) then
      Texture := GR_CreateTexture(Width, Height, pfARGB8888);
    Texture.Lock(Locked);
    try
      Gray := Image.Bitmap.GetPixels;
      Alpha := @Rotated[0];
      Dest := Locked.Bits;
      for Y := 1 to Height do
      begin
        for X := 0 to Width - 1 do
        begin
          Dest[0] := Blue;
          Dest[1] := Green;
          Dest[2] := Red;
          Dest[3] := MultiplyByte(Alpha[X], Gray[X]) and PrecisionMask;
          Inc(Dest, 4);
        end;
        Inc(Gray, Image.Bitmap.PitchBytes);
        Inc(Alpha, Width);
        Inc(Dest, Locked.Pitch - Width * 4);
      end;
    finally
      Texture.Unlock;
    end;
    TextureCache.SetSurface(Texture, 4);
    AtmosphereDirty := False;
  finally
    AtmosphereImageCache.Release;
    if Mask <> nil then
      AtmosphereMaskCache.Release;
  end;
end;

procedure TPlanetGI.SetSurfaceMapOffset(Value: Integer);
begin
  SetMapOffset(0, Value);
end;

procedure TPlanetGI.SetMapOffset(Index, Value: Integer);
begin
  if Layers[Index].MapOffset <> Value then
  begin
    Layers[Index].MapOffset := Value;
    Invalidate;
  end;
end;

procedure TPlanetGI.SetLightAngle(Value: Byte);
begin
  if LightAngle <> Value then
  begin
    LightAngle := Value;
    LightingChanged := True;
    AtmosphereDirty := True;
    Invalidate;
  end;
end;

procedure TPlanetGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  if (Block.CountParams('Mask') > 0) or (Block.CountParams('Image') > 0) or (Block.CountParams('ImageLight') > 0) then
    SetImage(Block.GetParam('Mask'), Block.GetParam('Image'), Block.GetParam('ImageLight'));
  if Block.CountParams('SmeMap') > 0 then
    SetSurfaceMapOffset(StrToInt(Block.GetParam('SmeMap')));
  if Block.CountParams('AngleLight') > 0 then
    SetLightAngle(StrToInt(Block.GetParam('AngleLight')));
end;

procedure TPlanetGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  SetImage(Block.GetParam('Mask'), Block.GetParam('Image'), Block.GetParam('ImageLight'));
  if Block.CountParams('SmeMap') > 0 then
    SetSurfaceMapOffset(StrToInt(Block.GetParam('SmeMap')));
  if Block.CountParams('AngleLight') > 0 then
    SetLightAngle(StrToInt(Block.GetParam('AngleLight')));
end;

procedure TPlanetGI.RenderLayer(Index: Integer; Template: TCPlanetTemplEC; Pixels: Pointer; Width, Height, Pitch: Integer);
var
  Bitmap: TGraphBufPalGR;
begin
  // Preloads and off-screen changes need no rotation. The first visible layer
  // or preview computes the angle once for all the layers.
  if RotatedAngle <> LightAngle then
  begin
    if (Light = nil) or not RotatePlanetLight(Light, LightAngle) then
      raise Exception.Create('Invalid planet light map');
    RotatedAngle := LightAngle;
  end;
  Bitmap := AcquireOrCreatePalBitmap(Layers[Index].ImageCache).Bitmap;
  try
    if not DrawPlanetLayer(
        Pixels,
        Width,
        Height,
        Pitch,
        Template.TemplateData,
        Light,
        Bitmap.Pixels,
        Bitmap.Palette,
        @PlanetShades,
        Bitmap.Width,
        Bitmap.Height,
        Bitmap.PitchBytes,
        Bitmap.BytesPerPixel,
        Layers[Index].MapOffset,
        Index <> 0,
        ClassicPlanetColors) then
      raise Exception.Create('Invalid planet layer ' + Layers[Index].ImageCache.CacheKey);
  finally
    Layers[Index].ImageCache.Release;
  end;
end;

procedure TPlanetGI.Draw(ClipRect: TRect);
var
  Template: TCPlanetTemplEC;
  W, H, X, Y, Index: Integer;
  Texture: IGameImage;
  Locked: TGamePixels;
begin
  X := HitTestBounds.Left;
  Y := HitTestBounds.Top;
  W := HitTestBounds.Right - X;
  H := HitTestBounds.Bottom - Y;
  if (W <= 0) or (H <= 0) then
    Exit;
  if TextureCache = nil then
    TextureCache := CreateTextureCache;
  if RenderedClassicColors <> ClassicPlanetColors then
  begin
    RenderedClassicColors := ClassicPlanetColors;
    LightingChanged := True;
    AtmosphereDirty := True;
  end;
  Template := nil;
  try
    for Index := 0 to High(Layers) do
    begin
      if Layers[Index].ImageCache.HasEmptyCacheKey then
        Continue;
      Texture := TextureCache.GetSurface(Index);
      if (Texture <> nil) and ((Texture.Width <> W) or (Texture.Height <> H)) then
        Texture := nil;
      if (Texture = nil) or LightingChanged or (Layers[Index].RenderedOffset <> Layers[Index].MapOffset) then
      begin
        if Template = nil then
          Template := AcquireOrCreatePlanetTemplate(TemplateCache);
        if Texture = nil then
          Texture := GR_CreateTexture(W, H, pfARGB8888);
        Texture.Lock(Locked);
        try
          RenderLayer(Index, Template, Locked.Bits, W, H, Locked.Pitch);
        finally
          Texture.Unlock;
        end;
        TextureCache.SetSurface(Texture, Index);
        Layers[Index].RenderedOffset := Layers[Index].MapOffset;
      end;
      DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False);
    end;
    LightingChanged := False;
  finally
    if Template <> nil then
      TemplateCache.Release;
  end;
  if (AtmosphereColor <> 0) and not AtmosphereImageCache.HasEmptyCacheKey then
  begin
    Texture := TextureCache.GetSurface(4);
    if AtmosphereDirty or (Texture = nil) then
    begin
      RebuildAtmosphere;
      Texture := TextureCache.GetSurface(4);
    end;
    DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False);
  end;
end;

procedure TPlanetGI.RenderSurfaceToBuffer(Buffer: TGraphBufGR);
var
  Template: TCPlanetTemplEC;
begin
  Template := AcquireOrCreatePlanetTemplate(TemplateCache);
  try
    Buffer.AllocateRgbaTight(Template.ImageHeight + 4, Template.ImageHeight + 4);
    Buffer.ClearPixels;
    RenderLayer(0, Template, Buffer.GetPixels, Buffer.Width, Buffer.Height, Buffer.PitchBytes);
  finally
    TemplateCache.Release;
  end;
end;

procedure TPlanetGI.QueueImageLoad(PendingLoads: TList);
begin
  TemplateCache.QueueLoadIfMissing(PendingLoads);
  Layers[0].ImageCache.QueueLoadIfMissing(PendingLoads);
end;

initialization

  InitPlanetShades;

end.
