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
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetImagePath(const ImagePath: WideString); virtual;
    procedure LoadImageProperties(Block: TBlockParEC);
    function GetContentSize: TPoint;
    procedure SetImageKindX(Value: TImageKindXGI);
    procedure SetImageKindY(Value: TImageKindYGI);
    procedure SetHalfAlpha(Value: Boolean);
  end;

implementation

uses
  EC_Str,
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
  inherited Clear;
end;

procedure TSimpleImageGI.SetImagePath(const ImagePath: WideString);
begin
  if ImageCache.CacheKey = ImagePath then
    Exit;
  Invalidate;
  ImageCache.SetCacheKey(ImagePath);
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
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TSimpleImageGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
end;

procedure TSimpleImageGI.LoadImageProperties(Block: TBlockParEC);
var
  Text: WideString;
begin
  if Block.CountParams('Image') > 0 then
  begin
    SetImagePath(Block.GetParam('Image'));
    SetSize(GetContentSize);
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
  if Block.CountParams('HalfAlpha') > 0 then
    SetHalfAlpha(ParseEnabledNameGI(Block.GetParam('HalfAlpha')));
end;

procedure TSimpleImageGI.Draw(ClipRect: TRect);
var
  Bitmap: TCBitmapEC;
  Tiles: TRect;
begin
  Bitmap := AcquireOrCreateBitmap(ImageCache);
  try
    if ImageTileBounds(HitTestBounds, ClipRect, Bitmap.Bitmap.Width, Bitmap.Bitmap.Height, ImageKindX, ImageKindY, Tiles) then
      DrawTextureTiles(Bitmap.Bitmap.GetTexture, Tiles, ClipRect, 255 - (Ord(HalfAlpha) shl 7));
  finally
    ImageCache.Release;
  end;
end;

procedure TSimpleImageGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
