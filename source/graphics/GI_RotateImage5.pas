unit GI_RotateImage5;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheHSAI,
  EC_CacheRotateBuf,
  GI_MessageLoop,
  GR_GraphBufPal,
  Types,
  GameGraphics,
  GR_DX;

type

  TSpriteQuadGI = array[0..3] of TScreenVertexGR;

  TRotateImage5GI = class(TObjectGI)
    ImageCache: TCHSAIControlEC;
    RotationCache: TCRotateBufControlEC;
    RotatedImage: TGraphBufPalGR;
    RenderedAngle: Byte;
    RenderedFrameIndex: Cardinal;
    FrameIndex: Cardinal;
    Angle: Byte;
    Alpha: Byte;
    ImageDirty: Boolean;
    Unknown13C: TObject;
    RenderedAlpha: Byte;
    FrameTexture: IGameImage;
    TopLeftX: array[0..256] of Single;
    TopLeftY: array[0..256] of Single;
    TopRightX: array[0..256] of Single;
    TopRightY: array[0..256] of Single;
    BottomRightX: array[0..256] of Single;
    BottomRightY: array[0..256] of Single;
    BottomLeftX: array[0..256] of Single;
    BottomLeftY: array[0..256] of Single;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetAngle(Value: Byte);
    procedure SetFrameIndex(Value: Cardinal);
    procedure SetAlpha(Value: Byte);
    procedure SetImage(Path: WideString; ImageSize: TPoint; Pivot: TPoint);
    procedure BuildQuad(out Vertices: TSpriteQuadGI);
    function HitTestPixel(Point: TPoint): Boolean;
    procedure LoadImageProperties(Block: TBlockParEC);
    function GetFrameCount: Cardinal;
    procedure QueueImagePath(PendingLoads: TList; Path: WideString);
  end;

var

  RotateImageConstructionStage: Integer = -1;

implementation

uses
  GameDiagnostics,
  GlobalsV,
  EC_Struct,
  SysUtils,
  Math,
  EC_Cache,
  EC_Str,
  GR_Main,
  GI_Main,
  GR_GraphBuf,
  EC_Mem,
  aMyFunction;

constructor TRotateImage5GI.Create(Owner: TObjectGI);
begin
  RotateImageConstructionStage := 0;
  try
    inherited Create(Owner);
    ImageDirty := True;
    RotateImageConstructionStage := 1;
    ImageCache := TCHSAIControlEC.Create;
    RotateImageConstructionStage := 2;
    GlobalCache.ResetControl(ImageCache);
    RotateImageConstructionStage := 3;
    RotationCache := TCRotateBufControlEC.Create;
    RotateImageConstructionStage := 4;
    GlobalCache.ResetControl(RotationCache);
    RotateImageConstructionStage := 5;
    RotatedImage := TGraphBufPalGR.Create;
    RotateImageConstructionStage := 6;
    RenderedAngle := 0;
    RenderedFrameIndex := 0;
    Angle := 0;
    FrameIndex := 0;
    Alpha := 255;
    ImageDirty := True;
    Unknown13C := nil;
    FrameTexture := nil;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(
          E,
          'TRotateImage5GI.Create; stage='
              + IntToStr(RotateImageConstructionStage)
              + ', image cache=$'
              + IntToHex(PtrUInt(ImageCache), SizeOf(Pointer) * 2)
              + ', rotation cache=$'
              + IntToHex(PtrUInt(RotationCache), SizeOf(Pointer) * 2)
              + ', rotated image=$'
              + IntToHex(PtrUInt(RotatedImage), SizeOf(Pointer) * 2)
      );
      raise;
    end;
  end;
  RotateImageConstructionStage := -1;
end;

destructor TRotateImage5GI.Destroy;
begin
  if Unknown13C <> nil then
  begin
    Unknown13C.Free;
    Unknown13C := nil;
  end;
  FrameTexture := nil;
  ImageCache.Free;
  ImageCache := nil;
  RotationCache.Free;
  RotationCache := nil;
  RotatedImage.Free;
  RotatedImage := nil;
  inherited Destroy;
end;

procedure TRotateImage5GI.Clear;
begin
  ImageDirty := True;
  RenderedAngle := 255;
  Angle := 0;
  RenderedFrameIndex := 0;
  FrameIndex := 0;
  Alpha := 255;
  inherited Clear;
end;

procedure TRotateImage5GI.SetAngle(Value: Byte);
begin
  if Value <> Angle then
  begin
    Angle := Value;
    ImageDirty := True;
    Invalidate;
  end;
end;

procedure TRotateImage5GI.SetFrameIndex(Value: Cardinal);
begin
  if Value <> FrameIndex then
  begin
    FrameIndex := Value;
    ImageDirty := True;
    Invalidate;
  end;
end;

procedure TRotateImage5GI.SetAlpha(Value: Byte);
begin
  if Value <> Alpha then
  begin
    Alpha := Value;
    ImageDirty := True;
    Invalidate;
  end;
end;

procedure TRotateImage5GI.SetImage(Path: WideString; ImageSize, Pivot: TPoint);
var
  Data: TCHSAIEC;
  Radius: Double;
  I: Integer;
  Radians, C, S, LeftX, TopY, RightX, BottomY, CenterX, CenterY: Single;
begin
  ImageCache.SetCacheKey(Path);
  Data := AcquireCachedHSAI(ImageCache);
  try
    try
      RotationCache.SetCacheKey(
          IntToStr(ImageSize.X)
              + ','
              + IntToStr(ImageSize.Y)
              + ','
              + IntToStr(Data.Width)
              + ','
              + IntToStr(Data.Height)
              + ','
              + IntToStr(Pivot.X)
              + ','
              + IntToStr(Pivot.Y)
      );
    except
      on E: Exception do
      begin
        AddGameExceptionContext(E, 'TRotateImage5GI.SetImage ' + Path);
        raise;
      end;
    end;
    Radius := SquaredDistanceToPoint(Pivot, 0, 0);
    Radius := Max(Radius, SquaredDistanceToPoint(Pivot, ImageSize.X, ImageSize.Y));
    Radius := Max(Radius, SquaredDistanceToPoint(Pivot, ImageSize.X, 0));
    Radius := Max(Radius, SquaredDistanceToPoint(Pivot, 0, ImageSize.Y));
    Radius := Floor(Sqrt(Radius) * 2.0 + 2.0);
    SetSize(Classes.Point(Trunc(Radius), Trunc(Radius)));
    SetOrigin(Classes.Point(ClientSize.X div 2, ClientSize.Y div 2));
    if (RotatedImage.Width <> ClientSize.X) or (RotatedImage.Height <> ClientSize.Y) then
      RotatedImage.AllocateBuffer(ClientSize.X, ClientSize.Y, 256, ClientSize.X);
    LeftX := -Pivot.X;
    TopY := -Pivot.Y;
    RightX := ImageSize.X - Pivot.X - 1;
    BottomY := ImageSize.Y - Pivot.Y - 1;
    CenterX := ClientSize.X / 2.0;
    CenterY := ClientSize.Y / 2.0;
    for I := 0 to 255 do
    begin
      Radians := I / 256.0 * 360.0 * GamePi / 180.0;
      C := Cos(Radians);
      S := Sin(Radians);
      TopLeftX[I] := Trunc(LeftX * C - TopY * S) + CenterX;
      TopLeftY[I] := Trunc(LeftX * S + TopY * C) + CenterY;
      TopRightX[I] := Trunc(RightX * C - TopY * S) + CenterX;
      TopRightY[I] := Trunc(RightX * S + TopY * C) + CenterY;
      BottomRightX[I] := Trunc(RightX * C - BottomY * S) + CenterX;
      BottomRightY[I] := Trunc(RightX * S + BottomY * C) + CenterY;
      BottomLeftX[I] := Trunc(LeftX * C - BottomY * S) + CenterX;
      BottomLeftY[I] := Trunc(LeftX * S + BottomY * C) + CenterY;
    end;
    ImageDirty := True;
  finally
    ImageCache.Release;
  end;
  Invalidate;
end;

procedure TRotateImage5GI.BuildQuad(out Vertices: TSpriteQuadGI);
var
  Color: Cardinal;
begin
  Color := ColorWithAlpha(RgbWhite, RenderedAlpha);
  Vertices[0] := ScreenVertex(HitTestBounds.Left + TopLeftX[RenderedAngle], HitTestBounds.Top + TopLeftY[RenderedAngle], Color, 0, 0);
  Vertices[1] := ScreenVertex(HitTestBounds.Left + TopRightX[RenderedAngle], HitTestBounds.Top + TopRightY[RenderedAngle], Color, 1, 0);
  Vertices[2] :=
      ScreenVertex(HitTestBounds.Left + BottomRightX[RenderedAngle], HitTestBounds.Top + BottomRightY[RenderedAngle], Color, 1, 1);
  Vertices[3] := ScreenVertex(HitTestBounds.Left + BottomLeftX[RenderedAngle], HitTestBounds.Top + BottomLeftY[RenderedAngle], Color, 0, 1);
end;

function TRotateImage5GI.HitTestPixel(Point: TPoint): Boolean;
var
  Vertices: TSpriteQuadGI;
  Pixels: TGamePixels;
  X, Y, Width, Height: Integer;
  U, V, Top, Bottom: Single;

  function Covers(Edge, DX, DY: Single): Boolean; inline;
  begin
    // A pixel centered exactly on a shared edge belongs to the top or left face.
    Result := (Edge > 0) or ((Edge = 0) and ((DY < 0) or ((DY = 0) and (DX > 0))));
  end;

  function InTriangle(const A, B, C: TScreenVertexGR): Boolean;
  var
    BX, BY, CX, CY, DX, DY, Det, S, T: Single;
  begin
    BX := B.X - A.X;
    BY := B.Y - A.Y;
    CX := C.X - A.X;
    CY := C.Y - A.Y;
    DX := Point.X - A.X;
    DY := Point.Y - A.Y;
    Det := BX * CY - BY * CX;
    S := DX * CY - DY * CX;
    T := BX * DY - BY * DX;
    Result := (Det > 0) and Covers(S, -CX, -CY) and Covers(T, BX, BY) and Covers(Det - S - T, CX - BX, CY - BY);
    if Result then
    begin
      U := (S * B.U + T * C.U) / Det;
      V := (S * B.V + T * C.V) / Det;
    end;
  end;

  function Sample(Col, Row: Integer): Byte;
  begin
    Result := PCardinal(PByte(Pixels.Bits) + Row * Pixels.Pitch + Col * 4)^ shr 24;
  end;

begin
  if not inherited ContainsPoint(Point) then
    Exit(False);
  Point := ScreenToLogicalPoint(Point);
  if not HardwareRenderingEnabled then
    Exit(RotatedImage.GetPaletteColor(RotatedImage.GetPixelIndex(Point.X - HitTestBounds.Left, Point.Y - HitTestBounds.Top)).A > 8);

  if (FrameTexture = nil) or (RenderedAlpha = 0) then
    Exit(False);
  // Keep the displayed frame and angle but follow the current control position.
  // Each rounded corner can change the mapping of its triangle.
  BuildQuad(Vertices);
  if not (InTriangle(Vertices[0], Vertices[1], Vertices[2]) or InTriangle(Vertices[0], Vertices[2], Vertices[3])) then
    Exit(False);
  // HSAI frames already retain their ARGB pixels. Sample alpha with the same
  // linear filtering and edge clamping as the rotated sprite.
  Width := FrameTexture.Width;
  Height := FrameTexture.Height;
  U := EnsureRange(U * Width - 0.5, 0, Width - 1);
  V := EnsureRange(V * Height - 0.5, 0, Height - 1);
  X := Trunc(U);
  Y := Trunc(V);
  U := U - X;
  V := V - Y;
  FrameTexture.Lock(Pixels, True);
  try
    Top := Sample(X, Y) * (1 - U) + Sample(Min(X + 1, Width - 1), Y) * U;
    Y := Min(Y + 1, Height - 1);
    Bottom := Sample(X, Y) * (1 - U) + Sample(Min(X + 1, Width - 1), Y) * U;
    // Alpha modulated by the sprite opacity must round to at least one byte unit.
    Result := ((1 - V) * Top + V * Bottom) * RenderedAlpha >= 127.5;
  finally
    FrameTexture.Unlock;
  end;
end;

procedure TRotateImage5GI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadImageProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TRotateImage5GI.LoadFromBlock(Block: TBlockParEC);
begin
  RenderedAngle := 255;
  Angle := 0;
  Alpha := 255;
  inherited LoadFromBlock(Block);
  LoadImageProperties(Block);
  ImageDirty := True;
end;

procedure TRotateImage5GI.LoadImageProperties(Block: TBlockParEC);
begin
  if Block.CountParams('Image') > 0 then
    if Block.CountParams('Size') > 0 then
      if Block.CountParams('Sme') > 0 then
        SetImage(Block.GetParam('Image'), GetPointGI(Block.GetParam('Size')), GetPointGI(Block.GetParam('Sme')));
  if Block.CountParams('Angle') > 0 then
    SetAngle(StrToInt(Block.GetParam('Angle')));
  if Block.CountParams('Trans') > 0 then
    SetAlpha(StrToInt(Block.GetParam('Trans')));
end;

procedure TRotateImage5GI.Draw(ClipRect: TRect);
var
  Data: TCHSAIEC;
  Rotation: TCRotateBufEC;
  Vertices: TSpriteQuadGI;
begin
  // Bounds and the incoming clip are in the same scaled control coordinates.
  // Comparing against screen pixels would discard visible ships when zoomed out.
  if (HitTestBounds.Right < ClipRect.Left)
      or (HitTestBounds.Left > ClipRect.Right)
      or (HitTestBounds.Bottom < ClipRect.Top)
      or (HitTestBounds.Top > ClipRect.Bottom) then
    Exit;
  if HardwareRenderingEnabled then
  begin
    if (RenderedAngle <> Angle) or (ImageDirty = True) or (FrameIndex <> RenderedFrameIndex) or (FrameTexture = nil) then
    begin
      ImageDirty := False;
      RenderedAngle := Angle;
      RenderedFrameIndex := FrameIndex;
      Data := nil;
      try
        Data := AcquireCachedHSAI(ImageCache);
        FrameTexture := Data.GetOrCreateFrameSurface(RenderedFrameIndex);
      finally
        if Data <> nil then
          ImageCache.Release;
      end;
    end;
    RenderedAlpha := Alpha;
    BuildQuad(Vertices);
    if FrameTexture <> nil then
      GameRenderer.Draw(gpQuad, Vertices, @ClipRect, FrameTexture);
  end
  else
  begin
    if (RenderedAngle <> Angle) or (ImageDirty = True) or (FrameIndex <> RenderedFrameIndex) then
    begin
      ImageDirty := False;
      RenderedAngle := Angle;
      RenderedFrameIndex := FrameIndex;
      Data := nil;
      Rotation := nil;
      try
        Data := AcquireCachedHSAI(ImageCache);
        Rotation := AcquireOrCreateRotateBuf(RotationCache);
        RotatedImage.FillPixels(ReadByteEC(Data.GetFrameIndexPlane(RenderedFrameIndex)));
        RotatedImage.SetPalette(Data.GetFramePalette(RenderedFrameIndex), 256);
        Ex_OKGR_RotateBuf_Draw_BYTE(
            RotatedImage.Pixels,
            RotatedImage.PitchBytes,
            Data.GetFrameIndexPlane(RenderedFrameIndex),
            Data.GetSourcePitchBytes,
            OriginPoint.X,
            OriginPoint.Y,
            Angle,
            Rotation.Buffer
        );
        if Alpha <> 255 then
          Ex_OKGR_Light_BYTE(AddPointerOffset(RotatedImage.Palette, 3), 4, 1024, 256, 1, Alpha);
      finally
        if Data <> nil then
          ImageCache.Release;
        if Rotation <> nil then
          RotationCache.Release;
      end;
    end;
    DrawPaletteAlphaBuffer16Clipped(
        ScreenRenderBuffer.GetPixels,
        ScreenRenderBuffer.PitchBytes,
        HitTestBounds.Left,
        HitTestBounds.Top,
        RotatedImage,
        ClipRect
    );
  end;
end;

function TRotateImage5GI.GetFrameCount: Cardinal;
var
  Data: TCHSAIEC;
begin
  Data := nil;
  try
    Data := AcquireCachedHSAI(ImageCache);
    Result := Data.GetFrameCount;
  finally
    if Data <> nil then
      ImageCache.Release;
  end;
end;

procedure TRotateImage5GI.QueueImagePath(PendingLoads: TList; Path: WideString);
var
  Control: TCHSAIControlEC;
begin
  Control := TCHSAIControlEC.Create;
  GlobalCache.ResetControl(Control);
  Control.SetCacheKey(Path);
  Control.QueueLoadIfMissing(PendingLoads);
  Control.Free;
end;

end.
