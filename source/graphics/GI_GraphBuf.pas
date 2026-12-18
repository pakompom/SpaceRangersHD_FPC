unit GI_GraphBuf;

{$I GameOptions.inc}

interface

uses
  EC_BlockPar,
  GI_Main,
  GI_MessageLoop,
  GR_GraphBuf,
  Types;

type

  TGraphBufGI = class;

  TGraphBufGI = class(TObjectGI)
  private
    Opacity: Byte;
    procedure DrawTiles16(Dest: TGraphBufGR; const Tiles, Clip: TRect);
  public
    GraphBuf: TGraphBufGR;
    ImageKindX: TImageKindXGI;
    ImageKindY: TImageKindYGI;
    HalfAlpha: Boolean;
    SourceHasPerPixelAlpha: Boolean;
    UsesExternalGraphBuf: Boolean;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI; UseTexture: Boolean);
    destructor Destroy; override;
    procedure SetImageKindX(Value: TImageKindXGI);
    procedure SetImageKindY(Value: TImageKindYGI);
    procedure SetHalfAlpha(Value: Boolean);
    procedure SetOpacity(Value: Byte);
    procedure ClearOwnedBuffer;
    procedure LoadBitmapPathAsRgba(const BitmapPath: WideString);
    procedure LoadBitmapPathAsRgb(const BitmapPath: WideString);
    function HitTestPixel(Point: TPoint): Boolean;
    function GetVisualCenter: TPoint;
    procedure LoadImageProperties(Block: TBlockParEC);
    procedure LoadScaledBitmapPathAsRgba(const BitmapPath: WideString);
    procedure LoadScaledGiPath(const GiPath: WideString);
    procedure BindExternalGraphBuf(Buffer: TGraphBufGR);
  end;

implementation

uses
  EC_Cache,
  EC_CacheBitmap,
  EC_CacheGI,
  GlobalsV,
  GR_Main,
  GR_DX,
  Classes;

constructor TGraphBufGI.Create(Owner: TObjectGI; UseTexture: Boolean);
begin
  inherited Create(Owner);
  GraphBuf := TGraphBufGR.Create(UseTexture);
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  HalfAlpha := False;
  Opacity := 255;
  UsesExternalGraphBuf := False;
end;

destructor TGraphBufGI.Destroy;
begin
  if not UsesExternalGraphBuf then
    GraphBuf.Free;
  GraphBuf := nil;
  inherited Destroy;
end;

procedure TGraphBufGI.SetImageKindX(Value: TImageKindXGI);
begin
  if ImageKindX <> Value then
  begin
    ImageKindX := Value;
    Invalidate;
  end;
end;

procedure TGraphBufGI.SetImageKindY(Value: TImageKindYGI);
begin
  if ImageKindY <> Value then
  begin
    ImageKindY := Value;
    Invalidate;
  end;
end;

procedure TGraphBufGI.Clear;
begin
  ImageKindX := ikxCenter;
  ImageKindY := ikyCenter;
  HalfAlpha := False;
  Opacity := 255;
  if UsesExternalGraphBuf then
  begin
    GraphBuf := nil;
    UsesExternalGraphBuf := False;
  end;
  if GraphBuf <> nil then
    GraphBuf.Clear;
  inherited Clear;
end;

procedure TGraphBufGI.SetHalfAlpha(Value: Boolean);
begin
  if HalfAlpha <> Value then
  begin
    HalfAlpha := Value;
    Invalidate;
  end;
end;

procedure TGraphBufGI.SetOpacity(Value: Byte);
begin
  if Opacity <> Value then
  begin
    Opacity := Value;
    Invalidate;
  end;
end;

procedure TGraphBufGI.ClearOwnedBuffer;
begin
  if not UsesExternalGraphBuf then
    GraphBuf.Clear;
end;

procedure TGraphBufGI.LoadBitmapPathAsRgba(const BitmapPath: WideString);
var
  Control: TCacheControlEC;
  Bitmap: TCBitmapEC;
begin
  Control := TCBitmapControlEC.Create;
  Control.SetCacheKey(BitmapPath);
  Bitmap := AcquireOrCreateBitmap(Control);
  try
    GraphBuf.AllocateRgba(Bitmap.Bitmap.Width, Bitmap.Bitmap.Height, Bitmap.Bitmap.PitchBytes);
    System.Move(Pointer(Bitmap.Bitmap.GetPixels)^, Pointer(GraphBuf.GetPixels)^, GraphBuf.PitchBytes * GraphBuf.Height);
  finally
    Control.Release;
  end;
  Control.Free;
  SourceHasPerPixelAlpha := True;
end;

procedure TGraphBufGI.LoadBitmapPathAsRgb(const BitmapPath: WideString);
var
  Control: TCacheControlEC;
  Bitmap: TCBitmapEC;
begin
  Control := TCBitmapControlEC.Create;
  Control.SetCacheKey(BitmapPath);
  Bitmap := AcquireOrCreateBitmap(Control);
  try
    GraphBuf.AllocateRgb(Bitmap.Bitmap.Width, Bitmap.Bitmap.Height, Bitmap.Bitmap.PitchBytes);
    System.Move(Pointer(Bitmap.Bitmap.GetPixels)^, Pointer(GraphBuf.GetPixels)^, GraphBuf.PitchBytes * GraphBuf.Height);
  finally
    Control.Release;
  end;
  Control.Free;
  SourceHasPerPixelAlpha := False;
end;

function TGraphBufGI.HitTestPixel(Point: TPoint): Boolean;
var
  Tiles, Clip: TRect;
  X, Y: Integer;
  Pixel: Word;
begin
  if (GraphBuf = nil) or not GraphBuf.HasPixels then
    Exit(False);
  Point := ScreenToLogicalPoint(Point);
  Clip := Classes.Rect(Point.X, Point.Y, Point.X + 1, Point.Y + 1);
  if not ImageTileBounds(HitTestBounds, Clip, GraphBuf.Width, GraphBuf.Height, ImageKindX, ImageKindY, Tiles) then
    Exit(False);
  X := Point.X - Tiles.Left;
  Y := Point.Y - Tiles.Top;
  if (X < 0) or (Y < 0) or (X >= GraphBuf.Width) or (Y >= GraphBuf.Height) then
    Exit(False);
  if SourceHasPerPixelAlpha and (GraphBuf.BytesPerPixel = 4) then
    // Match the old rounded per-pixel alpha when picking a fading ship.
    Exit((GraphBuf.GetPixel32(X, Y) shr 24) * Opacity >= 128);
  Pixel := 0;
  Clip := Classes.Rect(0, 0, 1, 1);
  DrawBitmapTo565(@Pixel, SizeOf(Pixel), -X, -Y, GraphBuf, Clip, HalfAlpha);
  Result := Pixel <> 0;
end;

procedure TGraphBufGI.DrawTiles16(Dest: TGraphBufGR; const Tiles, Clip: TRect);
var
  X, Y: Integer;
begin
  Y := Tiles.Top;
  while Y < Tiles.Bottom do
  begin
    X := Tiles.Left;
    while X < Tiles.Right do
    begin
      DrawBitmapTo565(Dest.GetPixels, Dest.PitchBytes, X, Y, GraphBuf, Clip, HalfAlpha);
      Inc(X, GraphBuf.Width);
    end;
    Inc(Y, GraphBuf.Height);
  end;
end;

function TGraphBufGI.GetVisualCenter: TPoint;
var
  Buffer: TGraphBufGR;
  Tiles, Clip: TRect;
begin
  Clip := Classes.Rect(0, 0, HitTestBounds.Right - HitTestBounds.Left, HitTestBounds.Bottom - HitTestBounds.Top);
  if not ImageTileBounds(Clip, Clip, GraphBuf.Width, GraphBuf.Height, ImageKindX, ImageKindY, Tiles) then
    Exit(Classes.Point(0, 0));
  Buffer := TGraphBufGR.Create(False);
  try
    Buffer.AllocateNative(Clip.Right, Clip.Bottom);
    Buffer.ClearPixels;
    DrawTiles16(Buffer, Tiles, Clip);
    Result := Buffer.GetPixelCentroid;
  finally
    Buffer.Free;
  end;
end;

procedure TGraphBufGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TGraphBufGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
end;

procedure TGraphBufGI.LoadImageProperties(Block: TBlockParEC);
begin
  if Block.CountParams('HalfAlpha') > 0 then
    SetHalfAlpha(ParseEnabledNameGI(Block.GetParam('HalfAlpha')));
  if Block.CountParams('CacheRGBA') > 0 then
    LoadScaledBitmapPathAsRgba(Block.GetParam('CacheRGBA'))
  else if Block.CountParams('CacheGI') > 0 then
    LoadScaledGiPath(Block.GetParam('CacheGI'));
end;

procedure TGraphBufGI.LoadScaledBitmapPathAsRgba(const BitmapPath: WideString);
begin
  LoadBitmapPathAsRgba(BitmapPath);
  if GraphBuf.Width * ClientSize.Y >= GraphBuf.Height * ClientSize.X then
    GraphBuf.RescaleBilinearRgba(ClientSize.X, Round(ClientSize.X / Cardinal(GraphBuf.Width) * Cardinal(GraphBuf.Height)))
  else
    GraphBuf.RescaleBilinearRgba(Round(ClientSize.Y / Cardinal(GraphBuf.Height) * Cardinal(GraphBuf.Width)), ClientSize.Y);
end;

procedure TGraphBufGI.LoadScaledGiPath(const GiPath: WideString);
var
  Control: TCacheControlEC;
  Image: TCGiEC;
begin
  SourceHasPerPixelAlpha := True;
  Control := TCGiControlEC.Create;
  Control.SetCacheKey(GiPath);
  Image := AcquireCachedGi(Control);
  try
    Image.DecodeToGraphBuf(GraphBuf);
  finally
    Control.Release;
  end;
  Control.Free;
  if GraphBuf.Width * ClientSize.Y >= GraphBuf.Height * ClientSize.X then
    GraphBuf.Rescale(ClientSize.X, Round(ClientSize.X / Cardinal(GraphBuf.Width) * Cardinal(GraphBuf.Height)))
  else
    GraphBuf.Rescale(Round(ClientSize.Y / Cardinal(GraphBuf.Height) * Cardinal(GraphBuf.Width)), ClientSize.Y);
end;

procedure TGraphBufGI.Draw(ClipRect: TRect);
var
  Tiles: TRect;
  Width, Height, X, Y: Integer;
begin
  // A texture-backed buffer need not be locked just to check its availability.
  // A write lock here dirties unchanged snapshots on every draw.
  if (GraphBuf = nil) or not GraphBuf.HasPixels then
    Exit;
  Width := GraphBuf.Width;
  Height := GraphBuf.Height;
  if GraphBuf.ScreenSnapshotSize.X > 0 then
  begin
    Width := GraphBuf.ScreenSnapshotSize.X;
    Height := GraphBuf.ScreenSnapshotSize.Y;
  end;
  if not ImageTileBounds(HitTestBounds, ClipRect, Width, Height, ImageKindX, ImageKindY, Tiles) then
    Exit;
  Y := Tiles.Top;
  while Y < Tiles.Bottom do
  begin
    X := Tiles.Left;
    while X < Tiles.Right do
    begin
      DrawTextureSized(
          GraphBuf.GetTexture,
          X,
          Y,
          GraphBuf.ScreenSnapshotSize.X,
          GraphBuf.ScreenSnapshotSize.Y,
          Opacity shr Ord(HalfAlpha),
          RgbWhite,
          @ClipRect,
          False
      );
      Inc(X, Width);
    end;
    Inc(Y, Height);
  end;
end;

procedure TGraphBufGI.BindExternalGraphBuf(Buffer: TGraphBufGR);
begin
  if (GraphBuf <> nil) and not UsesExternalGraphBuf then
  begin
    GraphBuf.Free;
    GraphBuf := nil;
  end;
  GraphBuf := Buffer;
  UsesExternalGraphBuf := True;
end;

end.
