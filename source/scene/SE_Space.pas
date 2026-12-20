unit SE_Space;

{$I GameOptions.inc}

interface

uses
  Types,
  Classes,
  EC_BlockPar,
  EC_Buf,
  EC_Struct,
  GR_GraphBuf,
  GI_GI,
  GI_MessageLoop,
  GI_Panel,
  GR_Sound,
  SE_SoundRnd,
  GI_Frame,
  GI_StarField,
  GI_StarFieldM,
  GI_StarFieldImg,
  GI_SpaceImg;

type

  TObjectSE = class;

  TSpaceSE = class;

  PointerToTSpaceTimerSE = ^TSpaceTimerSE;

  TSpaceScrollEventSE = procedure of object;

  TObjectSE = class(TObjectEx)
    Prev: TObjectSE;
    Next: TObjectSE;
    ProcessPrev: TObjectSE;
    ProcessNext: TObjectSE;
    Space: TSpaceSE;
    GraphKey: WideString;
    Size: TPoint;
    Position: TPointF;
    DepthExpression: WideString;
    SoundLoopPath: WideString;
    SoundGroup: Integer;
    LoopSound: TSoundBufferControl;
    RandomSound: TSoundRndSE;
    RandomSoundGroup: Integer;
    NextSoundTime: Cardinal;
    RefCount: Integer;
    procedure CopyTo(Destination: TObjectSE); virtual;
    procedure AttachToSpace(ASpace: TSpaceSE); virtual;
    procedure DetachFromSpace; virtual;
    procedure SetPosition(APosition: TPointF); virtual;
    procedure SetDepth(Value: Single); virtual;
    function GetDepth: Single; virtual;
    procedure SetOrbitCenter(Center: TPointF); virtual;
    function GetOrbitCenter: TPointF; virtual;
    function GetAlpha: Byte; virtual;
    procedure SetAlpha(Value: Byte); virtual;
    function GetAngle: Byte; virtual;
    procedure SetAngle(Value: Byte); virtual;
    function GetText: WideString; virtual;
    procedure SetText(const Value: WideString); virtual;
    function BuildStateBuffer: TBufEC; virtual;
    procedure LoadStateBuffer(Buffer: TBufEC); virtual;
    procedure Advance; virtual;
    procedure SetSize(Value: TPoint); virtual;
    function HitTestCursor: Boolean; virtual;
    procedure DrawMap; virtual;
    procedure LoadTemplate(Block: TBlockParEC); virtual;
    procedure ApplyConfig(Block: TBlockParEC); virtual;
    procedure QueueImageLoad(PendingLoads: TList; Owner: TObjectGI); virtual;
    constructor CreateEmpty;
    constructor Create(const AGraphKey: WideString);
    destructor Destroy; override;
    function IsAttachedToSpace: Boolean;
    procedure ConfigureLoopSound(const Name: WideString);
    procedure ConfigureRandomSound(const Name: WideString);
  end;

  PSpaceTimerSE = PointerToTSpaceTimerSE;

  TSpaceTimerEventSE = procedure(Timer: PSpaceTimerSE; UserData: Integer) of object;

  TSpaceTimerSE = record
    Prev: PSpaceTimerSE;
    Next: PSpaceTimerSE;
    TicksRemaining: Integer;
    RepeatTicks: Integer;
    Callback: TSpaceTimerEventSE;
    UserData: Integer;
  end;

  TSpaceSE = class(TObject)
    FirstObject: TObjectSE;
    LastObject: TObjectSE;
    FirstTimer: PSpaceTimerSE;
    LastTimer: PSpaceTimerSE;
    NextTimerToProcess: PSpaceTimerSE;
    MinimapScale: Double;
    MapPanel: TPanelGI;
    MinimapControl: TObjectGI;
    MinimapViewportFrame: TFrameGI;
    Screen: TMessageLoopGI;
    MinimapBackground: TgiGI;
    StarField: TStarFieldGI;
    StarFieldM: TStarFieldMGI;
    SpaceImages: TSpaceImgGI;
    StarFieldImages: TStarFieldImgGI;
    MinimapDragging: Boolean;
    MinimapScrollPending: Boolean;
    Process: TObject;
    ScrollChangedCallback: TSpaceScrollEventSE;
    PathPoints: PPointF;
    PathPointCount: Integer;
    AlphaShift: Integer;
    constructor Create(AMapPanel: TPanelGI; AScreen: TMessageLoopGI);
    destructor Destroy; override;
    procedure LinkObject(Obj: TObjectSE);
    procedure UnlinkObject(Obj: TObjectSE);
    function CreateTimer(DelayMs: Integer; RepeatMs: Integer; Callback: TSpaceTimerEventSE; UserData: Integer): PSpaceTimerSE;
    procedure DeleteTimer(Timer: PSpaceTimerSE);
    procedure AdvanceTimers;
    procedure AdvanceObjects;
    procedure ClearPath;
    procedure SetPath(Points: PPointF; Count: Integer);
    procedure DrawMinimap;
    procedure CreateMinimapViewport;
    procedure FreeMinimapViewport;
    procedure MapScrollChanged(Sender: TObjectGI);
    procedure MinimapMouseDown(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
    procedure MinimapMouseEnter(Sender: TObjectGI);
    procedure MinimapMouseMove(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
    function ContainsMapPoint(Point: TPointF): Boolean;
  end;

procedure DrawMinimapIcon(Control: TObjectGI);

procedure RetainSpaceObject(var Dest; Source: TObjectSE);

procedure ReleaseSpaceObject(var Obj);

implementation

uses
  Math,
  GameDiagnostics,
  GameInput,
  SysUtils,
  GameSystem,
  EC_Str,
  GR_Main,
  Globals,
  GlobalsV,
  aMyFunction,
  SE_Process,
  SE_Weapon,
  aEFilm,
  aEFilmEnd,
  EC_Mem,
  GI_Main,
  GI_SimpleImage,
  GI_TransImage,
  GI_GraphBuf,
  EC_CacheBitmap,
  EC_CacheTBitmap,
  EC_CacheGI,
  SE_Star,
  SE_Planet,
  GI_GraphButton,
  fStarMap,
  fFilm;

constructor TObjectSE.CreateEmpty;
begin
  inherited Create;
end;

constructor TObjectSE.Create(const AGraphKey: WideString);
begin
  inherited Create;
  GraphKey := AGraphKey;
  LoadTemplate(GameDataConfig.GetBlockByPath('SE.' + ExtractDelimitedPartW(AGraphKey, 0, ',')));
end;

procedure ReleaseSceneReferences(Destroyed: TObjectSE);
var
  Obj: TObjectSE;
begin
  if GetCurrentThreadId = MainRuntimeThreadId then
    if SpaceProcess <> nil then
      if SpaceProcess.Space <> nil then
      begin
        Obj := TSpaceSE(SpaceProcess.Space).FirstObject;
        while Obj <> nil do
        begin
          if Obj is TWeaponSE then
            if Obj.IsAttachedToSpace then
              if (TWeaponSE(Obj).SourceObject = Destroyed) or (TWeaponSE(Obj).TargetObject = Destroyed) then
                Obj.DetachFromSpace;
          Obj := Obj.Next;
        end;
      end;
  if PrimaryFilm <> nil then
    PrimaryFilm.ReleaseObjectReferences(Destroyed);
  if SecondaryFilm <> nil then
    SecondaryFilm.ReleaseObjectReferences(Destroyed);
  if TrailingFilmEffects <> nil then
    TrailingFilmEffects.ReleaseObjectReferences(Destroyed);
end;

destructor TObjectSE.Destroy;
begin
  DetachFromSpace;
  // Weapon endpoints and film entries all retain their objects. Scan for
  // them only on a direct Free while references are still outstanding.
  if RefCount <> 0 then
    ReleaseSceneReferences(Self);
  inherited Destroy;
end;

procedure RetainSpaceObject(var Dest; Source: TObjectSE);
begin
  // Automatic travel can record the next film while the UI plays this one.
  if Source <> nil then
    InterlockedIncrement(Source.RefCount);
  TObjectSE(Dest) := Source;
end;

procedure ReleaseSpaceObject(var Obj);
var
  Previous: TObjectSE;
begin
  Previous := TObjectSE(Obj);
  TObjectSE(Obj) := nil;
  if (Previous <> nil) and (InterlockedDecrement(Previous.RefCount) <= 0) then
    Previous.Free;
end;

procedure TObjectSE.CopyTo(Destination: TObjectSE);
begin
  Destination.GraphKey := GraphKey;
  Destination.Size := Size;
  Destination.Position := Position;
  Destination.DepthExpression := DepthExpression;
end;

procedure TObjectSE.AttachToSpace(ASpace: TSpaceSE);
begin
  ASpace.LinkObject(Self);
  Space := ASpace;
  if SoundLoopPath <> '' then
  begin
    LoopSound := TSoundBufferControl.Create;
    LoopSound.Configure(SoundLoopPath, SoundGroup, True);
  end;
end;

procedure TObjectSE.DetachFromSpace;
begin
  if LoopSound <> nil then
  begin
    LoopSound.Free;
    LoopSound := nil;
  end;
  if IsAttachedToSpace then
  begin
    Space.UnlinkObject(Self);
    Space := nil;
  end;
end;

function TObjectSE.IsAttachedToSpace: Boolean;
begin
  if Space = nil then
    Result := False
  else
    Result := True;
end;

procedure TObjectSE.SetPosition(APosition: TPointF);
begin
  Position := APosition;
end;

procedure TObjectSE.SetDepth(Value: Single);
begin

end;

function TObjectSE.GetDepth: Single;
begin
  Result := 0;
end;

procedure TObjectSE.SetOrbitCenter(Center: TPointF);
begin

end;

function TObjectSE.GetOrbitCenter: TPointF;
begin
  Result := MakePointF(0, 0);
end;

function TObjectSE.GetAlpha: Byte;
begin
  Result := 0;
end;

procedure TObjectSE.SetAlpha(Value: Byte);
begin

end;

function TObjectSE.GetAngle: Byte;
begin
  Result := 0;
end;

procedure TObjectSE.SetAngle(Value: Byte);
begin

end;

function TObjectSE.GetText: WideString;
begin
  Result := '';
end;

procedure TObjectSE.SetText(const Value: WideString);
begin

end;

function TObjectSE.BuildStateBuffer: TBufEC;
begin
  Result := nil;
end;

procedure TObjectSE.LoadStateBuffer(Buffer: TBufEC);
begin

end;

procedure TObjectSE.Advance;
var
  Distance: Single;
  Now: Cardinal;
  Delay: Integer;
begin
  if IsAttachedToSpace then
  begin
    if LoopSound <> nil then
    begin
      Distance := PointDistance(Position, SpaceViewPosition) / (Cardinal(GameScreenHeight) / 2);
      if Distance > 1 then
        LoopSound.SetVolume(0)
      else
        LoopSound.SetVolume((1 - Distance) * 0.5 + 0.5);
    end;
    try
      if RandomSound <> nil then
        if RandomSoundGroup >= 0 then
        begin
          Now := GameTickCount;
          if NextSoundTime < Now then
          begin
            Delay := RandomIntRange(RandomSound.Groups[RandomSoundGroup].NextTimeMin, RandomSound.Groups[RandomSoundGroup].NextTimeMax);
            NextSoundTime := Now + Delay;
            if Space.ContainsMapPoint(Position) then
              SoundManager.PlayEffect(RandomSound.SelectSound(RandomSoundGroup), RandomSound.Groups[RandomSoundGroup].Group, 1, 0);
          end;
        end;
    except
      on E: Exception do
        LogCurrentGameException('audio', 'playing random scene sound; graph=' + GraphKey, gllWarning);
    end;
  end;
end;

procedure TObjectSE.SetSize(Value: TPoint);
begin
  Size := Value;
end;

function TObjectSE.HitTestCursor: Boolean;
begin
  Result := False;
end;

procedure TObjectSE.DrawMap;
begin

end;

procedure TObjectSE.ConfigureLoopSound(const Name: WideString);
var
  Block: TBlockParEC;
  Count, Index, Weight: Integer;
begin
  Block := GameDataConfig.GetBlockByPath('SE.Sound.Loop.' + Name);
  Weight := 0;
  Count := Block.GetParamCount;
  if Count >= 1 then
  begin
    for Index := 0 to Count - 1 do
      Inc(Weight, ExtractDigitsToIntW(Block.GetParamName(Index)));
    Weight := RandomIntRange(0, Weight - 1);
    for Index := 0 to Count - 1 do
    begin
      Dec(Weight, ExtractDigitsToIntW(Block.GetParamName(Index)));
      if Weight < 0 then
      begin
        SoundLoopPath := Block.GetParamValue(Index);
        SoundGroup := ExtractDigitsToIntW(ExtractDelimitedPartW(SoundLoopPath, 0, ','));
        SoundLoopPath := ExtractDelimitedPartW(SoundLoopPath, 1, ',');
        Exit;
      end;
    end;
  end;
  SoundLoopPath := '';
  SoundGroup := 0;
end;

procedure TObjectSE.ConfigureRandomSound(const Name: WideString);
begin
  RandomSound := FindRandomSound(Name, RandomSoundGroup);
  if RandomSoundGroup >= 0 then
    NextSoundTime :=
        GameTickCount + RandomIntRange(RandomSound.Groups[RandomSoundGroup].NextTimeMin, RandomSound.Groups[RandomSoundGroup].NextTimeMax);
end;

procedure TObjectSE.LoadTemplate(Block: TBlockParEC);
begin
  if Block.CountParams('PosZ') > 0 then
    DepthExpression := Block.GetParam('PosZ');
  if Block.CountParams('SoundLoop') > 0 then
    SoundLoopPath := Block.GetParam('SoundLoop');
  if Block.CountParams('SoundGroup') > 0 then
    SoundGroup := ExtractDigitsToIntW(Block.GetParam('SoundGroup'));
end;

procedure TObjectSE.ApplyConfig(Block: TBlockParEC);
var
  Text: WideString;
begin
  if Block.CountParams('Pos') > 0 then
  begin
    Text := Block.GetParam('Pos');
    SetPosition(
        MakePointF(
            ExtractDecimalToSingleW(ExtractDelimitedPartW(Text, 0, ',')),
            ExtractDecimalToSingleW(ExtractDelimitedPartW(Text, 1, ','))
        )
    );
  end;
end;

procedure TObjectSE.QueueImageLoad(PendingLoads: TList; Owner: TObjectGI);
begin

end;

constructor TSpaceSE.Create(AMapPanel: TPanelGI; AScreen: TMessageLoopGI);
begin
  inherited Create;
  MapPanel := AMapPanel;
  Screen := AScreen;
  MinimapScale := 0.125;
  MinimapViewportFrame := nil;
  MinimapBackground := TgiGI.Create(SpaceObjectUiLoop.ContentPanel);
  with MinimapBackground do
  begin
    SetImagePath('Bm.PanelSpace2.' + GiResourceSuffix + 'RadarT');
    SetSize(Classes.Point(RenderScratchBuffer.Width, RenderScratchBuffer.Height));
  end;
  StarField := TStarFieldGI(Screen.FindControlByPath('StarField'));
  StarFieldM := TStarFieldMGI(Screen.FindControlByPath('StarFieldM'));
  SpaceImages := TSpaceImgGI(Screen.FindControlByPath('SpaceImg'));
  StarFieldImages := TStarFieldImgGI(Screen.FindControlByPath('StarFieldImg'));
  AlphaShift := 0;
end;

destructor TSpaceSE.Destroy;
begin
  ClearPath;
  MinimapBackground.Free;
  MinimapBackground := nil;
  StarField := nil;
  StarFieldM := nil;
  SpaceImages := nil;
  StarFieldImages := nil;
  while FirstObject <> nil do
    LastObject.DetachFromSpace;
  MapPanel := nil;
  if FirstTimer <> nil then
    raise Exception.Create('destructor TSpaceSE.Destroy;');
  inherited Destroy;
end;

procedure TSpaceSE.LinkObject(Obj: TObjectSE);
begin
  if LastObject <> nil then
    LastObject.Next := Obj;
  Obj.Prev := LastObject;
  Obj.Next := nil;
  LastObject := Obj;
  if FirstObject = nil then
    FirstObject := Obj;
end;

procedure TSpaceSE.UnlinkObject(Obj: TObjectSE);
begin
  if Obj.Prev <> nil then
    Obj.Prev.Next := Obj.Next;
  if Obj.Next <> nil then
    Obj.Next.Prev := Obj.Prev;
  if LastObject = Obj then
    LastObject := Obj.Prev;
  if FirstObject = Obj then
    FirstObject := Obj.Next;
end;

function TSpaceSE.CreateTimer(DelayMs, RepeatMs: Integer; Callback: TSpaceTimerEventSE; UserData: Integer): PSpaceTimerSE;
var
  Timer: PSpaceTimerSE;
begin
  Timer := AllocEC(SizeOf(TSpaceTimerSE));
  if LastTimer <> nil then
    LastTimer.Next := Timer;
  Timer.Prev := LastTimer;
  Timer.Next := nil;
  LastTimer := Timer;
  if FirstTimer = nil then
    FirstTimer := Timer;
  Timer.TicksRemaining := Round(DelayMs / 18);
  Timer.RepeatTicks := Round(RepeatMs / 18);
  Timer.Callback := Callback;
  Timer.UserData := UserData;
  Result := Timer;
end;

procedure TSpaceSE.DeleteTimer(Timer: PSpaceTimerSE);
var
  Entry: PSpaceTimerSE;
begin
  Entry := Timer;
  if NextTimerToProcess = Entry then
    raise Exception.Create('procedure TSpaceSE.ST_Delete(id:DWORD);');
  if Entry.Prev <> nil then
    Entry.Prev.Next := Entry.Next;
  if Entry.Next <> nil then
    Entry.Next.Prev := Entry.Prev;
  if LastTimer = Entry then
    LastTimer := Entry.Prev;
  if FirstTimer = Entry then
    FirstTimer := Entry.Next;
  FreeEC(Entry);
end;

procedure TSpaceSE.AdvanceTimers;
var
  Timer: PSpaceTimerSE;
begin
  NextTimerToProcess := FirstTimer;
  while NextTimerToProcess <> nil do
  begin
    Timer := NextTimerToProcess;
    NextTimerToProcess := NextTimerToProcess.Next;
    Dec(Timer.TicksRemaining);
    if Timer.TicksRemaining <= 0 then
    begin
      Timer.TicksRemaining := Timer.RepeatTicks;
      Timer.Callback(Timer, Timer.UserData);
    end;
  end;
  NextTimerToProcess := nil;
end;

procedure TSpaceSE.AdvanceObjects;
var
  Obj: TObjectSE;
begin
  Obj := FirstObject;
  while Obj <> nil do
  begin
    Obj.Advance;
    Obj := Obj.Next;
  end;
end;

procedure TSpaceSE.ClearPath;
begin
  if PathPoints <> nil then
  begin
    FreeEC(PathPoints);
    PathPoints := nil;
  end;
  PathPointCount := 0;
end;

procedure TSpaceSE.SetPath(Points: PPointF; Count: Integer);
begin
  ClearPath;
  if Count < 1 then
    Exit;
  PathPointCount := Count;
  PathPoints := AllocEC(Count * SizeOf(TPointF));
  System.Move(Pointer(Points)^, Pointer(PathPoints)^, Count * SizeOf(TPointF));
end;

// Radar icons are composited into one small texture alongside the orbit pixels.
// They have their native size and never use the main screen transform.
procedure DrawMinimapIcon(Control: TObjectGI);
var
  Clip, Tiles: TRect;
  Gi: TCGiEC;
  Child: TObjectGI;
  Bitmap: TGraphBufGR;
  X, Y: Integer;

  procedure CopyIcon;
  begin
    DrawBitmapTo565(RenderScratchBuffer.GetPixels, RenderScratchBuffer.PitchBytes, X, Y, Bitmap, Clip);
  end;

begin
  Clip := Classes.Rect(0, 0, RenderScratchBuffer.Width, RenderScratchBuffer.Height);
  X := Control.HitTestBounds.Left;
  Y := Control.HitTestBounds.Top;
  if Control is TgiGI then
  begin
    Gi := AcquireCachedGi(TgiGI(Control).ImageCache);
    try
      if ImageTileBounds(Control.HitTestBounds, Clip, Gi.GetContentSize.X, Gi.GetContentSize.Y, ikxCenter, ikyCenter, Tiles) then
        Gi.DrawTo565(RenderScratchBuffer.GetPixels, RenderScratchBuffer.PitchBytes, Tiles.Left, Tiles.Top, Clip);
    finally
      TgiGI(Control).ImageCache.Release;
    end;
  end
  else if Control is TSimpleImageGI then
  begin
    Bitmap := AcquireOrCreateBitmap(TSimpleImageGI(Control).ImageCache).Bitmap;
    try
      CopyIcon;
    finally
      TSimpleImageGI(Control).ImageCache.Release;
    end;
  end
  else if Control is TTransImageGI then
  begin
    Bitmap := AcquireCachedTransBitmap(TTransImageGI(Control).ImageCache).Bitmap;
    try
      CopyIcon;
    finally
      TTransImageGI(Control).ImageCache.Release;
    end;
  end
  else if Control is TGraphBufGI then
  begin
    Bitmap := TGraphBufGI(Control).GraphBuf;
    if (Bitmap <> nil) and Bitmap.HasPixels then
      CopyIcon;
  end
  else
  begin
    Child := Control.FirstChild;
    while Child <> nil do
    begin
      if Child.Active then
        DrawMinimapIcon(Child);
      Child := Child.NextSibling;
    end;
  end;
end;

procedure DimOutsideRadar(Map: TGraphBufGR; Center: TPoint; Radius: Integer);
var
  Pixels: PByte;
  X, Y, Row, Error: Integer;

  procedure DimRow(Index, Left, Right: Integer);
  var
    Line: PWord;
    I: Integer;
  begin
    if (Index < 0) or (Index >= Map.Height) then
      Exit;
    Line := PWord(Pixels + Index * Map.PitchBytes);
    for I := 0 to Min(Left, Map.Width) - 1 do
      Line[I] := (Line[I] shr 1) and $7BEF;
    for I := Max(0, Right) to Map.Width - 1 do
      Line[I] := (Line[I] shr 1) and $7BEF;
  end;

  procedure DimPair(Offset, HalfWidth: Integer);
  begin
    DimRow(Center.Y + Offset, Center.X - HalfWidth, Center.X + HalfWidth + 1);
    if Offset <> 0 then
      DimRow(Center.Y - Offset, Center.X - HalfWidth, Center.X + HalfWidth + 1);
  end;

begin
  Pixels := Map.GetPixels;
  for Row := 0 to Map.Height - 1 do
    if Abs(Row - Center.Y) >= Radius then
      DimRow(Row, 0, 0);
  // Keep the original midpoint circle. Each row must be dimmed exactly once,
  // so emit the outer pair only when its span reaches its final width.
  X := 0;
  Y := Radius - 1;
  Error := 3 - 2 * Radius;
  while X <= Y do
  begin
    DimPair(X, Y);
    if Error >= 0 then
    begin
      if X <> Y then
        DimPair(Y, X);
      Inc(Error, 4 * (X - Y) + 10);
      Dec(Y);
    end
    else
      Inc(Error, 4 * X + 6);
    Inc(X);
  end;
end;

procedure TSpaceSE.DrawMinimap;
var
  Obj: TObjectSE;
  CurrentProcess: TProcessSE;
  Coordinate: PSingle;
  Index, X1, Y1, X2, Y2, CenterX, CenterY: Integer;
  Color: Cardinal;
  Center: TPoint;
  Radius: Integer;
  Frame: TRect;
  Clip: TRect;
begin
  CurrentProcess := Process as TProcessSE;
  Clip := Classes.Rect(0, 0, RenderScratchBuffer.Width, RenderScratchBuffer.Height);
  MinimapBackground.HitTestBounds := Clip;
  DrawMinimapIcon(MinimapBackground);
  Obj := FirstObject;
  while Obj <> nil do
  begin
    if Obj is TStarSE then
      Obj.DrawMap;
    Obj := Obj.Next;
  end;
  Obj := FirstObject;
  while Obj <> nil do
  begin
    if Obj is TPlanetSE then
      Obj.DrawMap;
    Obj := Obj.Next;
  end;
  Obj := FirstObject;
  while Obj <> nil do
  begin
    if not (Obj is TStarSE) then
      if not (Obj is TPlanetSE) then
        Obj.DrawMap;
    Obj := Obj.Next;
  end;
  if PathPoints <> nil then
  begin
    CenterX := RenderScratchBuffer.Width shr 1;
    CenterY := RenderScratchBuffer.Height shr 1;
    Coordinate := Pointer(PathPoints);
    X1 := CenterX + Round(Coordinate^ * MinimapScale);
    Inc(Coordinate);
    Y1 := CenterY + Round(Coordinate^ * MinimapScale);
    Inc(Coordinate);
    for Index := 1 to PathPointCount - 1 do
    begin
      X2 := CenterX + Round(Coordinate^ * MinimapScale);
      Inc(Coordinate);
      Y2 := CenterY + Round(Coordinate^ * MinimapScale);
      Inc(Coordinate);
      if not Odd(Index div 199) then
        Color := CurrentPixelFormat.PackRgbBytes($C3, $31, 0)
      else
        Color := CurrentPixelFormat.PackRgbBytes($8F, $C1, 0);
      RenderScratchBuffer.DrawLine16Clipped(Classes.Point(X1, Y1), Classes.Point(X2, Y2), Color, Clip);
      X1 := X2;
      Y1 := Y2;
    end;
  end;
  if CurrentProcess.RadarRange > 0 then
  begin
    Center :=
        Classes.Point(
            (RenderScratchBuffer.Width shr 1) + Round(CurrentProcess.RadarCenter.X * MinimapScale),
            (RenderScratchBuffer.Height shr 1) + Round(CurrentProcess.RadarCenter.Y * MinimapScale)
        );
    Radius := Round(CurrentProcess.ActionRange * MinimapScale);
    DimOutsideRadar(RenderScratchBuffer, Center, Radius);
    if Radius > 0 then
      RenderScratchBuffer.DrawAntialiasedCircle16(Center, Radius, CurrentProcess.ActionColor, Clip);
  end;
  Frame := MinimapViewportFrame.HitTestBounds;
  Dec(Frame.Right);
  Dec(Frame.Bottom);
  Color := MinimapViewportFrame.Color;
  RenderScratchBuffer.DrawLine16Clipped(Frame.TopLeft, Classes.Point(Frame.Right, Frame.Top), Color, Clip);
  RenderScratchBuffer.DrawLine16Clipped(Classes.Point(Frame.Left, Frame.Bottom), Frame.BottomRight, Color, Clip);
  RenderScratchBuffer.DrawLine16Clipped(Frame.TopLeft, Classes.Point(Frame.Left, Frame.Bottom), Color, Clip);
  RenderScratchBuffer.DrawLine16Clipped(Classes.Point(Frame.Right, Frame.Top), Frame.BottomRight, Color, Clip);
  MinimapScrollPending := False;
end;

procedure TSpaceSE.CreateMinimapViewport;
begin
  FreeMinimapViewport;
  MinimapViewportFrame := TFrameGI.Create(SpaceObjectUiLoop.ContentPanel);
  MinimapViewportFrame.SetDepth(-99999);
  MinimapViewportFrame.SetKind(fkRect);
  MinimapViewportFrame.SetColor(CurrentPixelFormat.PackRgbBytes(255, 255, 255));
  MapPanel.ScrollChangedCallback := MapScrollChanged;
  MapScrollChanged(nil);
end;

procedure TSpaceSE.FreeMinimapViewport;
begin
  MinimapScrollPending := False;
  if MinimapViewportFrame <> nil then
  begin
    MinimapViewportFrame.Free;
    MinimapViewportFrame := nil;
  end;
end;

procedure TSpaceSE.MapScrollChanged(Sender: TObjectGI);
var
  ViewSize: TPoint;
begin
  if Sender = MapPanel then
    FilmCameraFollow := False;
  if MinimapViewportFrame <> nil then
  begin
    ViewSize :=
        Classes.Point(
            Round(MapPanel.ClientSize.X * MinimapScale / MapPanel.ChildWorldScale),
            Round(MapPanel.ClientSize.Y * MinimapScale / MapPanel.ChildWorldScale)
        );
    MinimapViewportFrame.SetSize(ViewSize);
    MinimapViewportFrame.SetOrigin(Classes.Point(ViewSize.X div 2, ViewSize.Y div 2));
    MinimapViewportFrame
        .SetPosition(Classes.Point(Round(MapPanel.ScrollOffset.X * MinimapScale), Round(MapPanel.ScrollOffset.Y * MinimapScale)));
  end;
  if StarField <> nil then
    StarField.SetViewPosition(PointToPointF(MapPanel.ScrollOffset));
  if Wind >= 1 then
    if StarFieldM <> nil then
      StarFieldM.SetViewPosition(PointToPointF(MapPanel.ScrollOffset));
  if SpaceImages <> nil then
    SpaceImages.SetViewPosition(PointToPointF(MapPanel.ScrollOffset));
  if Wind >= 2 then
    if StarFieldImages <> nil then
      StarFieldImages.SetViewPosition(PointToPointF(MapPanel.ScrollOffset));
  if Assigned(ScrollChangedCallback) then
    ScrollChangedCallback;
  (Process as TProcessSE).UpdateViewRect;
  SpaceViewPosition := PointToPointF(MapPanel.ScrollOffset);
end;

procedure TSpaceSE.MinimapMouseDown(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
var
  Local: TPoint;
  Child: TObjectGI;
begin
  MinimapDragging := False;
  if Sender.IsOccludedAtPoint(Point) then
    Exit;
  if Screen = StarMapScreen then
  begin
    if StarMapScreen.CenterShipButton.HitTest(Point) then
      Exit;
    Child := StarMapScreen.SecondaryPartnerPanel.FirstChild;
    while Child <> nil do
    begin
      if (Child as TGraphButtonGI).HitTest(Point) then
        Exit;
      Child := Child.NextSibling;
    end;
  end;
  if Screen = FilmScreen then
    if FilmScreen.CenterShipButton.HitTest(Point) then
      Exit;
  MinimapDragging := True;
  FilmCameraFollow := False;
  Local := Sender.ToLocalPoint(Point);
  MapPanel.SetScrollOffset(Classes.Point(Round(Local.X / MinimapScale), Round(Local.Y / MinimapScale)));
  MapScrollChanged(nil);
  MinimapFrameCounter := 0;
end;

procedure TSpaceSE.MinimapMouseEnter(Sender: TObjectGI);
begin
  MinimapDragging := False;
end;

procedure TSpaceSE.MinimapMouseMove(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint);
var
  Local: TPoint;
begin
  if MinimapDragging then
    if (Integer(KeyState and MK_LBUTTON) = MK_LBUTTON) or ((KeyState and MK_RBUTTON) = MK_RBUTTON) then
    begin
      if Sender.IsOccludedAtPoint(Point) then
        Exit;
      if Screen = StarMapScreen then
        if StarMapScreen.CenterShipButton.HitTest(Point) then
          Exit;
      if Screen = FilmScreen then
        if FilmScreen.CenterShipButton.HitTest(Point) then
          Exit;
      Local := Sender.ToLocalPoint(Point);
      MapPanel.SetScrollOffset(Classes.Point(Round(Local.X / MinimapScale), Round(Local.Y / MinimapScale)));
      MapScrollChanged(nil);
      MinimapFrameCounter := 0;
    end;
end;

function TSpaceSE.ContainsMapPoint(Point: TPointF): Boolean;
begin
  if MapPanel = nil then
    Result := False
  else
    Result := MapPanel.ContainsPoint(MapPanel.ToAbsolutePoint(TruncatePointF(Point)));
end;

end.
