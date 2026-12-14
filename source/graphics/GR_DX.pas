unit GR_DX;

{$I GameOptions.inc}

interface

uses
  GameGraphics,
  Classes,
  Types;

const

  RgbWhite = $FFFFFF;

type

  TCircleTableGR = array[0..360] of Single;

  TLineAlphaTableGR = array[0..359] of Byte;

  TTextureGR = class
  private
    LastUseTick: Cardinal;
    Surfaces: array of IGameImage;
    ResidentBytes: UInt64;
  public
    destructor Destroy; override;
    procedure ReleaseSurfaces;
    function GetSurface(Index: Integer): IGameImage;
    procedure SetSurface(const Value: IGameImage; Index: Integer);
  end;

var
  TextureManagerDisabled: Boolean = False;
  TextureCacheLimit: Cardinal = 512 * 1024 * 1024;
  ResidentTextureBytes: UInt64 = 0;
  MaxTextureSize: TPoint;
  CircleCos: TCircleTableGR;

  CircleSin: TCircleTableGR;

  LineAlphaTable: TLineAlphaTableGR;

function CreateTextureCache: TTextureGR;

procedure FreeTextureCache(Cache: TTextureGR);

procedure ReleaseAllTextureSurfaces;

procedure EvictTextureCaches(Force: Boolean);

function GR_CreateTexture(Width, Height: Integer; Format: TGamePixelFormat): IGameImage;

function CreateTextureFromPixels(Width, Height: Integer; Format: TGamePixelFormat; Pixels: Pointer; PitchBytes: Integer): IGameImage;

function ScreenVertex(X, Y: Single; Color: Cardinal; U: Single = 0; V: Single = 0): TScreenVertexGR; inline;

procedure QueueDrawPoint(X: Integer; Y: Integer; Color: Cardinal; Alpha: Integer);

procedure FlushDrawPoints(ClipRect: PRect);

procedure DrawAlphaLine(X1: Integer; Y1: Integer; X2: Integer; Y2: Integer; Color: Cardinal; Alpha: Integer; ClipRect: PRect);

procedure DrawGradientLine(X1: Integer; Y1: Integer; Color1: Cardinal; X2: Integer; Y2: Integer; Color2: Cardinal; ClipRect: PRect);

procedure DrawAntialiasedLineDX(
    StartX: Integer;
    StartY: Integer;
    FinishX: Integer;
    FinishY: Integer;
    Color: Cardinal;
    Alpha: Integer;
    ClipRect: PRect
);

procedure DrawAnimatedLineDX(
    StartX: Integer;
    StartY: Integer;
    FinishX: Integer;
    FinishY: Integer;
    Color: Cardinal;
    Phase: Integer;
    ClipRect: PRect
);

procedure DrawColoredTriangle(
    X1: Integer;
    Y1: Integer;
    Color1: Cardinal;
    X2: Integer;
    Y2: Integer;
    Color2: Cardinal;
    X3: Integer;
    Y3: Integer;
    Color3: Cardinal;
    Filled: Boolean;
    ClipRect: PRect
);

procedure DrawColoredRect(
    X: Integer;
    Y: Integer;
    Width: Integer;
    Height: Integer;
    Color: Cardinal;
    Alpha: Integer;
    Filled: Boolean;
    ClipRect: PRect
);

procedure DrawAntialiasedCircle(X: Integer; Y: Integer; Radius: Integer; Color: Cardinal; Alpha: Integer; ClipRect: PRect);

procedure DrawCircle(X: Integer; Y: Integer; Radius: Integer; Color: Cardinal; Alpha: Integer; Mode: Integer; ClipRect: PRect);

procedure DrawTexture(
    Texture: IGameImage;
    X: Integer;
    Y: Integer;
    Alpha: Integer;
    Color: Cardinal;
    ClipRect: PRect;
    MirrorHorizontal: Boolean
);

procedure DrawTextureSized(
    Texture: IGameImage;
    X: Integer;
    Y: Integer;
    Width: Integer;
    Height: Integer;
    Alpha: Integer;
    Color: Cardinal;
    ClipRect: PRect;
    MirrorHorizontal: Boolean
);

function Color565ToArgb(Color: Cardinal): Cardinal;

function ColorWithAlpha(Color: Cardinal; Alpha: Cardinal): Cardinal;

implementation

uses
  GameSystem,
  GR_Main,
  Math;

var
  TextureCaches: TList;
  LastTextureEvictionTick: Cardinal;
  TextureIdleSeconds: Integer = 120;
  PendingPoints: array of TScreenVertexGR;
  PendingPointCount: Integer;

function CreateTextureCache: TTextureGR;
begin
  if TextureCaches = nil then
    TextureCaches := TList.Create;
  Result := TTextureGR.Create;
  TextureCaches.Add(Result);
end;

procedure FreeTextureCache(Cache: TTextureGR);
begin
  Cache.Free;
end;

destructor TTextureGR.Destroy;
begin
  if TextureCaches <> nil then
    TextureCaches.Remove(Self);
  ReleaseSurfaces;
  inherited Destroy;
end;

procedure TTextureGR.ReleaseSurfaces;
begin
  Surfaces := nil;
  Dec(ResidentTextureBytes, ResidentBytes);
  ResidentBytes := 0;
  LastUseTick := 0;
end;

procedure ReleaseAllTextureSurfaces;
var
  I: Integer;
begin
  if TextureCaches <> nil then
    for I := 0 to TextureCaches.Count - 1 do
      TTextureGR(TextureCaches[I]).ReleaseSurfaces;
end;

procedure EvictTextureCaches(Force: Boolean);
var
  I: Integer;
  Cache: TTextureGR;
  NowTick: Cardinal;
begin
  if (TextureCaches = nil) or (GameRenderer = nil) then
    Exit;
  if not Force and (ResidentTextureBytes < 256 * 1024 * 1024) and (TextureCacheLimit > 20 * 1024 * 1024) then
    Exit;
  NowTick := GameTickCount;
  if not Force and (NowTick - LastTextureEvictionTick < 10) then
    Exit;
  LastTextureEvictionTick := NowTick;
  for I := 0 to TextureCaches.Count - 1 do
  begin
    Cache := TTextureGR(TextureCaches[I]);
    if NowTick - Cache.LastUseTick > Cardinal(TextureIdleSeconds * 1000) then
      Cache.ReleaseSurfaces;
  end;
  if (TextureCacheLimit > 30 * 1024 * 1024) and (TextureIdleSeconds < 120) then
    Inc(TextureIdleSeconds, 10);
  if ((ResidentTextureBytes > 256 * 1024 * 1024) or (TextureCacheLimit < 20 * 1024 * 1024)) and (TextureIdleSeconds > 20) then
    Dec(TextureIdleSeconds, 10);
end;

function GR_CreateTexture(Width, Height: Integer; Format: TGamePixelFormat): IGameImage;
begin
  if GameRenderer = nil then
    Exit(nil);
  Result := GameRenderer.CreateTexture(Max(1, Width), Max(1, Height), Format);
end;

function RowBytes(Width: Integer; Format: TGamePixelFormat): Integer; inline;
begin
  if Format = pfRGB565 then
    Result := 2 * Width
  else
    Result := 4 * Width;
end;

function CreateTextureFromPixels(Width, Height: Integer; Format: TGamePixelFormat; Pixels: Pointer; PitchBytes: Integer): IGameImage;
var
  Y, Bytes: Integer;
  Locked: TGamePixels;
begin
  Result := GR_CreateTexture(Width, Height, Format);
  if Result = nil then
    Exit;
  Bytes := RowBytes(Width, Format);
  Result.Lock(Locked);
  try
    for Y := 0 to Height - 1 do
      Move((PByte(Pixels) + Y * PitchBytes)^, (PByte(Locked.Bits) + Y * Locked.Pitch)^, Bytes);
  finally
    Result.Unlock;
  end;
end;

function TTextureGR.GetSurface(Index: Integer): IGameImage;
begin
  if (Index < 0) or (Index >= Length(Surfaces)) then
    Exit(nil);
  LastUseTick := GameTickCount;
  Result := Surfaces[Index];
end;

function TextureBytes(const Texture: IGameImage): Cardinal;
begin
  if Texture = nil then
    Exit(0);
  Result := Texture.Pitch * Texture.Height;
end;

procedure TTextureGR.SetSurface(const Value: IGameImage; Index: Integer);
begin
  if Index < 0 then
    Index := Length(Surfaces);
  if Index >= Length(Surfaces) then
    SetLength(Surfaces, Index + 1);
  Dec(ResidentTextureBytes, ResidentBytes);
  Dec(ResidentBytes, TextureBytes(Surfaces[Index]));
  Surfaces[Index] := Value;
  Inc(ResidentBytes, TextureBytes(Value));
  Inc(ResidentTextureBytes, ResidentBytes);
  LastUseTick := GameTickCount;
end;

function ScreenVertex(X, Y: Single; Color: Cardinal; U, V: Single): TScreenVertexGR;
begin
  Result.X := X;
  Result.Y := Y;
  Result.Color := Color;
  Result.U := U;
  Result.V := V;
end;

procedure QueueDrawPoint(X, Y: Integer; Color: Cardinal; Alpha: Integer);
begin
  if Alpha = 0 then
    Exit;
  if PendingPointCount = Length(PendingPoints) then
    SetLength(PendingPoints, Max(1024, PendingPointCount * 2));
  PendingPoints[PendingPointCount] := ScreenVertex(X, Y, ColorWithAlpha(Color, Alpha));
  Inc(PendingPointCount);
end;

procedure FlushDrawPoints(ClipRect: PRect);
begin
  if PendingPointCount = 0 then
    Exit;
  GameRenderer.Draw(gpPoints, Slice(PendingPoints, PendingPointCount), ClipRect);
  PendingPointCount := 0;
end;

procedure DrawAlphaLine(X1, Y1, X2, Y2: Integer; Color: Cardinal; Alpha: Integer; ClipRect: PRect);
begin
  DrawGradientLine(X1, Y1, ColorWithAlpha(Color, Alpha), X2, Y2, ColorWithAlpha(Color, Alpha), ClipRect);
end;

procedure DrawGradientLine(X1, Y1: Integer; Color1: Cardinal; X2, Y2: Integer; Color2: Cardinal; ClipRect: PRect);
begin
  GameRenderer.Draw(gpLineStrip, [ScreenVertex(X1, Y1, Color1), ScreenVertex(X2, Y2, Color2)], ClipRect);
end;

procedure DrawSmoothLine(X1, Y1, X2, Y2: Integer; Color: Cardinal; Alpha, Phase: Integer; ClipRect: PRect);
var
  Steep: Boolean;
  X, Y, Temp: Integer;
  Slope, InterY, Fraction, Weight: Double;

  procedure Swap(var A, B: Integer);
  begin
    Temp := A;
    A := B;
    B := Temp;
  end;

  procedure Plot(Row: Integer; Coverage: Double);
  begin
    if Steep then
      QueueDrawPoint(Row, X, Color, Ceil(Alpha * Coverage))
    else
      QueueDrawPoint(X, Row, Color, Ceil(Alpha * Coverage));
  end;

begin
  if (X1 = X2) and (Y1 = Y2) then
    Exit;
  Steep := Abs(X2 - X1) <= Abs(Y2 - Y1);
  if Steep then
  begin
    Swap(X1, Y1);
    Swap(X2, Y2);
  end;
  if X1 > X2 then
  begin
    Swap(X1, X2);
    Swap(Y1, Y2);
  end;
  // Integer endpoints have half coverage. Interpolate along the major axis
  // and share each step between its two nearest pixels.
  Slope := (Y2 - Y1) / (X2 - X1);
  InterY := Y1;
  for X := X1 to X2 do
  begin
    if Phase >= 0 then
    begin
      Alpha := LineAlphaTable[Phase];
      Phase := (Phase + 20) mod 360;
    end;
    if X = X2 then
      InterY := Y2;
    Y := Floor(InterY);
    Fraction := InterY - Y;
    if (X = X1) or (X = X2) then
      Weight := 0.5
    else
      Weight := 1;
    Plot(Y, (1 - Fraction) * Weight);
    Plot(Y + 1, Fraction * Weight);
    InterY := InterY + Slope;
  end;
  FlushDrawPoints(ClipRect);
end;

procedure DrawAntialiasedLineDX(StartX, StartY, FinishX, FinishY: Integer; Color: Cardinal; Alpha: Integer; ClipRect: PRect);
begin
  DrawSmoothLine(StartX, StartY, FinishX, FinishY, Color, Alpha, -1, ClipRect);
end;

procedure DrawAnimatedLineDX(StartX, StartY, FinishX, FinishY: Integer; Color: Cardinal; Phase: Integer; ClipRect: PRect);
begin
  DrawSmoothLine(StartX, StartY, FinishX, FinishY, Color, 0, Phase, ClipRect);
end;

procedure DrawColoredTriangle(
    X1, Y1: Integer;
    Color1: Cardinal;
    X2, Y2: Integer;
    Color2: Cardinal;
    X3, Y3: Integer;
    Color3: Cardinal;
    Filled: Boolean;
    ClipRect: PRect
);
var
  A, B, C: TScreenVertexGR;
begin
  A := ScreenVertex(X1, Y1, Color1);
  B := ScreenVertex(X2, Y2, Color2);
  C := ScreenVertex(X3, Y3, Color3);
  if Filled then
    GameRenderer.Draw(gpTriangles, [A, B, C], ClipRect)
  else
    GameRenderer.Draw(gpLineStrip, [A, B, C, A], ClipRect);
end;

procedure DrawColoredRect(X, Y, Width, Height: Integer; Color: Cardinal; Alpha: Integer; Filled: Boolean; ClipRect: PRect);
var
  A, B, C, D: TScreenVertexGR;
begin
  Color := ColorWithAlpha(Color, Alpha);
  A := ScreenVertex(X - 0.5, Y - 0.5, Color);
  B := ScreenVertex(X + Width - 0.5, Y - 0.5, Color);
  C := ScreenVertex(X + Width - 0.5, Y + Height - 0.5, Color);
  D := ScreenVertex(X - 0.5, Y + Height - 0.5, Color);
  if Filled then
    GameRenderer.Draw(gpQuad, [A, B, C, D], ClipRect)
  else
    GameRenderer.Draw(gpLineStrip, [A, B, C, D, A], ClipRect);
end;

procedure DrawAntialiasedCircle(X, Y, Radius: Integer; Color: Cardinal; Alpha: Integer; ClipRect: PRect);
var
  DX, DY, SX, SY, Quadrant: Integer;
  PreviousCoverage, Coverage: Single;
  PreviousDX: Integer;
begin
  DX := Radius;
  PreviousDX := Radius;
  DY := 0;
  PreviousCoverage := 0;
  Quadrant := 0;
  while Quadrant < 4 do
  begin
    SX := (Quadrant mod 2) * 2 - 1;
    SY := ((Quadrant div 2) mod 2) * 2 - 1;
    QueueDrawPoint(SX * DX + X, SY * DY + Y, Color, Alpha);
    QueueDrawPoint(SX * DY + X, SY * DX + Y, Color, Alpha);
    Inc(Quadrant);
  end;
  while DX > DY do
  begin
    Inc(DY);
    Coverage := Sqrt(Sqr(Radius) - Sqr(DY));
    Coverage := Ceil(Coverage) - Coverage;
    if Coverage < PreviousCoverage then
      Dec(DX);
    if DX < DY then
      Break;
    if (DX = DY) and (PreviousDX = DX) then
      Break;
    Quadrant := 0;
    while Quadrant < 4 do
    begin
      SX := (Quadrant mod 2) * 2 - 1;
      SY := ((Quadrant div 2) mod 2) * 2 - 1;
      QueueDrawPoint(SX * DX + X, SY * DY + Y, Color, Trunc((1 - Coverage) * Alpha));
      QueueDrawPoint(SX * DY + X, SY * DX + Y, Color, Trunc((1 - Coverage) * Alpha));
      if DX - 1 >= DY then
      begin
        QueueDrawPoint((DX - 1) * SX + X, SY * DY + Y, Color, Trunc(Alpha * Coverage));
        QueueDrawPoint(SX * DY + X, (DX - 1) * SY + Y, Color, Trunc(Alpha * Coverage));
      end;
      Inc(Quadrant);
    end;
    PreviousCoverage := Coverage;
    PreviousDX := DX;
  end;
  FlushDrawPoints(ClipRect);
end;

procedure DrawCircle(X, Y, Radius: Integer; Color: Cardinal; Alpha, Mode: Integer; ClipRect: PRect);
var
  I, Base, CX, CY: Integer;
  Triangles: array[0..360 * 3 - 1] of TScreenVertexGR;
begin
  if Mode = 0 then
  begin
    DrawAntialiasedCircle(X, Y, Radius, Color, Alpha, ClipRect);
    Exit;
  end;
  if not (Mode in [1, 2]) then
    Exit;
  Color := ColorWithAlpha(Color, Alpha);
  for I := 0 to 359 do
  begin
    Base := I * 3;
    if Mode = 1 then
    begin
      Triangles[Base] := ScreenVertex(X + Radius * CircleCos[I], Y + Radius * CircleSin[I], Color);
      Triangles[Base + 1] := ScreenVertex(X + Radius * CircleCos[I + 1], Y + Radius * CircleSin[I + 1], Color);
      Triangles[Base + 2] := ScreenVertex(X, Y, Color);
    end
    else
    begin
      // Outside fill fans out from the bounding square's four corners.
      if (I < 90) or (I >= 270) then
        CX := X + Radius
      else
        CX := X - Radius;
      if I < 180 then
        CY := Y + Radius
      else
        CY := Y - Radius;
      Triangles[Base] := ScreenVertex(CX, CY, Color);
      Triangles[Base + 1] := ScreenVertex(X + Trunc(Radius * CircleCos[I + 1]), Y + Trunc(Radius * CircleSin[I + 1]), Color);
      Triangles[Base + 2] := ScreenVertex(X + Trunc(Radius * CircleCos[I]), Y + Trunc(Radius * CircleSin[I]), Color);
    end;
  end;
  GameRenderer.Draw(gpTriangles, Triangles, ClipRect);
end;

procedure DrawTexture(Texture: IGameImage; X, Y, Alpha: Integer; Color: Cardinal; ClipRect: PRect; MirrorHorizontal: Boolean);
begin
  DrawTextureSized(Texture, X, Y, 0, 0, Alpha, Color, ClipRect, MirrorHorizontal);
end;

procedure DrawTextureSized(
    Texture: IGameImage;
    X, Y, Width, Height, Alpha: Integer;
    Color: Cardinal;
    ClipRect: PRect;
    MirrorHorizontal: Boolean
);
var
  Quad: array[0..3] of TScreenVertexGR;
  LeftU, RightU: Single;
begin
  if Texture = nil then
    Exit;
  if Width = 0 then
    Width := Texture.Width;
  if Height = 0 then
    Height := Texture.Height;
  Color := ColorWithAlpha(Color, Alpha);
  LeftU := Ord(MirrorHorizontal);
  RightU := 1 - LeftU;
  Quad[0] := ScreenVertex(X - 0.5, Y - 0.5, Color, LeftU, 0);
  Quad[1] := ScreenVertex(X + Width - 0.5, Y - 0.5, Color, RightU, 0);
  Quad[2] := ScreenVertex(X + Width - 0.5, Y + Height - 0.5, Color, RightU, 1);
  Quad[3] := ScreenVertex(X - 0.5, Y + Height - 0.5, Color, LeftU, 1);
  GameRenderer.Draw(gpQuad, Quad, ClipRect, Texture);
end;

function Color565ToArgb(Color: Cardinal): Cardinal;
begin
  Result := ((Color shl 3) and $F8) or (((Color shr 3) and $FC) shl 8) or (((Color shr 8) and $F8) shl 16) or $FF000000;
end;

function ColorWithAlpha(Color, Alpha: Cardinal): Cardinal;
begin
  Result := (Color and $FFFFFF) or ((Alpha and $FF) shl 24);
end;

finalization
  TextureCaches.Free;
  TextureCaches := nil;

end.
