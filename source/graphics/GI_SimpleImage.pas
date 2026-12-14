unit GI_SimpleImage;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheBitmap,
  GI_Main,
  GI_MessageLoop,
  Types;

type

  TSimpleImageGI = class;

  TSimpleImageGI = class(TObjectGI)
    ImageCache: TCBitmapControlEC;
    ImageKindX: TImageKindXGI;
    ImageKindY: TImageKindYGI;
    HalfAlpha: Boolean;
    SourceRGBA: Boolean;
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
    procedure SetHalfAlpha(Value: Boolean);
  end;

implementation

uses
  EC_Str,
  EC_Mem,
  GlobalsV,
  GR_Main,
  GR_DX,
  SysUtils;

constructor TSimpleImageGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCBitmapControlEC.Create;
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  HalfAlpha := False;
end;

destructor TSimpleImageGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TSimpleImageGI.Clear;
begin
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  HalfAlpha := False;
  SourceRGBA := False;
  inherited Clear;
end;

procedure TSimpleImageGI.SetImagePath(const ImagePath: WideString);
begin
  Invalidate;
  ImageCache.SetCacheKey(ImagePath);
  if Length(ImagePath) >= 4 then
    SourceRGBA := Copy(ImagePath, Length(ImagePath) - 4 + 1, 4) = 'RGBA';
end;

function TSimpleImageGI.GetContentSize: TPoint;
var
  Bitmap: TCBitmapEC;
begin
  Bitmap := AcquireOrCreateBitmap(ImageCache);
  try
    Result := Classes.Point(Bitmap.Bitmap.Width, Bitmap.Bitmap.Height);
  finally
    ImageCache.Release;
  end;
end;

procedure TSimpleImageGI.SetImageKindX(Value: TImageKindXGI);
begin
  if ImageKindX <> Value then
  begin
    ImageKindX := Value;
    Invalidate;
  end;
end;

procedure TSimpleImageGI.SetImageKindY(Value: TImageKindYGI);
begin
  if ImageKindY <> Value then
  begin
    ImageKindY := Value;
    Invalidate;
  end;
end;

procedure TSimpleImageGI.SetHalfAlpha(Value: Boolean);
begin
  if HalfAlpha <> Value then
  begin
    HalfAlpha := Value;
    Invalidate;
  end;
end;

procedure TSimpleImageGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
  Bitmap: TCBitmapEC;
  Text: WideString;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  if Block.CountParams('Image') > 0 then
  begin
    ImageCache.SetCacheKey(Block.GetParam('Image'));
    Bitmap := AcquireOrCreateBitmap(ImageCache);
    try
      SetSize(Classes.Point(Bitmap.Bitmap.Width, Bitmap.Bitmap.Height));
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
  if Block.CountParams('HalfAlpha') > 0 then
    SetHalfAlpha(ParseEnabledNameGI(Block.GetParam('HalfAlpha')));
end;

procedure TSimpleImageGI.LoadFromBlock(Block: TBlockParEC);
var
  Bitmap: TCBitmapEC;
  Text: WideString;
begin
  inherited LoadFromBlock(Block);
  ImageCache.SetCacheKey(Block.GetParam('Image'));
  Bitmap := AcquireOrCreateBitmap(ImageCache);
  try
    SetSize(Classes.Point(Bitmap.Bitmap.Width, Bitmap.Bitmap.Height));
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
  if Block.CountParams('HalfAlpha') > 0 then
    SetHalfAlpha(ParseEnabledNameGI(Block.GetParam('HalfAlpha')));
end;

procedure TSimpleImageGI.Draw(ClipRect: TRect);
var
  Bitmap: TCBitmapEC;
  Tiles: TRect;
  Width, Height, X, Y: Integer;
begin
  Bitmap := AcquireOrCreateBitmap(ImageCache);
  try
    Width := Bitmap.Bitmap.Width;
    Height := Bitmap.Bitmap.Height;
    if not ImageTileBounds(HitTestBounds, ClipRect, Width, Height, ImageKindX, ImageKindY, Tiles) then
      Exit;
    Y := Tiles.Top;
    while Y < Tiles.Bottom do
    begin
      X := Tiles.Left;
      while X < Tiles.Right do
      begin
        if HardwareRenderingEnabled then
          DrawTexture(Bitmap.Bitmap.GetTexture, X, Y, 255, RgbWhite, @ClipRect, False)
        else if SourceRGBA then
          DrawAlphaGraphBuffer16Clipped(ScreenRenderBuffer.GetPixels, ScreenRenderBuffer.PitchBytes, X, Y, Bitmap.Bitmap, ClipRect)
        else
          CopyGraphBuffer16Clipped(
              ScreenRenderBuffer.GetPixels,
              ScreenRenderBuffer.PitchBytes,
              X,
              Y,
              Bitmap.Bitmap,
              ClipRect,
              HalfAlpha,
              False
          );
        Inc(X, Width);
      end;
      Inc(Y, Height);
    end;
  finally
    ImageCache.Release;
  end;
end;

procedure TSimpleImageGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
