unit GI_AlphaImage;

{$I GameOptions.inc}

interface

uses
  GI_SimpleImage,
  Types;

type
  TAlphaImageGI = class(TSimpleImageGI)
    procedure SetImagePath(const ImagePath: WideString); override;
    function HitTestPixel(Point: TPoint): Boolean;
  end;

implementation

uses
  Classes,
  EC_CacheBitmap,
  GR_GraphBuf,
  GR_Main,
  GI_Main;

procedure TAlphaImageGI.SetImagePath(const ImagePath: WideString);
begin
  inherited SetImagePath(ImagePath + AlphaImagePathSuffix);
end;

function TAlphaImageGI.HitTestPixel(Point: TPoint): Boolean;
var
  Bitmap: TGraphBufGR;
  Tiles, Clip: TRect;
  Pixel: Word;
begin
  Point := ScreenToLogicalPoint(Point);
  Clip := Classes.Rect(Point.X, Point.Y, Point.X + 1, Point.Y + 1);
  Bitmap := AcquireOrCreateBitmap(ImageCache).Bitmap;
  try
    if not ImageTileBounds(HitTestBounds, Clip, Bitmap.Width, Bitmap.Height, ImageKindX, ImageKindY, Tiles) then
      Exit(False);
    Pixel := 0;
    // The game tests the color over black, including the effect of partial alpha.
    DrawBitmapTo565(@Pixel, SizeOf(Pixel), Tiles.Left - Point.X, Tiles.Top - Point.Y, Bitmap, Classes.Rect(0, 0, 1, 1));
  finally
    ImageCache.Release;
  end;
  Result := Pixel <> 0;
end;

end.
