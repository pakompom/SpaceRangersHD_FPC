unit EC_CacheAlphaBitmap;

{$I GameOptions.inc}

interface

uses
  Types,
  Classes,
  EC_Buf,
  EC_Cache,
  GR_DX,
  GR_GraphBuf,
  GameGraphics;

type

  TCAlphaBitmapControlEC = class;

  TCAlphaBitmapEC = class;

  TCAlphaBitmapControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCAlphaBitmapEC = class(TCacheDataEC)
    TransBuf16: Pointer;
    TransAlphaBuf16: Pointer;
    AlphaBuf: Pointer;
    PixelSize: TPoint;
    SurfaceCache: TTextureGR;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
    procedure Draw16(Dest: Pointer; Pitch: Integer; X: Integer; Y: Integer; Clip: TRect);
    procedure DecodeToGraphBuf(Buffer: TGraphBufGR);
    function GetTexture: IGameImage;
  end;

function AcquireOrCreateAlphaBitmap(Control: TCacheControlEC): TCAlphaBitmapEC;

implementation

uses
  SysUtils,
  EC_Mem,
  GR_Main;

procedure TCAlphaBitmapControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCAlphaBitmapEC);
end;

function TCAlphaBitmapControlEC.CreateData: TCacheDataEC;
begin
  Result := TCAlphaBitmapEC.Create;
end;

function AcquireOrCreateAlphaBitmap(Control: TCacheControlEC): TCAlphaBitmapEC;
begin
  Result := Control.AcquireDataFromConfig(TCAlphaBitmapEC) as TCAlphaBitmapEC;
end;

function TCAlphaBitmapControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireOrCreateAlphaBitmap(Self);
end;

constructor TCAlphaBitmapEC.Create;
begin
  SurfaceCache := nil;
  inherited Create;
end;

destructor TCAlphaBitmapEC.Destroy;
begin
  if TransBuf16 <> nil then
  begin
    FreeEC(TransBuf16);
    TransBuf16 := nil;
  end;
  if TransAlphaBuf16 <> nil then
  begin
    FreeEC(TransAlphaBuf16);
    TransAlphaBuf16 := nil;
  end;
  if AlphaBuf <> nil then
  begin
    FreeEC(AlphaBuf);
    AlphaBuf := nil;
  end;
  if SurfaceCache <> nil then
  begin
    FreeTextureCache(SurfaceCache);
    SurfaceCache := nil;
  end;
  inherited Destroy;
end;

procedure TCAlphaBitmapEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
var
  Bitmap: TGraphBufGR;
  ByteCount: Cardinal;
begin
  Bitmap := TGraphBufGR.Create(False);
  Bitmap.LoadImageRgba(SourceBuffer);
  ResidentBytes := 0;
  ByteCount := Ex_OKGR_TransBuf_BuildFromRGBA_16(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, nil);
  if ByteCount < 1 then
    raise Exception.Create('TCAlphaBitmapEC.Load. Error load file.');
  TransBuf16 := AllocEC(ByteCount);
  Ex_OKGR_TransBuf_BuildFromRGBA_16(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, TransBuf16);
  Inc(ResidentBytes, ByteCount);
  ByteCount := Ex_OKGR_TransAlphaBuf_BuildFromRGBA_16(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, nil);
  if ByteCount < 1 then
    raise Exception.Create('TCAlphaBitmapEC.Load. Error load file.');
  TransAlphaBuf16 := AllocEC(ByteCount);
  Ex_OKGR_TransAlphaBuf_BuildFromRGBA_16(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, TransAlphaBuf16);
  Inc(ResidentBytes, ByteCount);
  ByteCount := Ex_OKGR_AlphaBuf_BuildFromRGBA(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, nil);
  if ByteCount < 1 then
    raise Exception.Create('TCAlphaBitmapEC.Load. Error load file.');
  AlphaBuf := AllocEC(ByteCount);
  Ex_OKGR_AlphaBuf_BuildFromRGBA(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Width, Bitmap.Height, AlphaBuf);
  Inc(ResidentBytes, ByteCount);
  PixelSize.X := Bitmap.Width;
  PixelSize.Y := Bitmap.Height;
  Bitmap.Free;
end;

procedure TCAlphaBitmapEC.Draw16(Dest: Pointer; Pitch, X, Y: Integer; Clip: TRect);
var
  InclusiveClip: TRect;
begin
  InclusiveClip.Left := Clip.Left;
  InclusiveClip.Top := Clip.Top;
  InclusiveClip.Right := Clip.Right - 1;
  InclusiveClip.Bottom := Clip.Bottom - 1;
  Ex_OKGR_AlphaBuf_DrawClip_16(Dest, Pitch, X, Y, AlphaBuf, InclusiveClip);
  Ex_OKGR_TransAlphaBuf_DrawClip_WORD(Dest, Pitch, X, Y, TransAlphaBuf16, InclusiveClip);
  Ex_OKGR_TransBuf_DrawClip_WORD(Dest, Pitch, X, Y, TransBuf16, InclusiveClip);
end;

procedure TCAlphaBitmapEC.DecodeToGraphBuf(Buffer: TGraphBufGR);
begin
  Buffer.AllocateRgbaTight(PixelSize.X, PixelSize.Y);
  Buffer.ClearPixels;
  Ex_OKGR_AlphaBuf_Draw_RGBA(Buffer.GetPixels, Buffer.PitchBytes, AlphaBuf);
  Ex_OKGR_TransAlphaBuf_Draw_RGBA(Buffer.GetPixels, Buffer.PitchBytes, TransAlphaBuf16);
  Ex_OKGR_TransBuf_Draw_RGBA(Buffer.GetPixels, Buffer.PitchBytes, TransBuf16);
end;

function TCAlphaBitmapEC.GetTexture: IGameImage;
var
  Buffer: TGraphBufGR;
begin
  if SurfaceCache = nil then
    SurfaceCache := CreateTextureCache;
  Result := SurfaceCache.GetSurface(0);
  if (Result <> nil) or (GameRenderer = nil) then
    Exit;
  Buffer := TGraphBufGR.Create(True);
  try
    DecodeToGraphBuf(Buffer);
    Result := Buffer.GetTexture;
    SurfaceCache.SetSurface(Result, 0);
  finally
    Buffer.Free;
  end;
end;

end.
