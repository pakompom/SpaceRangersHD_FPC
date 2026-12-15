unit GI_InfiniteImage;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheBitmap,
  GI_MessageLoop,
  Types;

type

  TInfiniteImageGI = class;

  TInfiniteImageGI = class(TObjectGI)
    ImageCache: TCBitmapControlEC;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetImagePath(Path: WideString);
    procedure LoadImageProperties(Block: TBlockParEC);
  end;

implementation

uses
  GR_DX,
  GlobalsV,
  Math,
  GR_Main,
  GI_Main,
  EC_Cache;

constructor TInfiniteImageGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageCache := TCBitmapControlEC.Create;
end;

destructor TInfiniteImageGI.Destroy;
begin
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TInfiniteImageGI.SetImagePath(Path: WideString);
begin
  SetSize(Classes.Point(2000000000, 2000000000));
  SetOrigin(Classes.Point(ClientSize.X div 2, ClientSize.Y div 2));
  ImageCache.SetCacheKey(Path);
end;

procedure TInfiniteImageGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TInfiniteImageGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
end;

procedure TInfiniteImageGI.LoadImageProperties(Block: TBlockParEC);
begin
  SetSize(Classes.Point(2000000000, 2000000000));
  SetOrigin(Classes.Point(ClientSize.X div 2, ClientSize.Y div 2));
  if Block.CountParams('Image') > 0 then
    SetImagePath(Block.GetParam('Image'));
end;

procedure TInfiniteImageGI.Draw(ClipRect: TRect);
var
  StartY, StartX: Integer;
  Image: TCBitmapEC;
  Width, Height: Integer;
begin
  Image := AcquireOrCreateBitmap(ImageCache);
  try
    Width := Image.Bitmap.Width;
    Height := Image.Bitmap.Height;
    if (Width <= 0) or (Height <= 0) then
      Exit;
    StartX := Floor((ClipRect.Left - AbsolutePosition.X) / Width) * Width + AbsolutePosition.X;
    StartY := Floor((ClipRect.Top - AbsolutePosition.Y) / Height) * Height + AbsolutePosition.Y;
    DrawTextureTiles(Image.Bitmap.GetTexture, Classes.Rect(StartX, StartY, ClipRect.Right, ClipRect.Bottom), ClipRect, 255);
  finally
    ImageCache.Release;
  end;
end;

procedure TInfiniteImageGI.QueueImageLoad(PendingLoads: TList);
begin
  ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
