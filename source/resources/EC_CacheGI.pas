unit EC_CacheGI;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_Buf,
  EC_Cache,
  GR_DX,
  GR_GraphBuf,
  GR_gi,
  Types,
  GameGraphics;

type

  TCGiControlEC = class;

  TCGiEC = class;

  TCGiControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCGiEC = class(TCacheDataEC)
  private
    Image: TgiGR;
    SurfaceCache: TTextureGR;
    // Bounds is in layout pixels. A layout image has a native-size canvas
    // and can store just the occupied part, either in Bitmap or SurfaceCache.
    Bitmap: TGraphBufGR;
    CanvasSize, BitmapOffset: TPoint;
    EmptyCanvas: Boolean;
    procedure CropBackground(Buffer: TGraphBufGR; Region: TRect);
    function LayoutTexture: IGameImage;
    procedure ApplyWideScreenLayoutFixups(const ResourceKey: WideString);
  public
    Bounds: TRect;
    function GetContentSize: TPoint;
    function HitTest16(X, Y: Integer): Boolean;
    procedure DrawTo565(Dest: Pointer; Pitch, X, Y: Integer; const Clip: TRect);
    procedure DecodeToGraphBuf(Buffer: TGraphBufGR);
    procedure CopyBaseFrame(Canvas: TGraphBufGR);
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
    procedure Draw(X, Y, Alpha: Integer; const ClipRect: TRect; MirrorHorizontal: Boolean = False);
  end;

function AcquireCachedGi(Control: TCacheControlEC): TCGiEC;
function CreateGiTexture(Image: TgiGR; Left, Top, W, H: Integer): IGameImage;

procedure DrawGiTiles(
    Image: TgiGR;
    var Cache: TTextureGR;
    X, Y, Alpha: Integer;
    const Clip: TRect;
    MirrorHorizontal: Boolean;
    Index, Stride: Integer
);

implementation

uses
  GameDiagnostics,
  GR_Native,
  EC_Str,
  GI_LayoutMetrics,
  GR_Main,
  Math,
  SysUtils;

procedure TCGiControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCGiEC);
end;

function TCGiControlEC.CreateData: TCacheDataEC;
begin
  Result := TCGiEC.Create;
end;

function AcquireCachedGi(Control: TCacheControlEC): TCGiEC;
begin
  Result := Control.AcquireDataFromConfig(TCGiEC) as TCGiEC;
end;

function TCGiControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireCachedGi(Self);
end;

constructor TCGiEC.Create;
begin
  inherited Create;
  Image := TgiGR.Create;
end;

destructor TCGiEC.Destroy;
begin
  Bitmap.Free;
  Image.Free;
  FreeTextureCache(SurfaceCache);
  inherited Destroy;
end;

function CreateGiTexture(Image: TgiGR; Left, Top, W, H: Integer): IGameImage;
var
  Data: TGamePixels;
begin
  if (W <= 0) or (H <= 0) then
    Exit(nil);
  if (Image.Header.Format = 0) and (Image.Header.AlphaMask = 0) then
    Result := GR_CreateTexture(W, H, pfRGB565)
  else
    Result := GR_CreateTexture(W, H, pfARGB8888);
  Result.Lock(Data);
  try
    if Image.Header.Format = 0 then
      Image.DecodeRawRegion(Data.Bits, Data.Pitch, Left, Top, W, H, True)
    else
      Image.DecodeToPixels(Data.Bits, Data.Pitch, True);
  finally
    Result.Unlock;
  end;
end;

// Progress bars can consist of many tiny pieces on separate full-screen
// canvases. Trim only zero pixels so hidden RGB still participates in filtering.
procedure TCGiEC.CropBackground(Buffer: TGraphBufGR; Region: TRect);
var
  Box: TRect;
  Row: PCardinal;
  L, R, Y: Integer;
begin
  if Buffer.BytesPerPixel <> 4 then
    Exit;
  Box := Classes.Rect(Region.Right, Region.Bottom, Region.Left, Region.Top);
  Buffer.LockTexture(True);
  for Y := Region.Top to Region.Bottom - 1 do
  begin
    Row := PCardinal(PByte(Buffer.Pixels) + Y * Buffer.PitchBytes);
    L := Region.Left;
    while (L < Region.Right) and (Row[L] = 0) do
      Inc(L);
    if L = Region.Right then
      Continue;
    R := Region.Right;
    while Row[R - 1] = 0 do
      Dec(R);
    Box.Left := Min(Box.Left, L);
    Box.Right := Max(Box.Right, R);
    Box.Top := Min(Box.Top, Y);
    Box.Bottom := Y + 1;
  end;
  if Box.IsEmpty then
  begin
    EmptyCanvas := True;
    Buffer.Clear;
    Exit;
  end;
  // Preserve one transparent texel for filtering, clamping at the original edges.
  InflateRect(Box, 1, 1);
  Box.Intersect(Region);
  BitmapOffset := Classes.Point(Box.Left - Region.Left, Box.Top - Region.Top);
  if (Box.Width <> Buffer.Width) or (Box.Height <> Buffer.Height) then
    Buffer.Crop(Box);
end;

function TCGiEC.LayoutTexture: IGameImage;
var
  Buffer: TGraphBufGR;
begin
  if Bitmap <> nil then
    Exit(Bitmap.GetTexture);
  // Unscaled backgrounds keep their encoded GI for software draws and
  // picking. Their trimmed texture can still be evicted between screens.
  if SurfaceCache = nil then
    SurfaceCache := CreateTextureCache;
  Result := SurfaceCache.GetSurface(0);
  if Result <> nil then
    Exit;
  Buffer := TGraphBufGR.Create(True);
  try
    Image.DecodeToGraphBuf(Buffer, False);
    CropBackground(Buffer, Classes.Rect(0, 0, CanvasSize.X, CanvasSize.Y));
    Result := Buffer.GetTexture;
    SurfaceCache.SetSurface(Result, 0);
  finally
    Buffer.Free;
  end;
end;

procedure DrawGiTiles(
    Image: TgiGR;
    var Cache: TTextureGR;
    X, Y, Alpha: Integer;
    const Clip: TRect;
    MirrorHorizontal: Boolean;
    Index, Stride: Integer
);
var
  Size: TPoint;
  Left, Top, W, H, DestX: Integer;
  Texture: IGameImage;
  Decoded: array of Cardinal;
  Visible: Boolean;

  function CreateTile: IGameImage;
  begin
    if (Image.Header.Format = 0) or ((W = Size.X) and (H = Size.Y)) then
      Exit(CreateGiTexture(Image, Left, Top, W, H));
    // Encoded planes can span tile boundaries. Decode once, including transparent gaps.
    if Decoded = nil then
    begin
      SetLength(Decoded, SizeInt(Size.X) * Size.Y);
      Image.DecodeToPixels(@Decoded[0], Size.X * 4, False);
    end;
    Result := CreateTextureFromPixels(W, H, pfARGB8888, @Decoded[Top * Size.X + Left], Size.X * 4);
  end;

begin
  Size := Image.GetContentSize;
  if Cache = nil then
    Cache := CreateTextureCache;
  Top := 0;
  while Top < Size.Y do
  begin
    H := Min(Size.Y - Top, MaxTextureSize.Y);
    Left := 0;
    while Left < Size.X do
    begin
      W := Min(Size.X - Left, MaxTextureSize.X);
      if MirrorHorizontal then
        DestX := X + Size.X - Left - W
      else
        DestX := X + Left;
      // Raw tiles can be read independently as the camera moves. Encoded
      // planes need the whole decode, so cache all their tiles in that pass.
      Visible := (DestX < Clip.Right) and (DestX + W > Clip.Left) and (Y + Top < Clip.Bottom) and (Y + Top + H > Clip.Top);
      if Visible or (Image.Header.Format <> 0) then
      begin
        Texture := Cache.GetSurface(Index);
        if Texture = nil then
        begin
          Texture := CreateTile;
          Cache.SetSurface(Texture, Index);
        end;
        if Visible then
          DrawTexture(Texture, DestX, Y + Top, Alpha, RgbWhite, @Clip, MirrorHorizontal);
      end;
      Inc(Index, Stride);
      Inc(Left, W);
    end;
    Inc(Top, H);
  end;
end;

procedure TCGiEC.Draw(X, Y, Alpha: Integer; const ClipRect: TRect; MirrorHorizontal: Boolean);
var
  Size: TPoint;
  Left: Integer;
  ScaleX, ScaleY: Single;
  Texture: IGameImage;
begin
  Size := GetContentSize;
  if EmptyCanvas or (Size.X <= 0) or (Size.Y <= 0) then
    Exit;
  if CanvasSize.X > 0 then
  begin
    Texture := LayoutTexture;
    if Texture = nil then
      Exit;
    // Scale about the original canvas, including when the artwork is mirrored.
    ScaleX := Size.X / CanvasSize.X;
    ScaleY := Size.Y / CanvasSize.Y;
    Left := BitmapOffset.X;
    if MirrorHorizontal then
      Left := CanvasSize.X - Left - Texture.Width;
    DrawTextureSized(
        Texture,
        X + Left * ScaleX,
        Y + BitmapOffset.Y * ScaleY,
        Texture.Width * ScaleX,
        Texture.Height * ScaleY,
        Alpha,
        RgbWhite,
        @ClipRect,
        MirrorHorizontal
    );
    Exit;
  end;
  DrawGiTiles(Image, SurfaceCache, X, Y, Alpha, ClipRect, MirrorHorizontal, 0, 1);
end;

procedure TCGiEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
const
  GiMagic: array[0..3] of AnsiChar = ('g', 'i', #0, #0);
begin
  if SourceBuffer.DataSize < SizeOf(TgiHeaderGR) then
    raise Exception.Create('Missing GI header');
  if not CompareMem(SourceBuffer.Data, @GiMagic, SizeOf(GiMagic)) then
    raise Exception.Create('Invalid GI signature');
  Image.TakeRawGiBuffer(SourceBuffer);
  Bounds := Image.GetBoundsRect;
  ApplyWideScreenLayoutFixups(CacheKey);
  if Bitmap = nil then
    ResidentBytes := Image.DataSize
  else
  begin
    if CanvasSize.X = 0 then
      CanvasSize := Classes.Point(Bitmap.Width, Bitmap.Height);
    Bitmap.UnlockTexture;
    ResidentBytes := Bitmap.PitchBytes * Bitmap.Height;
    FreeAndNil(Image);
  end;
end;

function TCGiEC.GetContentSize: TPoint;
begin
  Result := Classes.Point(Bounds.Width, Bounds.Height);
end;

procedure CopyBitmapToRgba(Source, Dest: TGraphBufGR; Left: Integer = 0; Top: Integer = 0);
var
  Y: Integer;
  Pixels: PByte;
begin
  if (Source.Width <> Dest.Width) or (Source.Height <> Dest.Height) then
    Dest.ClearPixels;
  if not Source.HasPixels then
    Exit;
  Source.LockTexture(True);
  Pixels := PByte(Dest.GetPixels) + Top * Dest.PitchBytes + Left * 4;
  if Source.BytesPerPixel = 2 then
    Expand565ToBgra(Source.Pixels, Source.PitchBytes, Pixels, Dest.PitchBytes, Source.Width, Source.Height)
  else
    for Y := 0 to Source.Height - 1 do
      Move((PByte(Source.Pixels) + Y * Source.PitchBytes)^, (Pixels + Y * Dest.PitchBytes)^, Source.Width * 4);
end;

procedure TCGiEC.CopyBaseFrame(Canvas: TGraphBufGR);
var
  Temp: TGraphBufGR;
begin
  // Only replace the pixels. The animation owns the streaming texture across wraps.
  if Bitmap = nil then
  begin
    if Image.GetFormat <> 0 then
      raise Exception.Create('Expected an uncompressed animation base');
    Image.DecodeToPixels(Canvas.GetPixels, Canvas.PitchBytes, False);
  end
  else if (CanvasSize.X = Canvas.Width) and (CanvasSize.Y = Canvas.Height) then
    CopyBitmapToRgba(Bitmap, Canvas, BitmapOffset.X, BitmapOffset.Y)
  else
  begin
    Temp := TGraphBufGR.Create(False);
    try
      DecodeToGraphBuf(Temp);
      CopyBitmapToRgba(Temp, Canvas);
    finally
      Temp.Free;
    end;
  end;
end;

procedure TCGiEC.DecodeToGraphBuf(Buffer: TGraphBufGR);
begin
  if Bitmap = nil then
  begin
    Image.DecodeToGraphBuf(Buffer, False);
    Exit;
  end;
  Buffer.AllocateRgbaTight(CanvasSize.X, CanvasSize.Y);
  CopyBitmapToRgba(Bitmap, Buffer, BitmapOffset.X, BitmapOffset.Y);
  Buffer.RescaleBilinearRgba(Bounds.Width, Bounds.Height);
end;

procedure TCGiEC.DrawTo565(Dest: Pointer; Pitch, X, Y: Integer; const Clip: TRect);
var
  Temp: TGraphBufGR;
begin
  if Bitmap = nil then
    Image.DrawTo565(Dest, Pitch, X, Y, Clip)
  else if not Bitmap.HasPixels then
    Exit
  else if (CanvasSize.X = Bounds.Width) and (CanvasSize.Y = Bounds.Height) then
    DrawBitmapTo565(Dest, Pitch, X + BitmapOffset.X, Y + BitmapOffset.Y, Bitmap, Clip)
  else
  begin
    Temp := TGraphBufGR.Create(False);
    try
      DecodeToGraphBuf(Temp);
      DrawBitmapTo565(Dest, Pitch, X, Y, Temp, Clip);
    finally
      Temp.Free;
    end;
  end;
end;

function TCGiEC.HitTest16(X, Y: Integer): Boolean;
var
  Pixel: Word;
  Size: TPoint;
begin
  if Bitmap = nil then
    Exit(Image.HitTest16(X, Y));
  Size := GetContentSize;
  if (X < 0) or (Y < 0) or (X >= Size.X) or (Y >= Size.Y) then
    Exit(False);
  X := X * CanvasSize.X div Size.X - BitmapOffset.X;
  Y := Y * CanvasSize.Y div Size.Y - BitmapOffset.Y;
  if (X < 0) or (Y < 0) or (X >= Bitmap.Width) or (Y >= Bitmap.Height) then
    Exit(False);
  Pixel := 0;
  DrawBitmapTo565(@Pixel, SizeOf(Pixel), -X, -Y, Bitmap, Classes.Rect(0, 0, 1, 1));
  Result := Pixel <> 0;
end;

procedure TCGiEC.ApplyWideScreenLayoutFixups(const ResourceKey: WideString);
var
  LayoutSize: TPoint;
  LayoutWidth, LayoutHeight, ExtraWidth, LayoutExtraHeight: Integer;
  Quiet: Boolean;
  SourceGraph: TGraphBufGR;
  AlignBottom: Boolean;
  Delta, Remainder, ExtraHeight: Integer;
  HudWidth, HudHeight, Separator: Integer;
  HudKey, HudPrefix, HudDimensions: WideString;
  ContentKey: WideString;
  ContentExtraHeight, ContentHeight: Integer;
  DialogueExpansion: TDialogueExpansion;

  procedure PrepareLayout;
  begin
    SourceGraph := TGraphBufGR.Create(False);
    Image.DecodeToGraphBuf(SourceGraph, False);
    Bitmap := TGraphBufGR.Create(GameRenderer <> nil);
    Bounds.TopLeft := Classes.Point(0, 0);
  end;

  procedure ScaleBackground;
  var
    Size: TPoint;
    Region: TRect;
    Oversized: Boolean;
  begin
    Size := GetContentSize;
    if (Size.X = LayoutWidth) and (Size.Y = LayoutHeight) then
    begin
      if (Image.GetFormat in [1..3]) and (Size.X <= MaxTextureSize.X) and (Size.Y <= MaxTextureSize.Y) then
        CanvasSize := Size;
      Exit;
    end;
    if (Size.X < 1) or (Size.Y < 1) then
      raise Exception.Create('Invalid background dimensions');
    // Crop the native packed pixels once. Scaling the resulting texture lets
    // the sampler interpolate without quantizing the blended colors again.
    Region := ImageCropRect(Size.X, Size.Y, LayoutWidth, LayoutHeight, AlignBottom);
    Oversized := (Region.Width > MaxTextureSize.X) or (Region.Height > MaxTextureSize.Y);
    CanvasSize := Classes.Point(Region.Width, Region.Height);
    Bitmap := TGraphBufGR.Create(GameRenderer <> nil);
    if Image.GetFormat = 0 then
    begin
      if (Image.Header.AlphaMask = 0) and not Oversized then
        Bitmap.AllocateNative(Region.Width, Region.Height)
      else
        Bitmap.AllocateRgbaTight(Region.Width, Region.Height);
      Image.DecodeRawRegion(Bitmap.GetPixels, Bitmap.PitchBytes, Region.Left, Region.Top, Region.Width, Region.Height, not Oversized);
      Region := Classes.Rect(0, 0, Bitmap.Width, Bitmap.Height);
    end
    else
      Image.DecodeToGraphBuf(Bitmap, False);
    if Oversized then
    begin
      // The layout fits the renderer even when the source crop doesn't.
      // Filter expanded channels, never the individual bytes of packed 565.
      if (Region.Width <> Bitmap.Width) or (Region.Height <> Bitmap.Height) then
        Bitmap.Crop(Region);
      Bitmap.RescaleBilinearRgba(LayoutWidth, LayoutHeight);
      Region := Classes.Rect(0, 0, LayoutWidth, LayoutHeight);
      CanvasSize := Region.BottomRight;
    end;
    CropBackground(Bitmap, Region);
    Bounds := Classes.Rect(0, 0, LayoutWidth, LayoutHeight);
  end;

begin
  SourceGraph := nil;
  try
    LayoutSize := GetNormalGameLayoutSize;
    LayoutWidth := LayoutSize.X;
    LayoutHeight := LayoutSize.Y;
    ExtraWidth := LayoutWidth - 1024;
    LayoutExtraHeight := LayoutHeight - 768;
    ExtraHeight := LayoutExtraHeight;
    if ExtraHeight < 0 then
      ExtraHeight := 0;
    Quiet := False;
    ContentKey := ResourceKey;
    ContentExtraHeight := LayoutExtraHeight;
    Separator := Pos('?content-height=', ContentKey);
    if (Separator > 0)
        and TryStrToInt(Copy(ContentKey, Separator + Length('?content-height='), MaxInt), ContentHeight)
        and (ContentHeight > 0) then
    begin
      // The same dialogue artwork can be cached for different content heights.
      // Its frame and controls must reserve exactly the same HUD space.
      ContentKey := Copy(ContentKey, 1, Separator - 1);
      ContentExtraHeight := ContentHeight - 768;
    end;
    DialogueExpansion := MeasureDialogueExpansion(ContentExtraHeight + 768);
    HudWidth := LayoutWidth;
    HudHeight := LayoutHeight;
    HudKey := 'Bm.PanelMain2.' + GiResourceSuffix + 'BG';
    HudPrefix := HudKey + '?mobile-hud=';
    if Pos(HudPrefix, ResourceKey) = 1 then
    begin
      // Keep the compact HUD independent of whichever screen is active when it loads.
      HudDimensions := Copy(ResourceKey, Length(HudPrefix) + 1, MaxInt);
      Separator := Pos(',', HudDimensions);
      if (Separator > 0)
          and TryStrToInt(Copy(HudDimensions, 1, Separator - 1), HudWidth)
          and TryStrToInt(Copy(HudDimensions, Separator + 1, MaxInt), HudHeight)
          and (HudWidth >= 1024)
          and (HudWidth <= LayoutWidth)
          and (HudHeight >= 480)
          and (HudHeight <= LayoutHeight) then
        HudKey := ResourceKey;
    end;
    // Auto-positioned HUD images need a new bottom origin even at 1024px wide.
    if ((HudWidth <> 1024) or (HudHeight <> 768)) and (ResourceKey = HudKey) then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(HudWidth, SourceGraph.Height);
      Bitmap
          .DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height), Classes.Rect(430, 0, 593, 0));
      Bounds.Top := HudHeight - Bitmap.Height - 1;
    end
    else if ((ExtraWidth > 0) or (ExtraHeight > 0)) and (ResourceKey = 'Bm.FormMain2.2AnimMain') then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, Max(Cardinal(LayoutHeight), 768));
      Delta := (ExtraWidth div 2 div 3) * 3;
      if Cardinal(LayoutWidth) >= 1600 then
        Delta := Delta - 249;
      Remainder := ExtraHeight mod 3;
      if Remainder <> 0 then
        Remainder := 3 - Remainder;
      Bitmap.DrawNinePatch(
          0,
          0,
          Delta,
          0,
          SourceGraph,
          Classes.Rect(0, Remainder, 3, SourceGraph.Height),
          Classes.Rect(0, 0, 0, 765 - Remainder)
      );
      Bitmap.DrawNinePatch(
          Delta,
          0,
          0,
          0,
          SourceGraph,
          Classes.Rect(3, Remainder, SourceGraph.Width - 4, SourceGraph.Height),
          Classes.Rect(1005, 0, 0, 765 - Remainder)
      );
    end
    else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormGov2.' + GiResourceSuffix + 'TWin') then
    begin
      PrepareLayout;
      Delta := DialogueExpansion.Text;
      Remainder := DialogueExpansion.Choices;
      Bitmap.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta + Remainder);
      Bitmap.DrawNinePatch(
          0,
          0,
          Bitmap.Width,
          Delta + 530,
          SourceGraph,
          Classes.Rect(0, 0, SourceGraph.Width, 530),
          Classes.Rect(0, 380, 0, 147)
      );
      Bitmap.DrawNinePatch(
          0,
          Delta + 530,
          Bitmap.Width,
          Remainder + 90,
          SourceGraph,
          Classes.Rect(0, 530, SourceGraph.Width, SourceGraph.Height),
          Classes.Rect(0, 0, 0, 87)
      );
    end
    else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormGov2.' + GiResourceSuffix + 'TWinB') then
    begin
      PrepareLayout;
      Delta := DialogueExpansion.Choices;
      Bitmap.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta);
      Bitmap.DrawNinePatch(
          0,
          0,
          Bitmap.Width,
          Bitmap.Height,
          SourceGraph,
          Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height),
          Classes.Rect(0, 97, 0, 53)
      );
    end
    else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormInfo3.' + GiResourceSuffix + 'BG') then
    begin
      PrepareLayout;
      Delta := 3;
      Delta := (EnsureRange(ContentExtraHeight, 449 - SourceGraph.Height, 432) div Delta) * Delta;
      Bitmap.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta);
      Bitmap.DrawNinePatch(
          0,
          0,
          Bitmap.Width,
          Bitmap.Height,
          SourceGraph,
          Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height),
          Classes.Rect(0, 449, 0, 148)
      );
    end
    else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormShop2.2bg') then
    begin
      Delta := MeasureShopExpansion(LayoutWidth).Width;
      if Delta <> 0 then
      begin
        PrepareLayout;
        Bitmap.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height);
        Bitmap.DrawNinePatch(0, 0, Delta div 2 + 226, 34, SourceGraph, Classes.Rect(0, 0, 226, 34), Classes.Rect(225, 0, 0, 0));
        Bitmap.DrawNinePatch(Delta div 2 + 226, 0, 0, 34, SourceGraph, Classes.Rect(226, 0, 0, 34), Classes.Rect(326, 0, 213, 0));
        Bitmap.DrawNinePatch(0, 34, 0, 354, SourceGraph, Classes.Rect(0, 34, 0, 388), Classes.Rect(218, 0, 548, 0));
        Bitmap.DrawNinePatch(0, 388, Delta div 2 + 226, 0, SourceGraph, Classes.Rect(0, 388, 226, 0), Classes.Rect(225, 0, 0, 0));
        Bitmap.DrawNinePatch(Delta div 2 + 226, 388, 0, 0, SourceGraph, Classes.Rect(226, 388, 0, 0), Classes.Rect(326, 0, 213, 0));
      end;
    end
    else if (ExtraWidth > 0)
        and ((ResourceKey = 'Bm.FormShop2.2Fei')
            or (ResourceKey = 'Bm.FormShop2.2Gaal')
            or (ResourceKey = 'Bm.FormShop2.2Peleng')
            or (ResourceKey = 'Bm.FormShop2.2People')) then
    begin
      Delta := MeasureShopExpansion(LayoutWidth).Width;
      if Delta <> 0 then
      begin
        PrepareLayout;
        Bitmap.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height);
        Bitmap.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(121, 0, 483, 0));
      end;
    end
    else if (ExtraHeight > 0)
        and ((ResourceKey = 'Bm.FormOptions2.' + GiResourceSuffix + 'Left')
            or (ResourceKey = 'Bm.FormOptions2.' + GiResourceSuffix + 'Right')) then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(SourceGraph.Width, LayoutExtraHeight + SourceGraph.Height);
      Bitmap.DrawNinePatch(0, 0, 37, Bitmap.Height, SourceGraph, Classes.Rect(0, 0, 37, SourceGraph.Height), Classes.Rect(0, 324, 0, 338));
      Bitmap.DrawNinePatch(
          37,
          0,
          193,
          Bitmap.Height,
          SourceGraph,
          Classes.Rect(37, 0, 230, SourceGraph.Height),
          Classes.Rect(0, 280, 0, 375)
      );
      Bitmap.DrawNinePatch(
          230,
          0,
          513,
          Bitmap.Height,
          SourceGraph,
          Classes.Rect(230, 0, 743, SourceGraph.Height),
          Classes.Rect(0, 325, 0, 337)
      );
    end
    else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormGameSet2.' + GiResourceSuffix + 'Footer') then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
      Bitmap.DrawNinePatch(0, 0, ExtraWidth div 2 + 342, 0, SourceGraph, Classes.Rect(0, 0, 342, 0), Classes.Rect(341, 0, 0, 0));
      Bitmap.CopyRect32(Classes.Point(ExtraWidth div 2 + 342, 0), SourceGraph, Classes.Rect(342, 0, 682, SourceGraph.Height));
      Bitmap.DrawNinePatch(
          ExtraWidth div 2 + 682,
          0,
          ExtraWidth div 2 + 342,
          0,
          SourceGraph,
          Classes.Rect(682, 0, 0, 0),
          Classes.Rect(0, 0, 341, 0)
      );
    end
    else if (ResourceKey = 'Bm.FormIntro2.PanelTop') or (ResourceKey = 'Bm.FormEnd2.PanelTop') then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
      Bitmap.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(0, 0, 0, 0));
    end
    else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormIntro2.PanelBottom') then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
      Bitmap.DrawNinePatch(0, 0, ExtraWidth div 2 + 302, 0, SourceGraph, Classes.Rect(0, 0, 302, 0), Classes.Rect(301, 0, 0, 0));
      Bitmap.DrawNinePatch(ExtraWidth div 2 + 302, 0, 0, 0, SourceGraph, Classes.Rect(302, 0, 0, 0), Classes.Rect(420, 0, 301, 0));
    end
    else if ResourceKey = 'Bm.FormEnd2.PanelBottom' then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
      Bitmap.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(0, 0, 154, 0));
    end
    else if ((ExtraWidth > 0) or (ExtraHeight > 0)) and (ResourceKey = 'Bm.FormPQuest2.2Panel') then
    begin
      PrepareLayout;
      Bitmap.AllocateRgbaTight(LayoutWidth, LayoutHeight);
      Delta := 39 - ExtraWidth;
      if Delta < 0 then
        Delta := 0;
      Bitmap.DrawNinePatch(
          0,
          LayoutExtraHeight div 2 + 492,
          0,
          0,
          SourceGraph,
          Classes.Rect(Delta, 492, 0, 0),
          Classes.Rect(302 - Delta, 0, 760, 275)
      );
      Bitmap.DrawNinePatch(
          0,
          0,
          0,
          LayoutExtraHeight div 2 + 492,
          SourceGraph,
          Classes.Rect(Delta, 0, 0, 492),
          Classes.Rect(345 - Delta, 410, 717, 81)
      );
    end
    else if ((ExtraWidth > 0) or (ExtraHeight > 0))
        and (((FindTextOffsetW(ResourceKey, 'Bm.FormPQuest2.2S') = 0)
                and IsIntegerTextW(CopyWideStringUnchecked(ResourceKey, 18, Length(ResourceKey) - 17)))
            or ((FindTextOffsetW(ResourceKey, 'Bm.FormPQuest2.') = 0) and (FindTextOffsetW(ResourceKey, 'rescale') > 0))) then
    begin
      PrepareLayout;
      Delta := ExtraWidth - 39;
      if Delta < 0 then
        Delta := 0;
      Bitmap.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height + ExtraHeight);
      Bitmap.DrawNinePatch(0, 0, 0, ExtraHeight div 2 + 500, SourceGraph, Classes.Rect(0, 0, 0, 500), Classes.Rect(289, 385, 289, 114));
      Bitmap.DrawNinePatch(0, ExtraHeight div 2 + 500, 0, 0, SourceGraph, Classes.Rect(0, 500, 0, 0), Classes.Rect(289, 0, 289, 206));
    end
    else if (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'WBbg')
        or (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'CBbg')
        or (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'DestroyerBridgebg') then
    begin
      AlignBottom := False;
      ScaleBackground;
    end
    else
    begin
      AlignBottom := False;
      repeat
        if (ResourceKey = 'Bm.FormAbout2.Bg')
            or (ResourceKey = 'Bm.FormGameSet2.2bg')
            or (ResourceKey = 'Bm.FormOptions2.2Bg')
            or (ResourceKey = 'Bm.FormScore2.2bg')
            or (FindTextOffsetW(ResourceKey, 'Bm.City.') = 0)
            or ((FindTextOffsetW(ResourceKey, 'Bm.Gov.') = 0)
                and ((FindTextOffsetW(ResourceKey, 'MalocBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'MalocPirateBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'PelengBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'PelengPirateBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'PeopleBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'PeoplePirateBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'FeiBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'FeiPirateBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'GaalBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'GaalPirateBG') > 0)
                    or (FindTextOffsetW(ResourceKey, 'PirateBG') > 0))) then
          Break;
        if FindTextOffsetW(ResourceKey, 'Bm.FormRuins.') = 0 then
        begin
          if FindTextOffsetW(ResourceKey, 'BKbg') > 0 then
          begin
            AlignBottom := True;
            Break;
          end
          else if (FindTextOffsetW(ResourceKey, 'MCbg') > 0)
              or (FindTextOffsetW(ResourceKey, 'PBbg') > 0)
              or (FindTextOffsetW(ResourceKey, 'RCbg') > 0)
              or (FindTextOffsetW(ResourceKey, 'SBbg') > 0)
              or (FindTextOffsetW(ResourceKey, 'WBbg2') > 0)
              or ((FindTextOffsetW(ResourceKey, 'bg') > 0) and (FindTextOffsetW(ResourceKey, 'table') <= 0)) then
            Break;
        end;
        if FindTextOffsetW(ResourceKey, 'Bm.PlanetBG') = 0 then
        begin
          if (GetContentSize.X > 1024) or (GetContentSize.Y > 768) then
            Break;
        end;
        if FindTextOffsetW(ResourceKey, 'Bm.FormLoad2.Shutter') <> 0 then
          Exit;
        Quiet := True;
      until True;
      ScaleBackground;
    end;
    if SourceGraph <> nil then
    begin
      Bounds.Right := Bounds.Left + Bitmap.Width;
      Bounds.Bottom := Bounds.Top + Bitmap.Height;
    end;
    if (Bitmap <> nil) and not Quiet then
      LogGameMessage(gllDebug, 'resources', 'Rescaled GI image ' + ResourceKey);
  finally
    SourceGraph.Free;
  end;
end;

end.
