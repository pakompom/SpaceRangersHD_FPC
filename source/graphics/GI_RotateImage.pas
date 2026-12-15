unit GI_RotateImage;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_CacheTBitmap,
  GR_DX,
  EC_BlockPar,
  EC_CacheRotateBuf,
  GI_MessageLoop,
  Types;

type

  TRotateImageGI = class;

  TRotateImageGI = class(TObjectGI)
    ImageCache: TCTBitmapControlEC;
    RotationCache: TCRotateBufControlEC;
    Angle: Byte;
    procedure Clear; override;
    procedure UpdateHitTestBounds; override;
    function GetLocalBounds: TRect; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetAngle(Value: Byte);
    procedure SetImage(Path: WideString; ImageSize: TPoint);
  end;

implementation

uses
  SysUtils,
  GR_Main,
  GI_Main,
  GlobalsV;

constructor TRotateImageGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCTBitmapControlEC.Create;
  RotationCache := TCRotateBufControlEC.Create;
end;

destructor TRotateImageGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  RotationCache.Free;
  RotationCache := nil;
  inherited Destroy;
end;

procedure TRotateImageGI.Clear;
begin
  Angle := 0;
  inherited Clear;
end;

procedure TRotateImageGI.SetAngle(Value: Byte);
begin
  if Value = Angle then
    Exit;
  if not Active then
    Angle := Value
  else
  begin
    Invalidate;
    Angle := Value;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
  end;
end;

procedure TRotateImageGI.UpdateHitTestBounds;
var
  Rotation: TCRotateBufEC;
begin
  if RotationCache.HasEmptyCacheKey then
    Exit;
  Rotation := AcquireOrCreateRotateBuf(RotationCache);
  try
    Ex_OKGR_RotateBuf_Size(AbsolutePosition.X, AbsolutePosition.Y, Angle, Rotation.Buffer, HitTestBounds);
    Inc(HitTestBounds.Right);
    Inc(HitTestBounds.Bottom);
  finally
    RotationCache.Release;
  end;
end;

function TRotateImageGI.GetLocalBounds: TRect;
var
  Rotation: TCRotateBufEC;
begin
  if RotationCache.HasEmptyCacheKey then
    Exit;
  Rotation := AcquireOrCreateRotateBuf(RotationCache);
  try
    Ex_OKGR_RotateBuf_Size(LocalPosition.X, LocalPosition.Y, Angle, Rotation.Buffer, Result);
    Inc(Result.Right);
    Inc(Result.Bottom);
  finally
    RotationCache.Release;
  end;
end;

procedure TRotateImageGI.SetImage(Path: WideString; ImageSize: TPoint);
var
  Bitmap: TCTBitmapEC;
begin
  ImageCache.SetCacheKey(Path);
  Bitmap := AcquireCachedTransBitmap(ImageCache);
  try
    RotationCache.SetCacheKey(
        IntToStr(ImageSize.X)
            + ','
            + IntToStr(ImageSize.Y)
            + ','
            + IntToStr(Cardinal(Bitmap.Bitmap.Width))
            + ','
            + IntToStr(Cardinal(Bitmap.Bitmap.Height))
            + ','
            + IntToStr(OriginPoint.X)
            + ','
            + IntToStr(OriginPoint.Y)
    );
    SetSize(ImageSize);
  finally
    ImageCache.Release;
  end;
end;

procedure TRotateImageGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  if (Block.CountParams('Image') > 0) and (Block.CountParams('Size') > 0) then
    SetImage(Block.GetParam('Image'), GetPointGI(Block.GetParam('Size')));
  if Block.CountParams('Angle') > 0 then
    Angle := StrToInt(Block.GetParam('Angle'));
end;

procedure TRotateImageGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  Angle := 1;
  SetAngle(0);
  SetImage(Block.GetParam('Image'), GetPointGI(Block.GetParam('Size')));
  if Block.CountParams('Angle') > 0 then
    Angle := StrToInt(Block.GetParam('Angle'));
end;

procedure TRotateImageGI.Draw(ClipRect: TRect);
var
  Bitmap: TCTBitmapEC;
begin
  Bitmap := AcquireCachedTransBitmap(ImageCache);
  try
    DrawRotatedTexture(Bitmap.Bitmap.GetTexture, AbsolutePosition, ClientSize, OriginPoint, Angle, 255, ClipRect);
  finally
    ImageCache.Release;
  end;
end;

procedure TRotateImageGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
  RotationCache.QueueLoadIfMissing(PendingLoads);
end;

end.
