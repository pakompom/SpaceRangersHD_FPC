unit GI_PolyLine;

{$I GameOptions.inc}

interface

uses
  GameHeap,
  GI_MessageLoop,
  EC_BlockPar,
  Types;

type

  TPolyLineGI = class;

  PointerToTPolyLineSegmentGI = ^TPolyLineSegmentGI;

  PPolyLineSegmentGI = PointerToTPolyLineSegmentGI;

  TPolyLineSegmentGI = record
    Next: PPolyLineSegmentGI;
    Prev: PPolyLineSegmentGI;
    First: TPoint;
    Last: TPoint;
    UserData: Integer;
    Animated: Boolean;
    Color: Cardinal;
    EndColor: Cardinal;
    Kind: Integer;
  end;

  TPolyLineGI = class(TObjectGI)
    FirstSegment: PPolyLineSegmentGI;
    LastSegment: PPolyLineSegmentGI;
    AnimationPhase: Cardinal;
    AnimationTimer: PCallbackTimerGI;
    FrameDrawing: Boolean;
    AutoRebuildBounds: Boolean;
    NormalizeBounds: Boolean;
    SegmentHeap: TGameHeapHandle;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Invalidate; override;
    procedure Draw(ClipRect: TRect); override;
    procedure DrawSegments(ClipRect: TRect);
    procedure DrawUpdateRects(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    function AllocateSegment: PPolyLineSegmentGI;
    procedure ClearSegments;
    procedure RemoveSegment(Segment: PPolyLineSegmentGI);
    procedure LoadPolyLineProperties(Block: TBlockParEC);
    procedure RebuildBounds;
    function AddParentLine(First: TPoint; Last: TPoint; Color: Cardinal; UserData: Integer): PPolyLineSegmentGI;
    function AddLine(First: TPoint; Last: TPoint; Color: Cardinal): PPolyLineSegmentGI;
    function AddLocalLine(First: TPoint; Last: TPoint; Color: Cardinal; UserData: Integer): PPolyLineSegmentGI;
    procedure StartAnimation;
    procedure StopAnimation;
    procedure AdvanceAnimation(Timer: PCallbackTimerGI; UserData: PtrInt);
  end;

implementation

uses
  EC_Mem,
  EC_Struct,
  GR_Main,
  GR_DX,
  GR_Rect,
  GlobalsV,
  Classes,
  SysUtils,
  aMyFunction;

constructor TPolyLineGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  SegmentHeap := GameHeap.HeapCreate(1, $8000, 0);
  if SegmentHeap = 0 then
    raise Exception.Create('TPolyLineGI.HeapCreate');
  ClientSize := Classes.Point(1, 1);
  AnimationTimer := nil;
  AnimationPhase := 0;
  FrameDrawing := False;
  AutoRebuildBounds := True;
  NormalizeBounds := True;
  StartAnimation;
end;

destructor TPolyLineGI.Destroy;
begin
  StopAnimation;
  Clear;
  if SegmentHeap <> 0 then
  begin
    GameHeap.HeapDestroy(SegmentHeap);
    SegmentHeap := 0;
  end;
  inherited Destroy;
end;

procedure TPolyLineGI.Clear;
begin
  ClientSize := Classes.Point(1, 1);
  ClearSegments;
  inherited Clear;
end;

function TPolyLineGI.AllocateSegment: PPolyLineSegmentGI;
var
  Segment: PPolyLineSegmentGI;
begin
  Segment := AllocFromHeapEC(SegmentHeap, SizeOf(TPolyLineSegmentGI));
  Segment.Next := nil;
  Segment.Prev := LastSegment;
  if LastSegment <> nil then
    LastSegment.Next := Segment;
  if FirstSegment = nil then
    FirstSegment := Segment;
  LastSegment := Segment;
  Segment.Kind := 0;
  Result := Segment;
end;

procedure TPolyLineGI.ClearSegments;
begin
  while FirstSegment <> nil do
    RemoveSegment(FirstSegment);
end;

procedure TPolyLineGI.RemoveSegment(Segment: PPolyLineSegmentGI);
begin
  if Segment.Next <> nil then
    Segment.Next.Prev := Segment.Prev;
  if Segment.Prev <> nil then
    Segment.Prev.Next := Segment.Next;
  if LastSegment = Segment then
    LastSegment := Segment.Prev;
  if FirstSegment = Segment then
    FirstSegment := Segment.Next;
  if SegmentHeap <> 0 then
    FreeFromHeapEC(SegmentHeap, Segment);
end;

procedure TPolyLineGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  LoadPolyLineProperties(Block);
end;

procedure TPolyLineGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadPolyLineProperties(Block);
end;

procedure TPolyLineGI.LoadPolyLineProperties(Block: TBlockParEC);
begin

end;

procedure TPolyLineGI.RebuildBounds;
var
  Segment: PPolyLineSegmentGI;
  Minimum, Size: TPoint;
begin
  if NormalizeBounds then
  begin
    Segment := FirstSegment;
    if Segment = nil then
      SetSize(Classes.Point(1, 1))
    else
    begin
      Minimum := Segment.First;
      while Segment <> nil do
      begin
        if Minimum.X > Segment.First.X then
          Minimum.X := Segment.First.X;
        if Minimum.Y > Segment.First.Y then
          Minimum.Y := Segment.First.Y;
        if Minimum.X > Segment.Last.X then
          Minimum.X := Segment.Last.X;
        if Minimum.Y > Segment.Last.Y then
          Minimum.Y := Segment.Last.Y;
        Segment := Segment.Next;
      end;
      SetPosition(Classes.Point(LocalPosition.X + Minimum.X, LocalPosition.Y + Minimum.Y));
      Size := Classes.Point(1, 1);
      Segment := FirstSegment;
      while Segment <> nil do
      begin
        Segment.First := Classes.Point(Segment.First.X - Minimum.X, Segment.First.Y - Minimum.Y);
        Segment.Last := Classes.Point(Segment.Last.X - Minimum.X, Segment.Last.Y - Minimum.Y);
        if Size.X <= Segment.First.X then
          Size.X := Segment.First.X + 1;
        if Size.Y <= Segment.First.Y then
          Size.Y := Segment.First.Y + 1;
        if Size.X <= Segment.Last.X then
          Size.X := Segment.Last.X + 1;
        if Size.Y <= Segment.Last.Y then
          Size.Y := Segment.Last.Y + 1;
        Segment := Segment.Next;
      end;
      SetSize(Size);
    end;
  end;
end;

function TPolyLineGI.AddParentLine(First, Last: TPoint; Color: Cardinal; UserData: Integer): PPolyLineSegmentGI;
var
  Segment: PPolyLineSegmentGI;
begin
  Segment := AllocateSegment;
  Segment.First := Classes.Point(First.X - LocalPosition.X, First.Y - LocalPosition.Y);
  Segment.Last := Classes.Point(Last.X - LocalPosition.X, Last.Y - LocalPosition.Y);
  Segment.Color := Color;
  Segment.UserData := UserData;
  Segment.Animated := True;
  if AutoRebuildBounds then
    RebuildBounds;
  Result := Segment;
end;

function TPolyLineGI.AddLine(First, Last: TPoint; Color: Cardinal): PPolyLineSegmentGI;
begin
  Result := AddLocalLine(First, Last, Color, 0);
end;

function TPolyLineGI.AddLocalLine(First, Last: TPoint; Color: Cardinal; UserData: Integer): PPolyLineSegmentGI;
var
  Segment: PPolyLineSegmentGI;
begin
  Segment := AllocateSegment;
  Segment.First := First;
  Segment.Last := Last;
  Segment.Color := Color;
  Segment.UserData := UserData;
  Segment.Animated := True;
  if AutoRebuildBounds then
    RebuildBounds;
  Result := Segment;
end;

procedure TPolyLineGI.StartAnimation;
begin
  if AnimationTimer <> nil then
  begin
    MessageLoop.CancelCallbackTimer(AnimationTimer);
    AnimationTimer := nil;
  end;
  AnimationTimer := MessageLoop.ScheduleCallbackTimer(100, 100, AdvanceAnimation);
end;

procedure TPolyLineGI.StopAnimation;
begin
  if AnimationTimer <> nil then
  begin
    MessageLoop.CancelCallbackTimer(AnimationTimer);
    AnimationTimer := nil;
  end;
end;

procedure TPolyLineGI.AdvanceAnimation(Timer: PCallbackTimerGI; UserData: PtrInt);
begin
  Inc(AnimationPhase, 30);
  if AnimationPhase >= 360 then
    Dec(AnimationPhase, 360);
  Invalidate;
end;

procedure TPolyLineGI.Invalidate;
begin
  if not FrameDrawing then
  begin
    inherited Invalidate;
    Exit;
  end;
  MessageLoop.UpdateRects.Clear;
  MessageLoop.UpdateRectsEnabled := True;
  MessageLoop.InvalidateViewport;
  MessageLoop.UpdateRectsEnabled := False;
end;

procedure TPolyLineGI.DrawUpdateRects(ClipRect: TRect);
begin
  FrameDrawing := True;
  DrawSegments(Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight));
end;

procedure TPolyLineGI.Draw(ClipRect: TRect);
begin
  FrameDrawing := False;
  DrawSegments(ClipRect);
end;

procedure TPolyLineGI.DrawSegments(ClipRect: TRect);
var
  Segment: PPolyLineSegmentGI;
  First, Last: TPoint;
  Color, EndColor, Phase: Cardinal;
begin
  Segment := FirstSegment;
  while Segment <> nil do
  begin
    First := AddPoints(Segment.First, AbsolutePosition);
    Last := AddPoints(Segment.Last, AbsolutePosition);
    Color := Segment.Color;
    if FrameDrawing and (Segment.Kind = 2) then
    begin
      EndColor := Segment.EndColor;
      if Ex_OKGR_LineColor_Clip(First.X, First.Y, Color, Last.X, Last.Y, EndColor, ClipRect) <> 0 then
        DrawGradientLine(First.X, First.Y, Color, Last.X, Last.Y, EndColor, @ClipRect);
    end
    else if not FrameDrawing or (Ex_OKGR_Line_Clip(First.X, First.Y, Last.X, Last.Y, ClipRect) <> 0) then
    begin
      if FrameDrawing and (Segment.Kind = 1) then
        DrawAlphaLine(First.X, First.Y, Last.X, Last.Y, Color, Color shr 24, @ClipRect)
      else
      begin
        if Segment.Animated then
          Phase := AnimationPhase
        else
          Phase := 0;
        DrawAnimatedLineDX(First.X, First.Y, Last.X, Last.Y, Color565ToArgb(Color), Phase, @ClipRect);
      end;
    end;
    Segment := Segment.Next;
  end;
end;

end.
