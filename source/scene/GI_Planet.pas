unit GI_Planet;

{$I GameOptions.inc}
{$POINTERMATH ON}

interface

uses
  Types,
  Classes,
  EC_CachePalBitmap,
  EC_CacheRotateBuf,
  EC_CachePlanetTempl,
  EC_CacheLightPal,
  EC_CacheBitmap,
  GI_MessageLoop,
  GR_DX,
  GR_GraphBufPal,
  EC_BlockPar,
  GR_GraphBuf;

type

  TPlanetGI = class;

  TPlanetGI = class(TObjectGI)
    TemplateCache: TCPlanetTemplControlEC;
    SurfaceImageCache: TCPalBitmapControlEC;
    SurfacePaletteCache: TCLightPalControlEC;
    Cloud1ImageCache: TCPalBitmapControlEC;
    Cloud1PaletteCache: TCLightPalControlEC;
    Cloud2ImageCache: TCPalBitmapControlEC;
    Cloud2PaletteCache: TCLightPalControlEC;
    Cloud3ImageCache: TCPalBitmapControlEC;
    Cloud3PaletteCache: TCLightPalControlEC;
    LightRotationCache: TCRotateBufControlEC;
    AtmosphereRotationCache: TCRotateBufControlEC;
    AtmosphereBuffer: TGraphBufPalGR;
    AtmosphereImageCache: TCBitmapControlEC;
    AtmosphereMaskCache: TCBitmapControlEC;
    AtmosphereColor: Cardinal;
    AtmosphereDirty: Boolean;
    AtmospherePaletteDirty: Boolean;
    MapWidthMask: Integer;
    SurfaceMapOffset: Integer;
    Cloud1MapOffset: Integer;
    Cloud2MapOffset: Integer;
    Cloud3MapOffset: Integer;
    RenderedMapOffsets: array[0..3] of Integer;
    SourceLightBuffer: Pointer;
    RotatedLightBuffer: Pointer;
    LightAngle: Byte;
    MapWidth: Integer;
    MapHeight: Integer;
    TextureCache: TTextureGR;
    LightingChanged: Boolean;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetImage(const MaskPath: WideString; const ImagePath: WideString; const LightMapPath: WideString);
    procedure SetCloud1Image(const Path: WideString);
    procedure SetCloud2Image(const Path: WideString);
    procedure SetCloud3Image(const Path: WideString);
    procedure SetImageWithRadius(const MaskPath: WideString; const ImagePath: WideString; const LightMapPath: WideString; Radius: Integer);
    procedure SetImageFromTemplate(const TemplateKey: WideString; const ImagePath: WideString; Radius: Integer);
    procedure SetAtmosphere(ImagePath: WideString; MaskPath: WideString; Color: Cardinal);
    procedure BuildAtmospherePalette;
    procedure RebuildAtmosphereImage;
    procedure SetSurfaceMapOffset(Value: Integer);
    procedure SetCloud1MapOffset(Value: Integer);
    procedure SetCloud2MapOffset(Value: Integer);
    procedure SetCloud3MapOffset(Value: Integer);
    procedure SetLightAngle(Value: Byte);
    procedure RenderSurfaceToBuffer(Buffer: TGraphBufGR);
  end;

implementation

uses
  GameDiagnostics,
  SysUtils,
  EC_Cache,
  EC_Mem,
  GR_Main,
  GI_Main,
  GlobalsV,
  GameGraphics;

constructor TPlanetGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  TemplateCache := TCPlanetTemplControlEC.Create;
  GlobalCache.ResetControl(TemplateCache);
  SurfaceImageCache := TCPalBitmapControlEC.Create;
  GlobalCache.ResetControl(SurfaceImageCache);
  SurfacePaletteCache := TCLightPalControlEC.Create;
  GlobalCache.ResetControl(SurfacePaletteCache);
  Cloud1ImageCache := TCPalBitmapControlEC.Create;
  GlobalCache.ResetControl(Cloud1ImageCache);
  Cloud1PaletteCache := TCLightPalControlEC.Create;
  GlobalCache.ResetControl(Cloud1PaletteCache);
  Cloud2ImageCache := TCPalBitmapControlEC.Create;
  GlobalCache.ResetControl(Cloud2ImageCache);
  Cloud2PaletteCache := TCLightPalControlEC.Create;
  GlobalCache.ResetControl(Cloud2PaletteCache);
  Cloud3ImageCache := TCPalBitmapControlEC.Create;
  GlobalCache.ResetControl(Cloud3ImageCache);
  Cloud3PaletteCache := TCLightPalControlEC.Create;
  GlobalCache.ResetControl(Cloud3PaletteCache);
  LightRotationCache := TCRotateBufControlEC.Create;
  GlobalCache.ResetControl(LightRotationCache);
  AtmosphereRotationCache := TCRotateBufControlEC.Create;
  GlobalCache.ResetControl(AtmosphereRotationCache);
  AtmosphereBuffer := TGraphBufPalGR.Create;
  AtmosphereImageCache := TCBitmapControlEC.Create;
  GlobalCache.ResetControl(AtmosphereImageCache);
  AtmosphereMaskCache := TCBitmapControlEC.Create;
  GlobalCache.ResetControl(AtmosphereMaskCache);
end;

destructor TPlanetGI.Destroy;
begin
  TemplateCache.Free;
  TemplateCache := nil;
  SurfacePaletteCache.Free;
  SurfacePaletteCache := nil;
  SurfaceImageCache.Free;
  SurfaceImageCache := nil;
  Cloud1PaletteCache.Free;
  Cloud1PaletteCache := nil;
  Cloud1ImageCache.Free;
  Cloud1ImageCache := nil;
  Cloud2PaletteCache.Free;
  Cloud2PaletteCache := nil;
  Cloud2ImageCache.Free;
  Cloud2ImageCache := nil;
  Cloud3PaletteCache.Free;
  Cloud3PaletteCache := nil;
  Cloud3ImageCache.Free;
  Cloud3ImageCache := nil;
  LightRotationCache.Free;
  LightRotationCache := nil;
  AtmosphereRotationCache.Free;
  AtmosphereRotationCache := nil;
  AtmosphereBuffer.Free;
  AtmosphereBuffer := nil;
  AtmosphereImageCache.Free;
  AtmosphereImageCache := nil;
  AtmosphereMaskCache.Free;
  AtmosphereMaskCache := nil;
  if TextureCache <> nil then
  begin
    FreeTextureCache(TextureCache);
    TextureCache := nil;
  end;
  inherited Destroy;
end;

procedure TPlanetGI.Clear;
begin
  if SourceLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(SourceLightBuffer);
    SourceLightBuffer := nil;
  end;
  if RotatedLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(RotatedLightBuffer);
    RotatedLightBuffer := nil;
  end;
  LightAngle := 0;
  inherited Clear;
end;

procedure TPlanetGI.SetImage(const MaskPath, ImagePath, LightMapPath: WideString);
var
  Image: TCPalBitmapEC;
  LightControl: TCPalBitmapControlEC;
  LightImage: TCPalBitmapEC;
begin
  Invalidate;
  if SourceLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(SourceLightBuffer);
    SourceLightBuffer := nil;
  end;
  if RotatedLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(RotatedLightBuffer);
    RotatedLightBuffer := nil;
  end;
  SurfaceImageCache.SetCacheKey(ImagePath);
  SurfacePaletteCache.SetCacheKey(ImagePath);
  Image := AcquireOrCreatePalBitmap(SurfaceImageCache);
  try
    MapWidth := Image.Bitmap.Width;
    MapHeight := Image.Bitmap.Height;
    if (Cardinal(Image.Bitmap.Width) shr 1) < Cardinal(Image.Bitmap.Height) then
      raise Exception.Create('TPlanetGI.SetImage. Error create template planet. (LenX div 2)<LenY');
    if (Image.Bitmap.Width <> 16)
        and (Image.Bitmap.Width <> 32)
        and (Image.Bitmap.Width <> 64)
        and (Image.Bitmap.Width <> 128)
        and (Image.Bitmap.Width <> 256)
        and (Image.Bitmap.Width <> 512)
        and (Image.Bitmap.Width <> 1024)
        and (Image.Bitmap.Width <> 2048) then
      raise Exception.Create('TPlanetGI.SetImage. Error create template planet. LenX<>16 or 32 or 64 or 128 or 256 or 512 or 1024 or 2048');
    MapWidthMask := Image.Bitmap.Width - 1;
    SetSize(Classes.Point(Image.Bitmap.Height + 1, Image.Bitmap.Height + 1));
    TemplateCache.SetCacheKey(MaskPath + '?' + IntToStr(Cardinal(Image.Bitmap.Width)) + ',' + IntToStr(Cardinal(Image.Bitmap.Height)));
    LightControl := TCPalBitmapControlEC.Create;
    GlobalCache.ResetControl(LightControl);
    LightControl.SetCacheKey(LightMapPath);
    LightImage := AcquireOrCreatePalBitmap(LightControl);
    try
      if (Cardinal(Image.Bitmap.Height) > Cardinal(LightImage.Bitmap.Width))
          or (Cardinal(Image.Bitmap.Height) > Cardinal(LightImage.Bitmap.Height)) then
        raise Exception.Create('TPlanetGI.SetImage. Error: Size light map < planet.');
      SourceLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(SourceLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if SourceLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      RotatedLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(RotatedLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if RotatedLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      Ex_OKGR_LightBuf_Init(SourceLightBuffer, 0);
      Ex_OKGR_LightBuf_Init(RotatedLightBuffer, 0);
      try
        LightRotationCache.SetCacheKey(
            IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width shr 1))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height shr 1))
        );
      except
        on E: Exception do
        begin
          AddGameExceptionContext(E, 'TPlanetGI.SetImage light rotation; image=' + ImagePath + '; light map=' + LightMapPath);
          raise;
        end;
      end;
      Ex_OKGR_LightBuf_LoadFromPalBuf(
          SourceLightBuffer,
          LightImage.Bitmap.Pixels,
          LightImage.Bitmap.Width,
          LightImage.Bitmap.Height,
          LightImage.Bitmap.PitchBytes,
          LightImage.Bitmap.Palette
      );
    finally
      LightControl.Release;
      LightControl.Free;
    end;
  finally
    SurfaceImageCache.Release;
  end;
  LightAngle := 1;
  SetLightAngle(0);
end;

procedure TPlanetGI.SetCloud1Image(const Path: WideString);
var
  Image: TCPalBitmapEC;
begin
  if TextureCache <> nil then
    TextureCache.SetSurface(nil, 1);
  Cloud1ImageCache.SetCacheKey(Path);
  Cloud1PaletteCache.SetCacheKey(Path);
  Image := AcquireOrCreatePalBitmap(Cloud1ImageCache);
  try
    if (MapWidth <> Image.Bitmap.Width) or (MapHeight <> Image.Bitmap.Height) then
      raise Exception.Create('Cloud size incorrect');
  finally
    Cloud1ImageCache.Release;
  end;
end;

procedure TPlanetGI.SetCloud2Image(const Path: WideString);
var
  Image: TCPalBitmapEC;
begin
  if TextureCache <> nil then
    TextureCache.SetSurface(nil, 2);
  Cloud2ImageCache.SetCacheKey(Path);
  Cloud2PaletteCache.SetCacheKey(Path);
  Image := AcquireOrCreatePalBitmap(Cloud2ImageCache);
  try
    if (MapWidth <> Image.Bitmap.Width) or (MapHeight <> Image.Bitmap.Height) then
      raise Exception.Create('Cloud size incorrect');
  finally
    Cloud2ImageCache.Release;
  end;
end;

procedure TPlanetGI.SetCloud3Image(const Path: WideString);
var
  Image: TCPalBitmapEC;
begin
  if TextureCache <> nil then
    TextureCache.SetSurface(nil, 3);
  Cloud3ImageCache.SetCacheKey(Path);
  Cloud3PaletteCache.SetCacheKey(Path);
  Image := AcquireOrCreatePalBitmap(Cloud3ImageCache);
  try
    if (MapWidth <> Image.Bitmap.Width) or (MapHeight <> Image.Bitmap.Height) then
      raise Exception.Create('Cloud size incorrect');
  finally
    Cloud3ImageCache.Release;
  end;
end;

procedure TPlanetGI.SetImageWithRadius(const MaskPath, ImagePath, LightMapPath: WideString; Radius: Integer);
var
  Image: TCPalBitmapEC;
  LightControl: TCPalBitmapControlEC;
  LightImage: TCPalBitmapEC;
begin
  Invalidate;
  if SourceLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(SourceLightBuffer);
    SourceLightBuffer := nil;
  end;
  if RotatedLightBuffer <> nil then
  begin
    Ex_OKGR_LightBuf_Destroy(RotatedLightBuffer);
    RotatedLightBuffer := nil;
  end;
  SurfaceImageCache.SetCacheKey(ImagePath);
  SurfacePaletteCache.SetCacheKey(ImagePath);
  Image := AcquireOrCreatePalBitmap(SurfaceImageCache);
  try
    MapWidth := Image.Bitmap.Width;
    MapHeight := Image.Bitmap.Height;
    if (Cardinal(Image.Bitmap.Width) shr 1) < Cardinal(Image.Bitmap.Height) then
      raise Exception.Create('TPlanetGI.SetImage. Error create template planet. (LenX div 2)<LenY');
    if (Image.Bitmap.Width <> 16)
        and (Image.Bitmap.Width <> 32)
        and (Image.Bitmap.Width <> 64)
        and (Image.Bitmap.Width <> 128)
        and (Image.Bitmap.Width <> 256)
        and (Image.Bitmap.Width <> 512)
        and (Image.Bitmap.Width <> 1024)
        and (Image.Bitmap.Width <> 2048) then
      raise Exception.Create('TPlanetGI.SetImage. Error create template planet. LenX<>16 or 32 or 64 or 128 or 256 or 512 or 1024 or 2048');
    MapWidthMask := Image.Bitmap.Width - 1;
    SetSize(Classes.Point(Radius * 2 + 1, Radius * 2 + 1));
    TemplateCache.SetCacheKey(MaskPath + '?' + IntToStr(Cardinal(Image.Bitmap.Width)) + ',' + IntToStr(Cardinal(Image.Bitmap.Height)));
    LightControl := TCPalBitmapControlEC.Create;
    GlobalCache.ResetControl(LightControl);
    LightControl.SetCacheKey(LightMapPath);
    LightImage := AcquireOrCreatePalBitmap(LightControl);
    try
      SourceLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(SourceLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if SourceLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      RotatedLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(RotatedLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if RotatedLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      Ex_OKGR_LightBuf_Init(SourceLightBuffer, 0);
      Ex_OKGR_LightBuf_Init(RotatedLightBuffer, 0);
      try
        LightRotationCache.SetCacheKey(
            IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width shr 1))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height shr 1))
        );
      except
        on E: Exception do
        begin
          AddGameExceptionContext(E, 'TPlanetGI.SetImageWithRadius light rotation; image=' + ImagePath + '; light map=' + LightMapPath);
          raise;
        end;
      end;
      Ex_OKGR_LightBuf_LoadFromPalBuf(
          SourceLightBuffer,
          LightImage.Bitmap.Pixels,
          LightImage.Bitmap.Width,
          LightImage.Bitmap.Height,
          LightImage.Bitmap.PitchBytes,
          LightImage.Bitmap.Palette
      );
    finally
      LightControl.Release;
      LightControl.Free;
    end;
  finally
    SurfaceImageCache.Release;
  end;
  LightAngle := 1;
  SetLightAngle(0);
end;

procedure TPlanetGI.SetImageFromTemplate(const TemplateKey, ImagePath: WideString; Radius: Integer);
var
  LightControl: TCPalBitmapControlEC;
  LightImage: TCPalBitmapEC;
begin
  Invalidate;
  if SurfaceImageCache.HasEmptyCacheKey then
  begin
    SurfaceImageCache.SetCacheKey(ImagePath);
    SurfacePaletteCache.SetCacheKey(ImagePath);
  end;
  LightingChanged := True;
  TemplateCache.SetCacheKey(TemplateKey);
  SetSize(Classes.Point(Radius * 2, Radius * 2));
  if SourceLightBuffer = nil then
  begin
    MapWidthMask := SatelliteTemplateParameter1 - 1;
    LightControl := TCPalBitmapControlEC.Create;
    GlobalCache.ResetControl(LightControl);
    LightControl.SetCacheKey(SatelliteLightMapPath);
    LightImage := AcquireOrCreatePalBitmap(LightControl);
    try
      SourceLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(SourceLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if SourceLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      RotatedLightBuffer := Ex_OKGR_LightBuf_Create(LightImage.Bitmap.Width, LightImage.Bitmap.Height);
      Ex_OKGR_LightBuf_SetSme(RotatedLightBuffer, LightImage.Bitmap.Width shr 1, LightImage.Bitmap.Height shr 1);
      if RotatedLightBuffer = nil then
        raise Exception.Create('TPlanetGI.SetImage. Error create light buffer.');
      Ex_OKGR_LightBuf_Init(SourceLightBuffer, 0);
      Ex_OKGR_LightBuf_Init(RotatedLightBuffer, 0);
      try
        LightRotationCache.SetCacheKey(
            IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Width shr 1))
                + ','
                + IntToStr(Cardinal(LightImage.Bitmap.Height shr 1))
        );
      except
        on E: Exception do
        begin
          AddGameExceptionContext(
              E,
              'TPlanetGI.SetImageFromTemplate light rotation; template=' + TemplateKey + '; light map=' + SatelliteLightMapPath
          );
          raise;
        end;
      end;
      Ex_OKGR_LightBuf_LoadFromPalBuf(
          SourceLightBuffer,
          LightImage.Bitmap.Pixels,
          LightImage.Bitmap.Width,
          LightImage.Bitmap.Height,
          LightImage.Bitmap.PitchBytes,
          LightImage.Bitmap.Palette
      );
    finally
      LightControl.Release;
      LightControl.Free;
    end;
    LightAngle := 1;
    SetLightAngle(0);
  end;
end;

procedure TPlanetGI.SetAtmosphere(ImagePath, MaskPath: WideString; Color: Cardinal);
var
  Image, Mask: TCBitmapEC;
begin
  AtmosphereColor := Color;
  AtmosphereImageCache.SetCacheKey(ImagePath + '?Gray');
  AtmosphereMaskCache.SetCacheKey(MaskPath + '?Gray');
  Image := nil;
  Mask := nil;
  try
    Image := AcquireOrCreateBitmap(AtmosphereImageCache);
    Mask := AcquireOrCreateBitmap(AtmosphereMaskCache);
    AtmosphereRotationCache.SetCacheKey(
        IntToStr(Cardinal(Mask.Bitmap.Width))
            + ','
            + IntToStr(Cardinal(Mask.Bitmap.Height))
            + ','
            + IntToStr(Cardinal(Mask.Bitmap.Width))
            + ','
            + IntToStr(Cardinal(Mask.Bitmap.Height))
            + ','
            + IntToStr(Cardinal(Mask.Bitmap.Width shr 1))
            + ','
            + IntToStr(Cardinal(Mask.Bitmap.Height shr 1))
    );
    SetSize(Classes.Point(Image.Bitmap.Width, Image.Bitmap.Height));
    AtmosphereDirty := True;
    AtmospherePaletteDirty := True;
  finally
    if Image <> nil then
      AtmosphereImageCache.Release;
    if Mask <> nil then
      AtmosphereMaskCache.Release;
  end;
end;

procedure TPlanetGI.BuildAtmospherePalette;
var
  Index: Integer;
  Color: PColorRGBA;
begin
  Color := AtmosphereBuffer.Palette;
  for Index := 0 to 255 do
  begin
    Color.R := (AtmosphereColor and $FF) and $F8;
    Color.G := ((AtmosphereColor shr 8) and $FF) and $F8;
    Color.B := ((AtmosphereColor shr 16) and $FF) and $F8;
    Color.A := Index and $F8;
    Color := PColorRGBA(PAnsiChar(Color) + SizeOf(TColorRGBA));
  end;
end;

procedure TPlanetGI.RebuildAtmosphereImage;
var
  ImagePixels, MaskPixels, DestPixels: PByte;
  Width, Row, Column: Integer;
  MulTable: PByte;
  ImageSkip, MaskSkip, DestSkip, Height: Integer;
  Image, Mask: TCBitmapEC;
  RotatedMask: TGraphBufGR;
  Rotation: TCRotateBufEC;
begin
  Image := nil;
  Mask := nil;
  Rotation := nil;
  RotatedMask := nil;
  try
    Image := AcquireOrCreateBitmap(AtmosphereImageCache);
    Mask := AcquireOrCreateBitmap(AtmosphereMaskCache);
    Rotation := AcquireOrCreateRotateBuf(AtmosphereRotationCache);
    RotatedMask := TGraphBufGR.Create(False);
    if (AtmosphereBuffer.Width <> Image.Bitmap.Width) or (AtmosphereBuffer.Height <> Image.Bitmap.Height) then
    begin
      AtmosphereBuffer.AllocateTight(Image.Bitmap.Width, Image.Bitmap.Height, 256);
      AtmospherePaletteDirty := True;
    end;
    if AtmospherePaletteDirty then
    begin
      AtmospherePaletteDirty := False;
      BuildAtmospherePalette;
    end;
    RotatedMask.AllocateGrayscale(Mask.Bitmap.Width + (Mask.Bitmap.Width shr 1), Mask.Bitmap.Height + (Mask.Bitmap.Height shr 1));
    RotatedMask.ClearPixels;
    Ex_OKGR_RotateBuf_Draw_BYTE(
        RotatedMask.GetPixels,
        RotatedMask.PitchBytes,
        Mask.Bitmap.GetPixels,
        Mask.Bitmap.PitchBytes,
        RotatedMask.Width shr 1,
        RotatedMask.Height shr 1,
        LightAngle,
        Rotation.Buffer
    );
    Width := Image.Bitmap.Width;
    Height := Image.Bitmap.Height;
    ImagePixels := Image.Bitmap.GetPixels;
    MaskPixels :=
        Pointer(
            PAnsiChar(RotatedMask.GetPixels)
                + ((RotatedMask.Width shr 1) - (Width shr 1))
                + ((RotatedMask.Height shr 1) - (Height shr 1)) * RotatedMask.PitchBytes
        );
    DestPixels := AtmosphereBuffer.Pixels;
    ImageSkip := Image.Bitmap.PitchBytes - Width;
    MaskSkip := RotatedMask.PitchBytes - Width;
    DestSkip := AtmosphereBuffer.PitchBytes - Width;
    MulTable := Ex_OKGF_MulTable256x256;
    for Row := 1 to Height do
    begin
      for Column := 1 to Width do
      begin
        DestPixels^ := MulTable[(Integer(MaskPixels^) shl 8) + ImagePixels^];
        Inc(ImagePixels);
        Inc(MaskPixels);
        Inc(DestPixels);
      end;
      Inc(ImagePixels, ImageSkip);
      Inc(MaskPixels, MaskSkip);
      Inc(DestPixels, DestSkip);
    end;
  finally
    if Image <> nil then
      AtmosphereImageCache.Release;
    if Mask <> nil then
      AtmosphereMaskCache.Release;
    if Rotation <> nil then
      AtmosphereRotationCache.Release;
    if RotatedMask <> nil then
      RotatedMask.Free;
  end;
end;

procedure TPlanetGI.SetSurfaceMapOffset(Value: Integer);
begin
  if SurfaceMapOffset <> Value then
  begin
    SurfaceMapOffset := Value;
    Invalidate;
  end;
end;

procedure TPlanetGI.SetCloud1MapOffset(Value: Integer);
begin
  if Cloud1MapOffset <> Value then
  begin
    Cloud1MapOffset := Value;
    Invalidate;
  end;
end;

procedure TPlanetGI.SetCloud2MapOffset(Value: Integer);
begin
  if Cloud2MapOffset <> Value then
  begin
    Cloud2MapOffset := Value;
    Invalidate;
  end;
end;

procedure TPlanetGI.SetCloud3MapOffset(Value: Integer);
begin
  if Cloud3MapOffset <> Value then
  begin
    Cloud3MapOffset := Value;
    Invalidate;
  end;
end;

procedure TPlanetGI.SetLightAngle(Value: Byte);
var
  Rotation: TCRotateBufEC;
begin
  if LightAngle <> Value then
  begin
    LightAngle := Value;
    Ex_OKGR_LightBuf_Init(RotatedLightBuffer, 0);
    Rotation := AcquireOrCreateRotateBuf(LightRotationCache);
    try
      Ex_OKGR_LightBuf_Rotate(RotatedLightBuffer, SourceLightBuffer, Rotation.Buffer, LightAngle);
    finally
      LightRotationCache.Release;
    end;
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
    SurfaceMapOffset := StrToInt(Block.GetParam('SmeMap'));
  if Block.CountParams('AngleLight') > 0 then
    if SourceLightBuffer <> nil then
      SetLightAngle(StrToInt(Block.GetParam('AngleLight')));
end;

procedure TPlanetGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  SetImage(Block.GetParam('Mask'), Block.GetParam('Image'), Block.GetParam('ImageLight'));
  if Block.CountParams('SmeMap') > 0 then
    SurfaceMapOffset := StrToInt(Block.GetParam('SmeMap'));
  if Block.CountParams('AngleLight') > 0 then
    if SourceLightBuffer <> nil then
      SetLightAngle(StrToInt(Block.GetParam('AngleLight')));
end;

procedure TPlanetGI.Draw(ClipRect: TRect);
type
  TDraw32 =
      procedure(
          Dest: Pointer;
          Pitch: Integer;
          Template, Pixels: Pointer;
          SourcePitch, Mask, Offset: Integer;
          Light, Palette: Pointer;
          X, Y: Integer
      );
  TDraw16 =
      procedure(
          Dest: Pointer;
          Pitch: Integer;
          Template, Pixels: Pointer;
          SourcePitch, Mask, Offset: Integer;
          Light, Palette: Pointer;
          X, Y: Integer;
          const Clip: TRect
      );
var
  Template: TCPlanetTemplEC;
  W, H, X, Y: Integer;

  procedure DrawLayer(Index, Offset: Integer; ImageCache: TCPalBitmapControlEC; PaletteCache: TCLightPalControlEC);
  var
    Image: TCPalBitmapEC;
    Palette: TCLightPalEC;
    Texture: IGameImage;
    Locked: TGamePixels;
    Draw32: TDraw32;
    Draw16: TDraw16;
  begin
    if (Index <> 0) and ImageCache.HasEmptyCacheKey then
      Exit;
    if HardwareRenderingEnabled then
    begin
      Texture := TextureCache.GetSurface(Index);
      if (Texture <> nil) and ((Texture.Width <> W) or (Texture.Height <> H)) then
        Texture := nil;
      // Most frames reuse this layer. Avoid acquiring its source maps and lighting tables.
      if (Texture <> nil) and not LightingChanged and (RenderedMapOffsets[Index] = Offset) then
      begin
        DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False);
        Exit;
      end;
    end;
    if Template = nil then
      Template := AcquireOrCreatePlanetTemplate(TemplateCache);
    Image := AcquireOrCreatePalBitmap(ImageCache);
    try
      Palette := AcquireOrCreateLightPalette(PaletteCache);
      try
        if HardwareRenderingEnabled then
        begin
          if Index <> 0 then
            Draw32 := Ex_OKGR_Planet4_DrawAndLight_32
          else if Image.Bitmap.BytesPerPixel = 2 then
            Draw32 := Ex_OKGR_Planet3_DrawAndLight_32
          else
            Draw32 := Ex_OKGR_Planet2_DrawAndLight_32;
          if Texture = nil then
            Texture := GR_CreateTexture(W, H, pfARGB8888);
          Texture.Lock(Locked);
          try
            Draw32(
                Locked.Bits,
                Locked.Pitch,
                Template.TemplateData,
                Image.Bitmap.Pixels,
                Image.Bitmap.PitchBytes,
                MapWidthMask,
                Offset,
                RotatedLightBuffer,
                Palette.PaletteData,
                W div 2,
                H div 2
            );
          finally
            Texture.Unlock;
          end;
          TextureCache.SetSurface(Texture, Index);
          RenderedMapOffsets[Index] := Offset;
          DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False);
        end
        else
        begin
          if Index <> 0 then
            Draw16 := Ex_OKGR_Planet4_DrawAndLightClip_16
          else if Image.Bitmap.BytesPerPixel = 2 then
            Draw16 := Ex_OKGR_Planet3_DrawAndLightClip_16
          else
            Draw16 := Ex_OKGR_Planet2_DrawAndLightClip_16;
          Draw16(
              ScreenRenderBuffer.GetPixels,
              ScreenRenderBuffer.PitchBytes,
              Template.TemplateData,
              Image.Bitmap.Pixels,
              Image.Bitmap.PitchBytes,
              MapWidthMask,
              Offset,
              RotatedLightBuffer,
              Palette.PaletteData,
              X + W div 2,
              Y + H div 2,
              ClipRect
          );
        end;
      finally
        PaletteCache.Release;
      end;
    finally
      ImageCache.Release;
    end;
  end;

  procedure DrawAtmosphere;
  var
    Texture: IGameImage;
    Locked: TGamePixels;
  begin
    if AtmosphereImageCache.HasEmptyCacheKey or (AtmosphereColor = 0) then
      Exit;
    if AtmosphereDirty then
    begin
      RebuildAtmosphereImage;
      if TextureCache <> nil then
        TextureCache.SetSurface(nil, 4);
      AtmosphereDirty := False;
    end;
    if AtmosphereBuffer.Pixels = nil then
      Exit;
    if HardwareRenderingEnabled then
    begin
      Texture := TextureCache.GetSurface(4);
      if Texture = nil then
      begin
        Texture := GR_CreateTexture(AtmosphereBuffer.Width, AtmosphereBuffer.Height, pfARGB8888);
        Texture.Lock(Locked);
        try
          ExpandPaletteToBgra(
              Locked.Bits,
              Locked.Pitch,
              AtmosphereBuffer.Width,
              AtmosphereBuffer.Height,
              AtmosphereBuffer.Pixels,
              AtmosphereBuffer.PitchBytes,
              AtmosphereBuffer.Palette
          );
        finally
          Texture.Unlock;
        end;
        TextureCache.SetSurface(Texture, 4);
      end;
      DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False);
    end
    else
      BlendPaletteBuffer16Clipped(
          ScreenRenderBuffer.GetPixels,
          ScreenRenderBuffer.PitchBytes,
          X + W div 2 - (AtmosphereBuffer.Width shr 1),
          Y + H div 2 - (AtmosphereBuffer.Height shr 1),
          AtmosphereBuffer,
          ClipRect
      );
  end;

begin
  X := HitTestBounds.Left;
  Y := HitTestBounds.Top;
  W := HitTestBounds.Right - X;
  H := HitTestBounds.Bottom - Y;
  if (W <= 0) or (H <= 0) then
    Exit;
  if HardwareRenderingEnabled and (TextureCache = nil) then
    TextureCache := CreateTextureCache;
  Template := nil;
  try
    DrawLayer(0, SurfaceMapOffset, SurfaceImageCache, SurfacePaletteCache);
    DrawLayer(1, Cloud1MapOffset, Cloud1ImageCache, Cloud1PaletteCache);
    DrawLayer(2, Cloud2MapOffset, Cloud2ImageCache, Cloud2PaletteCache);
    DrawLayer(3, Cloud3MapOffset, Cloud3ImageCache, Cloud3PaletteCache);
    if HardwareRenderingEnabled then
      LightingChanged := False;
  finally
    if Template <> nil then
      TemplateCache.Release;
  end;
  DrawAtmosphere;
end;

procedure TPlanetGI.RenderSurfaceToBuffer(Buffer: TGraphBufGR);
var
  Image: TCPalBitmapEC;
  Palette: TCLightPalEC;
  Template: TCPlanetTemplEC;
begin
  Image := nil;
  Palette := nil;
  Template := nil;
  try
    Template := AcquireOrCreatePlanetTemplate(TemplateCache);
    Image := AcquireOrCreatePalBitmap(SurfaceImageCache);
    Palette := AcquireOrCreateLightPalette(SurfacePaletteCache);
    Buffer.AllocateRgbaTight(Template.ImageHeight + 4, Template.ImageHeight + 4);
    Buffer.ClearPixels;
    if Image.Bitmap.BytesPerPixel = 2 then
      Ex_OKGR_Planet3_DrawAndLight_32(
          Buffer.GetPixels,
          Buffer.PitchBytes,
          Template.TemplateData,
          Image.Bitmap.Pixels,
          Image.Bitmap.PitchBytes,
          MapWidthMask,
          SurfaceMapOffset,
          RotatedLightBuffer,
          Palette.PaletteData,
          Buffer.Width shr 1,
          Buffer.Height shr 1
      )
    else
      Ex_OKGR_Planet2_DrawAndLight_32(
          Buffer.GetPixels,
          Buffer.PitchBytes,
          Template.TemplateData,
          Image.Bitmap.Pixels,
          Image.Bitmap.PitchBytes,
          MapWidthMask,
          SurfaceMapOffset,
          RotatedLightBuffer,
          Palette.PaletteData,
          Buffer.Width shr 1,
          Buffer.Height shr 1
      );
  finally
    if Template <> nil then
      TemplateCache.Release;
    if Image <> nil then
      SurfaceImageCache.Release;
    if Palette <> nil then
      SurfacePaletteCache.Release;
  end;
end;

procedure TPlanetGI.QueueImageLoad(PendingLoads: TList);
begin
  TemplateCache.QueueLoadIfMissing(PendingLoads);
  SurfaceImageCache.QueueLoadIfMissing(PendingLoads);
  SurfacePaletteCache.QueueLoadIfMissing(PendingLoads);
  LightRotationCache.QueueLoadIfMissing(PendingLoads);
end;

end.
