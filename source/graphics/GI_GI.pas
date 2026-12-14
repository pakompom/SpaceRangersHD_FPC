unit GI_GI;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheGI,
  GI_Main,
  GI_MessageLoop,
  GR_GraphBuf,
  Types;

type

  TgiGI = class;

  TgiGI = class(TObjectGI)
    ImageCache: TCGiControlEC;
    ImageKindX: TImageKindXGI;
    ImageKindY: TImageKindYGI;
    Alpha: Byte;
    HardwareMirrorHorizontal: Boolean;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetImagePath(const ImagePath: WideString);
    function GetImagePath: WideString;
    function GetContentSize: TPoint;
    function GetContentOrigin: TPoint;
    procedure SetImageKindX(Value: TImageKindXGI);
    procedure SetImageKindY(Value: TImageKindYGI);
    procedure SetAlpha(Value: Byte);
    function HitTestPixel(Point: TPoint): Boolean;
    function GetVisualCenter: TPoint;
    procedure LoadImageProperties(Block: TBlockParEC);
    procedure SetHardwareMirrorHorizontal(Value: Boolean);
  end;

procedure LoadGiByPathIntoGraphBuf(const GiPath: WideString; Destination: TGraphBufGR);

implementation

uses
  EC_Cache,
  GR_Main,
  GR_DX,
  GlobalsV;

constructor TgiGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCGiControlEC.Create;
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  Alpha := 255;
end;

destructor TgiGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TgiGI.Clear;
begin
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  inherited Clear;
end;

procedure TgiGI.SetImagePath(const ImagePath: WideString);
begin
  if ImageCache.CacheKey <> ImagePath then
  begin
    Invalidate;
    ImageCache.SetCacheKey(ImagePath);
  end;
end;

function TgiGI.GetImagePath: WideString;
begin
  Result := ImageCache.CacheKey;
end;

function TgiGI.GetContentSize: TPoint;
var
  Image: TCGiEC;
begin
  Image := AcquireCachedGi(ImageCache);
  try
    Result := Image.Image.GetContentSize;
  finally
    ImageCache.Release;
  end;
end;

function TgiGI.GetContentOrigin: TPoint;
var
  Image: TCGiEC;
  Bounds: TRect;
begin
  Image := AcquireCachedGi(ImageCache);
  try
    Bounds := Image.Image.GetBoundsRect;
    Result := Bounds.TopLeft;
  finally
    ImageCache.Release;
  end;
end;

procedure TgiGI.SetImageKindX(Value: TImageKindXGI);
begin
  if ImageKindX <> Value then
  begin
    ImageKindX := Value;
    Invalidate;
  end;
end;

procedure TgiGI.SetImageKindY(Value: TImageKindYGI);
begin
  if ImageKindY <> Value then
  begin
    ImageKindY := Value;
    Invalidate;
  end;
end;

procedure TgiGI.SetAlpha(Value: Byte);
begin
  if Alpha <> Value then
  begin
    Alpha := Value;
    Invalidate;
  end;
end;

function TgiGI.HitTestPixel(Point: TPoint): Boolean;
var
  Image: TCGiEC;
  Tiles: TRect;
  Size: TPoint;
  Clip: TRect;
begin
  Point := ScreenToLogicalPoint(Point);
  Clip := Classes.Rect(Point.X, Point.Y, Point.X + 1, Point.Y + 1);
  Image := AcquireCachedGi(ImageCache);
  try
    Size := Image.Image.GetContentSize;
    if not ImageTileBounds(HitTestBounds, Clip, Size.X, Size.Y, ImageKindX, ImageKindY, Tiles) then
      Exit(False);
    Result := Image.Image.HitTest16(Point.X - Tiles.Left, Point.Y - Tiles.Top);
  finally
    ImageCache.Release;
  end;
end;

function TgiGI.GetVisualCenter: TPoint;
var
  Buffer: TGraphBufGR;
  Image: TCGiEC;
  Tiles: TRect;
  Width, Height, X, Y: Integer;
  Clip: TRect;
begin
  Result := Classes.Point(0, 0);
  Clip := Classes.Rect(0, 0, HitTestBounds.Right - HitTestBounds.Left, HitTestBounds.Bottom - HitTestBounds.Top);
  Buffer := nil;
  try
    Image := AcquireCachedGi(ImageCache);
    try
      Width := Image.Image.GetContentSize.X;
      Height := Image.Image.GetContentSize.Y;
      if not ImageTileBounds(Clip, Clip, Width, Height, ImageKindX, ImageKindY, Tiles) then
        Exit;
      Buffer := TGraphBufGR.Create(False);
      Buffer.AllocateNative(Clip.Right, Clip.Bottom);
      Buffer.ClearPixels;
      Y := Tiles.Top;
      while Y < Tiles.Bottom do
      begin
        X := Tiles.Left;
        while X < Tiles.Right do
        begin
          Image.Image.DrawToGraphBuf(Buffer, X, Y, Clip, 0, 255);
          Inc(X, Width);
        end;
        Inc(Y, Height);
      end;
    finally
      ImageCache.Release;
    end;
    Result := Buffer.GetPixelCentroid;
  finally
    Buffer.Free;
  end;
end;

procedure TgiGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TgiGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
end;

procedure TgiGI.LoadImageProperties(Block: TBlockParEC);
begin
  ImageCache.SetCacheKey(Block.GetParam('Image'));
  if Block.CountParams('KindX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('KindX')));
  if Block.CountParams('KindY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('KindY')));
  if Block.CountParams('AlignX') > 0 then
    SetImageKindX(ParseImageKindXName(Block.GetParam('AlignX')));
  if Block.CountParams('AlignY') > 0 then
    SetImageKindY(ParseImageKindYName(Block.GetParam('AlignY')));
end;

procedure TgiGI.SetHardwareMirrorHorizontal(Value: Boolean);
begin
  HardwareMirrorHorizontal := Value;
end;

procedure TgiGI.Draw(ClipRect: TRect);
var
  Image: TCGiEC;
  Tiles: TRect;
  Width, Height, X, Y: Integer;
begin
  Image := AcquireCachedGi(ImageCache);
  try
    Width := Image.Image.GetContentSize.X;
    Height := Image.Image.GetContentSize.Y;
    if not ImageTileBounds(HitTestBounds, ClipRect, Width, Height, ImageKindX, ImageKindY, Tiles) then
      Exit;
    Y := Tiles.Top;
    while Y < Tiles.Bottom do
    begin
      X := Tiles.Left;
      while X < Tiles.Right do
      begin
        if HardwareRenderingEnabled then
          Image.Draw(X, Y, Alpha, ClipRect, HardwareMirrorHorizontal)
        else
          Image.Image.DrawToGraphBuf(ScreenRenderBuffer, X, Y, ClipRect, 0, Alpha);
        Inc(X, Width);
      end;
      Inc(Y, Height);
    end;
  finally
    ImageCache.Release;
  end;
end;

procedure TgiGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

procedure LoadGiByPathIntoGraphBuf(const GiPath: WideString; Destination: TGraphBufGR);
var
  Control: TCacheControlEC;
  Image: TCGiEC;
begin
  Control := TCGiControlEC.Create;
  Control.SetCacheKey(GiPath);
  Image := AcquireCachedGi(Control);
  try
    Image.Image.DecodeToGraphBuf(Destination, False);
  finally
    Control.Release;
  end;
  Control.Free;
end;

end.
