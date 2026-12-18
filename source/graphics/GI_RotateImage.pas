unit GI_RotateImage;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_CacheTBitmap,
  GR_DX,
  EC_BlockPar,
  GI_MessageLoop,
  Types;

type

  TRotateImageGI = class;

  TRotateImageGI = class(TObjectGI)
    ImageCache: TCTBitmapControlEC;
    Angle: Byte;
    procedure Clear; override;
    function BoundsAt(const Position: TPoint): TRect;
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
  GR_Native,
  GI_Main,
  GlobalsV;

constructor TRotateImageGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCTBitmapControlEC.Create;
end;

destructor TRotateImageGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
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

function TRotateImageGI.BoundsAt(const Position: TPoint): TRect;
begin
  if not RotatedImageBounds(ClientSize.X, ClientSize.Y, OriginPoint.X, OriginPoint.Y, Angle, Result) then
    Exit(Classes.Rect(0, 0, 0, 0));
  Inc(Result.Left, Position.X);
  Inc(Result.Right, Position.X);
  Inc(Result.Top, Position.Y);
  Inc(Result.Bottom, Position.Y);
end;

procedure TRotateImageGI.UpdateHitTestBounds;
begin
  HitTestBounds := BoundsAt(AbsolutePosition);
end;

function TRotateImageGI.GetLocalBounds: TRect;
begin
  Result := BoundsAt(LocalPosition);
end;

procedure TRotateImageGI.SetImage(Path: WideString; ImageSize: TPoint);
begin
  ImageCache.SetCacheKey(Path);
  SetSize(ImageSize);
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
end;

end.
