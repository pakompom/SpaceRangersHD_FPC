unit GI_AlphaImage;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheAlphaBitmap,
  GI_Main,
  GI_MessageLoop,
  Types;

type

  TAlphaImageGI = class;

  TAlphaImageGI = class(TObjectGI)
    ImageCache: TCAlphaBitmapControlEC;
    ImageKindX: TImageKindXGI;
    ImageKindY: TImageKindYGI;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetImagePath(const ImagePath: WideString);
    function GetContentSize: TPoint;
    procedure SetImageKindX(Value: TImageKindXGI);
    procedure SetImageKindY(Value: TImageKindYGI);
    function HitTestPixel(Point: TPoint): Boolean;
  end;

implementation

uses
  EC_Str,
  GlobalsV,
  GR_Main,
  GR_DX,
  GameGraphics,
  SysUtils;

constructor TAlphaImageGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCAlphaBitmapControlEC.Create;
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
end;

destructor TAlphaImageGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TAlphaImageGI.Clear;
begin
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  inherited Clear;
end;

procedure TAlphaImageGI.SetImagePath(const ImagePath: WideString);
begin
  if ImageCache.CacheKey <> ImagePath then
  begin
    Invalidate;
    ImageCache.SetCacheKey(ImagePath);
  end;
end;

function TAlphaImageGI.GetContentSize: TPoint;
var
  Bitmap: TCAlphaBitmapEC;
begin
  Bitmap := AcquireOrCreateAlphaBitmap(ImageCache);
  try
    Result := Bitmap.PixelSize;
  finally
    ImageCache.Release;
  end;
end;

procedure TAlphaImageGI.SetImageKindX(Value: TImageKindXGI);
begin
  if ImageKindX <> Value then
  begin
    ImageKindX := Value;
    Invalidate;
  end;
end;

procedure TAlphaImageGI.SetImageKindY(Value: TImageKindYGI);
begin
  if ImageKindY <> Value then
  begin
    ImageKindY := Value;
    Invalidate;
  end;
end;

function TAlphaImageGI.HitTestPixel(Point: TPoint): Boolean;
var
  Bitmap: TCAlphaBitmapEC;
  Tiles, Clip: TRect;
  Pixel: Word;
begin
  Point := ScreenToLogicalPoint(Point);
  Clip := Classes.Rect(Point.X, Point.Y, Point.X + 1, Point.Y + 1);
  Bitmap := AcquireOrCreateAlphaBitmap(ImageCache);
  try
    if not ImageTileBounds(HitTestBounds, Clip, Bitmap.PixelSize.X, Bitmap.PixelSize.Y, ImageKindX, ImageKindY, Tiles) then
      Exit(False);
    Pixel := 0;
    Bitmap.Draw16(@Pixel, SizeOf(Pixel), Tiles.Left - Point.X, Tiles.Top - Point.Y, Classes.Rect(0, 0, 1, 1));
  finally
    ImageCache.Release;
  end;
  Result := Pixel <> 0;
end;

procedure TAlphaImageGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
  Bitmap: TCAlphaBitmapEC;
  Text: WideString;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  if Block.CountParams('Image') > 0 then
  begin
    ImageCache.SetCacheKey(Block.GetParam('Image'));
    Bitmap := AcquireOrCreateAlphaBitmap(ImageCache);
    try
      SetSize(Bitmap.PixelSize);
    finally
      ImageCache.Release;
    end;
  end;
  if Block.CountParams('Size') > 0 then
  begin
    Text := Block.GetParam('Size');
    SetSize(Classes.Point(StrToInt(ExtractDelimitedPartW(Text, 0, ',')), StrToInt(ExtractDelimitedPartW(Text, 1, ','))));
  end;
  if Block.CountParams('KindX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('KindX')));
  if Block.CountParams('KindY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('KindY')));
  if Block.CountParams('AlignX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('AlignX')));
  if Block.CountParams('AlignY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('AlignY')));
end;

procedure TAlphaImageGI.LoadFromBlock(Block: TBlockParEC);
var
  Bitmap: TCAlphaBitmapEC;
  Text: WideString;
begin
  inherited LoadFromBlock(Block);
  ImageCache.SetCacheKey(Block.GetParam('Image'));
  Bitmap := AcquireOrCreateAlphaBitmap(ImageCache);
  try
    SetSize(Bitmap.PixelSize);
  finally
    ImageCache.Release;
  end;
  if Block.CountParams('Size') > 0 then
  begin
    Text := Block.GetParam('Size');
    SetSize(Classes.Point(StrToInt(ExtractDelimitedPartW(Text, 0, ',')), StrToInt(ExtractDelimitedPartW(Text, 1, ','))));
  end;
  if Block.CountParams('KindX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('KindX')));
  if Block.CountParams('KindY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('KindY')));
  if Block.CountParams('AlignX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('AlignX')));
  if Block.CountParams('AlignY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('AlignY')));
end;

procedure TAlphaImageGI.Draw(ClipRect: TRect);
var
  Bitmap: TCAlphaBitmapEC;
  Tiles: TRect;
  Texture: IGameImage;
  Width, Height, X, Y: Integer;
begin
  Bitmap := AcquireOrCreateAlphaBitmap(ImageCache);
  try
    Width := Bitmap.PixelSize.X;
    Height := Bitmap.PixelSize.Y;
    if not ImageTileBounds(HitTestBounds, ClipRect, Width, Height, ImageKindX, ImageKindY, Tiles) then
      Exit;
    if HardwareRenderingEnabled then
      Texture := Bitmap.GetTexture;
    Y := Tiles.Top;
    while Y < Tiles.Bottom do
    begin
      X := Tiles.Left;
      while X < Tiles.Right do
      begin
        if HardwareRenderingEnabled then
          DrawTexture(Texture, X, Y, 255, RgbWhite, @ClipRect, False)
        else
          Bitmap.Draw16(ScreenRenderBuffer.GetPixels, ScreenRenderBuffer.PitchBytes, X, Y, ClipRect);
        Inc(X, Width);
      end;
      Inc(Y, Height);
    end;
  finally
    ImageCache.Release;
  end;
end;

procedure TAlphaImageGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
