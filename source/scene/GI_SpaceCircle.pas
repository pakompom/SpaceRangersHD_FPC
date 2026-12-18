unit GI_SpaceCircle;

{$I GameOptions.inc}

interface

uses
  Types,
  GI_MessageLoop,
  EC_Struct,
  EC_BlockPar;

type

  TSpaceCircleGI = class;

  PointerToTSpaceCircleSegmentGI = ^TSpaceCircleSegmentGI;

  TSpaceCircleSegmentGI = record
    First: TPointF;
    Last: TPointF;
    ClipResult: Integer;
    PixelFirst: TPoint;
    PixelLast: TPoint;
  end;

  PSpaceCircleSegmentGI = PointerToTSpaceCircleSegmentGI;

  TSpaceCircleGI = class(TObjectGI)
    SegmentCount: Integer;
    Segments: PSpaceCircleSegmentGI;
    Center: TPoint;
    Radius: Integer;
    Color: Cardinal;
    GeometryDirty: Boolean;
    AnimationTimer: PCallbackTimerGI;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure OnActivate; override;
    procedure OnDeactivate; override;
    procedure Invalidate; override;
    procedure Draw(ClipRect: TRect); override;
    procedure DrawUpdateRects(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetRadius(Value: Integer);
    procedure SetCenter(Value: TPoint);
    procedure ClearSegments;
    procedure RebuildSegments;
    procedure ProjectAndClipSegments;
    procedure RotateSegments(Timer: PCallbackTimerGI; UserData: PtrInt);
    procedure LoadSpaceCircleProperties(Block: TBlockParEC);
  end;

implementation

uses
  GR_Native,
  EC_Mem,
  GR_Main,
  GR_GraphBuf,
  GR_DX,
  GlobalsV,
  Classes,
  aMyFunction;

constructor TSpaceCircleGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  Color := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  Radius := 100;
end;

destructor TSpaceCircleGI.Destroy;
begin
  ClearSegments;
  inherited Destroy;
end;

procedure TSpaceCircleGI.SetRadius(Value: Integer);
begin
  if Radius <> Value then
  begin
    Radius := Value;
    if Active then
    begin
      RebuildSegments;
      GeometryDirty := True;
    end;
  end;
end;

procedure TSpaceCircleGI.SetCenter(Value: TPoint);
begin
  if (Center.X <> Value.X) or (Center.Y <> Value.Y) then
  begin
    Center := Value;
    if Active then
    begin
      RebuildSegments;
      GeometryDirty := True;
    end;
  end;
end;

procedure TSpaceCircleGI.ClearSegments;
begin
  if Segments <> nil then
  begin
    FreeEC(Segments);
    Segments := nil;
  end;
  SegmentCount := 0;
end;

procedure TSpaceCircleGI.RebuildSegments;
var
  Spacing, Circumference, Angle, Step, Length: Single;
  I, Count: Integer;
  Segment: PSpaceCircleSegmentGI;
  Point, Delta: TPointF;
begin
  ClearSegments;
  if Radius > 0 then
  begin
    Spacing := 20;
    Circumference := Radius * (2 * GamePi);
    Count := Round(Circumference / Spacing);
    if Count < 10 then
      Count := 10;
    Segments := AllocEC(Count * SizeOf(TSpaceCircleSegmentGI));
    Angle := 0;
    Step := (2 * GamePi) / Count;
    Point := MakePointF(Sin(Angle) * Radius, Cos(Angle) * (-Radius));
    Segment := Segments;
    for I := 0 to Count - 1 do
    begin
      Segment.First := AddPointsF(Point, PointToPointF(Center));
      Angle := Angle + Step;
      Point := MakePointF(Sin(Angle) * Radius, Cos(Angle) * (-Radius));
      Segment.Last := AddPointsF(Point, PointToPointF(Center));
      Delta := SubtractPointsF(Segment.Last, Segment.First);
      Length := Sqrt(Delta.X * Delta.X + Delta.Y * Delta.Y);
      Delta.X := Delta.X / Length;
      Delta.Y := Delta.Y / Length;
      Segment.Last.X := Delta.X * Length * 0.75 + Segment.First.X;
      Segment.Last.Y := Delta.Y * Length * 0.75 + Segment.First.Y;
      Segment.First.X := Delta.X * Length * 0.25 + Segment.First.X;
      Segment.First.Y := Delta.Y * Length * 0.25 + Segment.First.Y;
      Segment := AddPointerOffset(Segment, SizeOf(TSpaceCircleSegmentGI));
    end;
    SegmentCount := Count;
  end;
end;

procedure TSpaceCircleGI.ProjectAndClipSegments;
var
  Segment: PSpaceCircleSegmentGI;
  I: Integer;
  Clip: TRect;
begin
  Clip.TopLeft := HitTestBounds.TopLeft;
  Clip.Right := HitTestBounds.Right - 1;
  Clip.Bottom := HitTestBounds.Bottom - 1;
  Segment := Segments;
  for I := 0 to SegmentCount - 1 do
  begin
    Segment.PixelFirst := AddPoints(RoundPointF(Segment.First), AbsolutePosition);
    Segment.PixelLast := AddPoints(RoundPointF(Segment.Last), AbsolutePosition);
    Segment.ClipResult := ClipLine(Segment.PixelFirst.X, Segment.PixelFirst.Y, Segment.PixelLast.X, Segment.PixelLast.Y, Clip);
    Segment := AddPointerOffset(Segment, SizeOf(TSpaceCircleSegmentGI));
  end;
end;

procedure TSpaceCircleGI.RotateSegments(Timer: PCallbackTimerGI; UserData: PtrInt);
var
  Segment: PSpaceCircleSegmentGI;
  I: Integer;
  Sine, Cosine, X, Y, Angle: Single;
begin
  if Radius > 0 then
  begin
    Angle := -2 / (Radius * (2 * GamePi)) * GamePi * 2;
    Sine := Sin(Angle);
    Cosine := Cos(Angle);
    Segment := Segments;
    for I := 0 to SegmentCount - 1 do
    begin
      X := Segment.First.X - Center.X;
      Y := Segment.First.Y - Center.Y;
      Segment.First.X := Cosine * X + Sine * Y + Center.X;
      Segment.First.Y := -Sine * X + Cosine * Y + Center.Y;
      X := Segment.Last.X - Center.X;
      Y := Segment.Last.Y - Center.Y;
      Segment.Last.X := Cosine * X + Sine * Y + Center.X;
      Segment.Last.Y := -Sine * X + Cosine * Y + Center.Y;
      Segment := AddPointerOffset(Segment, SizeOf(TSpaceCircleSegmentGI));
    end;
    GeometryDirty := True;
  end;
end;

procedure TSpaceCircleGI.OnActivate;
begin
  inherited OnActivate;
  if Active then
  begin
    RebuildSegments;
    GeometryDirty := True;
  end;
end;

procedure TSpaceCircleGI.OnDeactivate;
begin
  inherited OnDeactivate;
  if AnimationTimer <> nil then
  begin
    MessageLoop.CancelCallbackTimer(AnimationTimer);
    AnimationTimer := nil;
  end;
  ClearSegments;
end;

procedure TSpaceCircleGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadSpaceCircleProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TSpaceCircleGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadSpaceCircleProperties(Block);
end;

procedure TSpaceCircleGI.LoadSpaceCircleProperties(Block: TBlockParEC);
begin
end;

procedure TSpaceCircleGI.Invalidate;
begin
end;

procedure TSpaceCircleGI.DrawUpdateRects(ClipRect: TRect);
begin
  Draw(Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight));
end;

procedure TSpaceCircleGI.Draw(ClipRect: TRect);
var
  Segment: PSpaceCircleSegmentGI;
  I: Integer;
begin
  if GeometryDirty then
  begin
    ProjectAndClipSegments;
    GeometryDirty := False;
    if AnimationTimer = nil then
      AnimationTimer := MessageLoop.ScheduleCallbackTimer(50, 50, RotateSegments);
  end;
  Segment := Segments;
  for I := 0 to SegmentCount - 1 do
  begin
    if Segment.ClipResult > 0 then
      DrawAntialiasedLineDX(
          Segment.PixelFirst.X,
          Segment.PixelFirst.Y,
          Segment.PixelLast.X,
          Segment.PixelLast.Y,
          Color565ToArgb(Color),
          255,
          nil
      );
    Segment := AddPointerOffset(Segment, SizeOf(TSpaceCircleSegmentGI));
  end;
end;

end.
