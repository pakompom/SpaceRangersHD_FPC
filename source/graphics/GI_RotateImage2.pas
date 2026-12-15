unit GI_RotateImage2;

{$I GameOptions.inc}

interface

uses
  EC_BlockPar,
  EC_CacheBitmap,
  Classes,
  GR_DX,
  GI_MessageLoop,
  Types;

type

  TRotateImage2GI = class;

  TRotateImage2GI = class(TObjectGI)
    ImageCache: TCBitmapControlEC;
    SpriteSize, SpritePivot: TPoint;
    Angle: Byte;
    Alpha: Byte;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetAngle(Value: Byte);
    procedure SetAlpha(Value: Byte);
    procedure SetImage(Path: WideString; ImageSize: TPoint; Pivot: TPoint);
    procedure LoadImageProperties(Block: TBlockParEC);
  end;

implementation

uses
  GR_Main,
  EC_Struct,
  SysUtils,
  Math,
  GI_Main;

constructor TRotateImage2GI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCBitmapControlEC.Create;
  Angle := 0;
  Alpha := 255;
end;

destructor TRotateImage2GI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TRotateImage2GI.Clear;
begin
  Angle := 0;
  Alpha := 255;
  inherited Clear;
end;

procedure TRotateImage2GI.SetAngle(Value: Byte);
begin
  if Value <> Angle then
  begin
    Angle := Value;
    Invalidate;
  end;
end;

procedure TRotateImage2GI.SetAlpha(Value: Byte);
begin
  if Value <> Alpha then
  begin
    Alpha := Value;
    Invalidate;
  end;
end;

procedure TRotateImage2GI.SetImage(Path: WideString; ImageSize, Pivot: TPoint);
var
  Radius: Double;
begin
  ImageCache.SetCacheKey(Path + RgbaImagePathSuffix);
  SpriteSize := ImageSize;
  SpritePivot := Pivot;
  Radius := SquaredDistanceToPoint(Pivot, 0, 0);
  Radius := Max(Radius, SquaredDistanceToPoint(Pivot, ImageSize.X, ImageSize.Y));
  Radius := Max(Radius, SquaredDistanceToPoint(Pivot, ImageSize.X, 0));
  Radius := Max(Radius, SquaredDistanceToPoint(Pivot, 0, ImageSize.Y));
  Radius := Floor(Sqrt(Radius) * 2.0 + 2.0);
  SetSize(Classes.Point(Trunc(Radius), Trunc(Radius)));
  SetOrigin(Classes.Point(ClientSize.X div 2, ClientSize.Y div 2));
  Invalidate;
end;

procedure TRotateImage2GI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TRotateImage2GI.LoadFromBlock(Block: TBlockParEC);
begin
  Angle := 0;
  Alpha := 255;
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
end;

procedure TRotateImage2GI.LoadImageProperties(Block: TBlockParEC);
begin
  if (Block.CountParams('Image') > 0) and (Block.CountParams('Size') > 0) and (Block.CountParams('Sme') > 0) then
    SetImage(Block.GetParam('Image'), GetPointGI(Block.GetParam('Size')), GetPointGI(Block.GetParam('Sme')));
  if Block.CountParams('Angle') > 0 then
    SetAngle(StrToInt(Block.GetParam('Angle')));
  if Block.CountParams('Trans') > 0 then
    SetAlpha(StrToInt(Block.GetParam('Trans')));
end;

procedure TRotateImage2GI.Draw(ClipRect: TRect);
var
  Image: TCBitmapEC;
begin
  Image := AcquireOrCreateBitmap(ImageCache);
  try
    DrawRotatedTexture(Image.Bitmap.GetTexture, AbsolutePosition, SpriteSize, SpritePivot, Angle, Alpha, ClipRect);
  finally
    ImageCache.Release;
  end;
end;

procedure TRotateImage2GI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
