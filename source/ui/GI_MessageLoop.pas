unit GI_MessageLoop;

{$I GameOptions.inc}

interface

uses
  Types,
  GR_Rect,
  Classes,
  EC_BlockPar,
  EC_Str,
  EC_Struct;

type
  TNamedControlEventGI = (nceButtonDown = 1, nceButtonUp, nceMouseMove, nceTextChanged);

  TFormSoundGroup = class;

  TMessageLoopGI = class;

  TObjectGI = class;

  PointerToTCallbackTimerGI = ^TCallbackTimerGI;

  PointerToTCursorStateGI = ^TCursorStateGI;

  TDialogChoiceEventGI = procedure(Value: PtrInt) of object;

  TObjectNotifyEventGI = procedure(Sender: TObjectGI) of object;

  TObjectMouseEventGI = procedure(Sender: TObjectGI; KeyState: Cardinal; Point: TPoint) of object;

  TObjectHelpEventGI = procedure(Sender: TObjectGI; Visible: Boolean) of object;

  TObjectKeyEventGI = procedure(Sender: TObjectGI; Key: Cardinal) of object;

  TCursorStateGI = record
    ImagePath: WideString;
    Active: Boolean;
    HotSpot: TPoint;
    Position: TPoint;
  end;

  TTouchDragKindGI = (tdNone, tdControl, tdPan, tdDeferred, tdScroll, tdPress);

  // Tap controls defer actions until release. Held controls explicitly opt into
  // an early reversible press; drag controls retain their legacy mouse capture.
  TTouchInteractionGI = (tiNone, tiTap, tiHold, tiDrag, tiScroll, tiHorizontalDrag);

  TObjectGI = class(TObjectEx)
    FirstChild: TObjectGI;
    LastChild: TObjectGI;
    PrevSibling: TObjectGI;
    NextSibling: TObjectGI;
    Parent: TObjectGI;
    MessageLoop: TMessageLoopGI;
    SourceBlock: TBlockParEC;
    LocalPosition: TPoint;
    ClientSize: TPoint;
    OriginPoint: TPoint;
    Depth: Double;
    PositionModeW: Boolean;
    Active: Boolean;
    HitTestDisabled: Boolean;
    ConfigPath: WideString;
    AutoOffsetEnabled: Boolean;
    AutoOffsetScale: TPointF;
    ScrollOffset: TPoint;
    SkipOwnQueuedDraw: Integer;
    HitTestBounds: TRect;
    AbsolutePosition: TPoint;
    // Uniform display scaling belongs to a UI subtree; layout coordinates stay unchanged.
    DisplayScale: Single;
    // Applies only across a PositionModeW child link; fixed UI keeps its scale.
    ChildWorldScale: Single;
    ControlName: WideString;
    HelpText: WideString;
    HelpCallback: TObjectHelpEventGI;
    MouseInside: Boolean;
    MouseBlocking: Boolean;
    MouseBlockingTest: Boolean;
    TouchInteraction: TTouchInteractionGI;
    // Untyped runtime payloads: callers store both numbers and object addresses.
    UserValue: PtrInt;
    UserIndex: PtrInt;
    UserData: PtrInt;
    UserState: PtrInt;
    MouseMoveCallback: TObjectMouseEventGI;
    LeftButtonDownCallback: TObjectMouseEventGI;
    LeftButtonUpCallback: TObjectMouseEventGI;
    RightButtonDownCallback: TObjectMouseEventGI;
    RightButtonUpCallback: TObjectMouseEventGI;
    LeftButtonDoubleClickCallback: TObjectMouseEventGI;
    RightButtonDoubleClickCallback: TObjectMouseEventGI;
    MouseEnterCallback: TObjectNotifyEventGI;
    MouseLeaveCallback: TObjectNotifyEventGI;
    ActivateCallback: TObjectNotifyEventGI;
    DeactivateCallback: TObjectNotifyEventGI;
    DestroyNotify: TObjectNotifyEventGI;
    KeyDownCallback: TObjectKeyEventGI;
    KeyUpCallback: TObjectKeyEventGI;
    OnKeyDownCode: TBlockParEC;
    OnMouseEnterCode: TBlockParEC;
    OnMouseLeaveCode: TBlockParEC;
    OnRightButtonDownCode: TBlockParEC;
    procedure Clear; virtual;
    function GetChildAbsolutePosition(LocalPosition: TPoint; ModeW: Boolean): TPoint; virtual;
    procedure UpdateHitTestBounds; virtual;
    procedure SetPosition(Position: TPoint); virtual;
    procedure SetDepth(NewDepth: Double); virtual;
    procedure SetDepthByName(const Name: WideString); virtual;
    procedure SetSize(Size: TPoint); virtual;
    procedure SetOrigin(Origin: TPoint); virtual;
    procedure SetConfigPath(const Path: WideString); virtual;
    function GetLocalBounds: TRect; virtual;
    procedure SetActive(Enabled: Boolean); virtual;
    procedure SetHitTestDisabled(Disabled: Boolean); virtual;
    procedure QueueImageLoad(PendingLoads: TList); virtual;
    procedure LoadFromConfigPath(const Path: WideString); virtual;
    procedure ProcessMouseMove(KeyState: Cardinal; Point: TPoint); virtual;
    procedure OnMouseEnter; virtual;
    procedure OnMouseLeave; virtual;
    procedure OnActivate; virtual;
    procedure OnDeactivate; virtual;
    procedure CancelPointerInput; virtual;
    function GetTouchInteraction: TTouchInteractionGI; virtual;
    function AllowsTouchActivation: Boolean;
    function TouchPressContains(Point: TPoint): Boolean; virtual;
    function BeginTouchPress(Point: TPoint): Boolean; virtual;
    procedure CancelTouchPress; virtual;
    procedure ScrollByTouch(DX, DY: Double; var RemainderX, RemainderY: Double); virtual;
    procedure ProcessLeftButtonDown(KeyState: Cardinal; Point: TPoint); virtual;
    procedure ProcessLeftButtonUp(KeyState: Cardinal; Point: TPoint); virtual;
    procedure ProcessRightButtonDown(KeyState: Cardinal; Point: TPoint); virtual;
    procedure ProcessRightButtonUp(KeyState: Cardinal; Point: TPoint); virtual;
    procedure ProcessLeftButtonDoubleClick(KeyState: Cardinal; Point: TPoint); virtual;
    procedure ProcessRightButtonDoubleClick(KeyState: Cardinal; Point: TPoint); virtual;
    procedure BroadcastKeyDown(Key: Cardinal); virtual;
    procedure BroadcastKeyUp(Key: Cardinal); virtual;
    procedure OnHoverGained; virtual;
    procedure OnHoverLost; virtual;
    procedure OnFocusGained; virtual;
    procedure OnFocusLost; virtual;
    procedure ProcessKeyDown(Key: Integer); virtual;
    procedure ProcessCharacter(Character: WideChar); virtual;
    procedure OnCaretBlink; virtual;
    function ToLocalPoint(Point: TPoint): TPoint; virtual;
    function ToAbsolutePoint(Point: TPoint): TPoint; virtual;
    function LogicalToLocalPoint(Point: TPoint): TPoint; virtual;
    function GetDisplayScale: Single;
    function ScreenToLogicalPoint(Point: TPoint): TPoint;
    function LogicalToScreenPoint(Point: TPoint): TPoint;
    procedure InvalidateRect(Rect: TRect); virtual;
    procedure Invalidate; virtual;
    procedure Draw(ClipRect: TRect); virtual;
    procedure DrawUpdateRects(ClipRect: TRect); virtual;
    procedure NativeHookB0; virtual;
    procedure PrepareRegionDraw(ClipRect: TRect); virtual;
    procedure NativeHookBC(Rect: TRect); virtual;
    procedure LoadFromBlock(Block: TBlockParEC); virtual;
    procedure UpdateAutoGeometry; virtual;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure FreeOwnedChildren;
    procedure AttachOwnedChild(Child: TObjectGI);
    procedure InsertOwnedChildByDepth(Child: TObjectGI; NewDepth: Double);
    procedure FreeOwnedChild(Child: TObjectGI);
    procedure UnlinkOwnedChild(Child: TObjectGI);
    procedure Reparent(NewParent: TObjectGI);
    procedure SetMouseViewUpdates(Enabled: Boolean);
    procedure UpdateAbsolutePosition;
    procedure UpdateSubtreeHitBounds;
    procedure SetHelpCallbackRecursive(Callback: TObjectHelpEventGI);
    function OffsetChildRect(Rect: TRect; ModeW: Boolean): TRect;
    procedure SetPositionModeW(Enabled: Boolean);
    procedure SetName(const Name: WideString);
    function FindDeepestChildAtPoint(Point: TPoint): TObjectGI;
    function IsOccludedAtPoint(Point: TPoint): Boolean;
    function ContainsPoint(Point: TPoint): Boolean;
    function HitTestCursor: Boolean;
    function FindByNameRecursive(const Name: WideString): TObjectGI;
    procedure DispatchNamedEvent(EventKind: TNamedControlEventGI; Param1: Integer; Param2: Integer);
    procedure InvalidateChildren(IncludePanels: Boolean);
    procedure ReloadFromBlock;
  private
    DepthHint, PreviousDepthHint: TObjectGI;
  end;

  PCursorStateGI = PointerToTCursorStateGI;

  TFormSoundGroup = class(TObjectEx)
    Section: Integer;
    MinDelayMs: Integer;
    MaxDelayMs: Integer;
    NextPlayTick: Cardinal;
    TotalWeight: Integer;
    Sounds: TStringsEC;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure LoadFromBlock(Block: TBlockParEC);
    procedure ScheduleNextPlayback;
    procedure PlayIfDue;
  end;

  PCallbackTimerGI = PointerToTCallbackTimerGI;

  // Callback payloads follow pointer width; delays and ticks remain 32-bit.
  TCallbackTimerEventGI = procedure(Timer: PCallbackTimerGI; UserData: PtrInt) of object;

  TCallbackTimerGI = record
    Callback: TCallbackTimerEventGI;
    UserData: PtrInt;
    RepeatMs: Integer;
    DueTick: Cardinal;
    Prev: PCallbackTimerGI;
    Next: PCallbackTimerGI;
  end;

  TMessageLoopGI = class(TObjectEx)
    RegisteredLoopName: WideString;
    ParentLoop: TMessageLoopGI;
    ChildLoop: TMessageLoopGI;
    DebugControl: TObjectGI;
    StatusLabel: TObjectGI;
    RootUiObject: TObjectGI;
    ContentPanel: TObjectGI;
    BackgroundPanel: TObjectGI;
    OverlayPanel: TObjectGI;
    CursorControl: TObjectGI;
    FocusedControl: TObjectGI;
    HoveredControl: TObjectGI;
    HelpLabel: TObjectGI;
    RegionDrawControl: TObjectGI;
    MouseViewUpdateControls: TList;
    RegionDrawPending: Boolean;
    ViewportRect: TRect;
    UpdateRectsEnabled: Boolean;
    UpdateRects: TArrayRectGR;
    ExitCode: Integer;
    CaretBlinkOn: Boolean;
    TimerTick: Cardinal;
    FirstTimer: PCallbackTimerGI;
    LastTimer: PCallbackTimerGI;
    TimerHeads: array[0..127] of PCallbackTimerGI;
    NextTimerToProcess: PCallbackTimerGI;
    LastObservedTimerTick: Cardinal;
    PendingRedraw: Boolean;
    ContinuousLoop: Boolean;
    FramesPerSecond: Integer;
    PlayTransitionSounds: Boolean;
    OpenSoundName: WideString;
    CloseSoundName: WideString;
    SoundSection: Integer;
    SoundGroupList: TList;
    TransientControl: TObjectGI;
    TransientData: TObject;
    IsOpen: Boolean;
    SavedBackgroundControl: TObjectGI;
    DeferredCodeBlocks: TList;
    RefreshMouseAfterCode: Boolean;
    TouchDragKind: TTouchDragKindGI;
    TouchButton: Cardinal;
    TouchAnchor, TouchPosition: TPoint;
    // Borrowed controls owned by the UI tree; their destructors clear these references.
    TouchScrollControl: TObjectGI;
    // Retained after physical release so the synthesized click validates the same owner.
    TouchPressControl: TObjectGI;
    // Suppresses the queued click after a hold, drag or cancellation, until the next touch.
    TouchPressConsumed: Boolean;
    TouchScrollX, TouchScrollY: Double;
    PanWheelRemainder: Double;
    GesturePanValid: Boolean;
    TouchPinchAllowed: Boolean;
    GesturePanX, GesturePanY: Double;
    GesturePanPosition: TPoint;
    function Run: Integer; virtual;
    procedure ProcessWindowMessage(Message: Cardinal; WParam: Cardinal; LParam: Integer); virtual;
    function RunContinuous: Integer; virtual;
    procedure AdvanceTimerTick; virtual;
    procedure DrawFrame; virtual;
    procedure DrawLoopFrame; virtual;
    procedure Present; virtual;
    procedure ProcessNamedControlEvent(ControlName: WideString; EventKind: TNamedControlEventGI; Param1: Integer; Param2: Integer); virtual;
    procedure OnOpen; virtual;
    procedure OnClose; virtual;
    procedure ProcessCallbackTimers; virtual;
    procedure SelectMusic; virtual;
    procedure ProcessMouseWheel(KeyState: Cardinal; Point: TPoint; Delta: Integer); virtual;
    function CanPanGesture(Point: TPoint): Boolean; virtual;
    function DeferTouchDrag(Point: TPoint): Boolean; virtual;
    procedure ProcessPanGesture(DX, DY: Double; Point: TPoint); virtual;
    procedure ProcessPinchGesture(Factor: Double; Point: TPoint); virtual;
    procedure EndPinchGesture; virtual;
    function AccumulatePanGesture(DX, DY: Double; Position: TPoint): TPoint;
    procedure CancelTouchPress;
    procedure CancelPointerInput; virtual;
    procedure InitializeLayout; virtual;
    procedure UpdateActionCursor(CanTake: Boolean); virtual;
    function GetActionParentLoop: TMessageLoopGI; virtual;
    procedure ExecuteUiCode(Block: TBlockParEC; Key: Cardinal); virtual;
    constructor Create;
    destructor Destroy; override;
    procedure ResetRuntime;
    procedure QueueUpdateRect(Rect: TRect);
    procedure InvalidateViewport;
    function FindMouseViewUpdateControl(Control: TObjectGI): Integer;
    procedure AddMouseViewUpdateControl(Control: TObjectGI);
    procedure RemoveMouseViewUpdateControl(Control: TObjectGI);
    procedure InvalidateMouseViewControls;
    procedure DrawWithPopups(Draw: TThreadMethod);
    procedure DrawQueuedUpdateRects; virtual;
    procedure DrawQueuedControlRects;
    procedure FinishQueuedDraw;
    procedure RequestClose(ResultCode: Integer);
    procedure SetHelpCallback(Callback: TObjectHelpEventGI);
    function GetByName(const Name: WideString): TObjectGI;
    function FindControlByPath(const Path: WideString): TObjectGI;
    procedure SetFocusedControl(Control: TObjectGI);
    procedure SetHoveredControl(Control: TObjectGI);
    function ScheduleCallbackTimer(
        DelayMs: Integer;
        RepeatMs: Integer;
        Callback: TCallbackTimerEventGI;
        UserData: PtrInt = 0
    ): PCallbackTimerGI;
    procedure CancelCallbackTimer(Timer: PCallbackTimerGI);
    procedure UpdateCallbackTimer(Timer: PCallbackTimerGI; DelayMs: Integer; RepeatMs: Integer);
    procedure RefreshTimerTick;
    procedure SetCursorImage(const ImagePath: WideString; HotSpot: TPoint);
    procedure SetCursorByName(const Name: WideString);
    function IsCursorImageSelected(const RegisteredName: WideString): Boolean;
    function IsCursorActive: Boolean;
    procedure SetCursorActive(Enabled: Boolean);
    procedure CaptureCursorState(State: PCursorStateGI);
    procedure RestoreCursorState(State: PCursorStateGI);
    procedure UpdateCursorPosition;
    function GetCursorPoint: TPoint;
    function GetScrollMousePoint(out Point: TPoint): Boolean;
    procedure SetSystemCursorPosition(Point: TPoint);
    function ConsumeTimerTickChange: Boolean;
    function QueryPointOcclusionState(Point: TPoint; IgnoreControl: TObjectGI; StartControl: TObjectGI): Integer;
    procedure ClearTransientControl;
    procedure InvalidateTransientControl;
    procedure InitializeDefaults;
    procedure InitializeFromConfig(ConfigRoot: TBlockParEC; const ScreenName: WideString);
    procedure QueueUiCode(Block: TBlockParEC; RefreshMouse: Boolean);
    procedure RefreshMouseDispatch;
  protected
    procedure ResetUpdateClock;
  private
    LastUpdateTick: QWord;
    PendingUpdateMs: Integer;
    procedure UnlinkCallbackTimer(Timer: PCallbackTimerGI);
    procedure InsertCallbackTimer(Timer: PCallbackTimerGI; DueTick: Cardinal);
  end;

var

  MessageLoopStack: TList = nil;

  LastMousePosition: TPoint;

function ScaleClipRect(const Rect: TRect; Scale: Single): TRect;

procedure PushMessageLoop(Loop: TMessageLoopGI);

procedure PopMessageLoop(Loop: TMessageLoopGI);

procedure ResumeMessageLoop;

implementation

uses
  GameDiagnostics,
  Math,
  GameGraphics,
  GameWindow,
  PopUp,
  BreakMessageGIException,
  EC_Mem,
  GameSystem,
  GameInput,
  GI_Cursor,
  GI_Label,
  GI_Main,
  GI_Panel,
  GI_GraphBuf,
  GlobalsV,
  Globals,
  GR_Main,
  GR_GraphBuf,
  SysUtils,
  aMyFunction,
  GR_Sound,
  GR_Music;

procedure PushMessageLoop(Loop: TMessageLoopGI);
begin
  if MessageLoopStack = nil then
    MessageLoopStack := TList.Create;
  if MessageLoopStack.Count > 0 then
    TMessageLoopGI(MessageLoopStack[MessageLoopStack.Count - 1]).CancelPointerInput;
  // A touch tap queues down and up together. If down opens a modal, discard
  // the remaining gesture instead of releasing it into the new screen.
  CancelGamePointerInput;
  MessageLoopStack.Add(Loop);
end;

procedure PopMessageLoop(Loop: TMessageLoopGI);
begin
  if (MessageLoopStack = nil) or (MessageLoopStack.Count < 1) then
    RaiseWideMessage('ML 1');
  if MessageLoopStack[MessageLoopStack.Count - 1] <> Loop then
    RaiseWideMessage('ML 2');
  // Screen-owned state is cancelled before teardown in Run/RunContinuous.
  // This also runs while unwinding exceptions, when controls may be gone.
  CancelGamePointerInput;
  MessageLoopStack.Delete(MessageLoopStack.Count - 1);
  ResumeMessageLoop;
end;

procedure ResumeMessageLoop;
begin
  // A continuous loop advances its simulation only while it is active.
  // Discard time spent in a modal or suspended in the event pump.
  if (MessageLoopStack <> nil) and (MessageLoopStack.Count > 0) then
    TMessageLoopGI(MessageLoopStack.Last).ResetUpdateClock;
end;

constructor TObjectGI.Create(Owner: TObjectGI);
begin
  inherited Create;
  DisplayScale := 1;
  ChildWorldScale := 1;
  Active := True;
  HitTestDisabled := False;
  MouseBlocking := False;
  MouseBlockingTest := True;
  AutoOffsetEnabled := False;
  AutoOffsetScale.X := 0;
  AutoOffsetScale.Y := 0;
  if Owner <> nil then
    Owner.AttachOwnedChild(Self);
  OnKeyDownCode := nil;
  OnMouseEnterCode := nil;
  OnMouseLeaveCode := nil;
  OnRightButtonDownCode := nil;
end;

destructor TObjectGI.Destroy;
begin
  if MessageLoop <> nil then
  begin
    MessageLoop.RemoveMouseViewUpdateControl(Self);
    if MessageLoop.FocusedControl = Self then
      MessageLoop.SetFocusedControl(nil);
    if MessageLoop.HoveredControl = Self then
      MessageLoop.HoveredControl := nil;
    if MessageLoop.TouchScrollControl = Self then
    begin
      MessageLoop.TouchScrollControl := nil;
      MessageLoop.TouchDragKind := tdNone;
    end;
    if MessageLoop.TouchPressControl = Self then
    begin
      MessageLoop.TouchPressControl := nil;
      MessageLoop.TouchPressConsumed := True;
    end;
  end;
  Clear;
  FreeOwnedChildren;
  if Parent <> nil then
    Parent.UnlinkOwnedChild(Self);
  if Assigned(DestroyNotify) then
    DestroyNotify(Self);
  inherited Destroy;
end;

procedure TObjectGI.FreeOwnedChildren;
begin
  while LastChild <> nil do
    FreeOwnedChild(FirstChild);
end;

procedure TObjectGI.Clear;
begin
  DisplayScale := 1;
  ChildWorldScale := 1;
  LocalPosition.X := 0;
  LocalPosition.Y := 0;
  ClientSize.X := 0;
  ClientSize.Y := 0;
  OriginPoint.X := 0;
  OriginPoint.Y := 0;
  if (Parent <> nil) and (Depth <> 0) then
  begin
    Parent.DepthHint := nil;
    Parent.PreviousDepthHint := nil;
  end;
  Depth := 0;
  PositionModeW := False;
  Active := True;
  HitTestDisabled := False;
  ConfigPath := '';
  MouseBlocking := False;
  MouseBlockingTest := True;
end;

procedure TObjectGI.AttachOwnedChild(Child: TObjectGI);
begin
  if LastChild <> nil then
    LastChild.NextSibling := Child;
  Child.PrevSibling := LastChild;
  Child.NextSibling := nil;
  LastChild := Child;
  if FirstChild = nil then
    FirstChild := Child;
  Child.Parent := Self;
  Child.MessageLoop := MessageLoop;
end;

procedure TObjectGI.InsertOwnedChildByDepth(Child: TObjectGI; NewDepth: Double);
var
  BeforeChild: TObjectGI;
begin
  Child.Depth := NewDepth;
  // Salvos alternate between two layers (weapons and damage labels).
  // Each hint is the first match for its depth. A higher layer goes
  // before it and a lower one after it, so only ties replace a match.
  BeforeChild := DepthHint;
  if (BeforeChild = nil) or (BeforeChild.Depth <> NewDepth) then
  begin
    BeforeChild := PreviousDepthHint;
    PreviousDepthHint := DepthHint;
    if (BeforeChild = nil) or (BeforeChild.Depth <> NewDepth) then
    begin
      BeforeChild := FirstChild;
      while (BeforeChild <> nil) and not (BeforeChild.Depth <= NewDepth) do
        BeforeChild := BeforeChild.NextSibling;
    end;
  end;
  DepthHint := Child;
  if BeforeChild <> nil then
  begin
    Child.PrevSibling := BeforeChild.PrevSibling;
    Child.NextSibling := BeforeChild;
    if BeforeChild.PrevSibling <> nil then
      BeforeChild.PrevSibling.NextSibling := Child;
    BeforeChild.PrevSibling := Child;
    if FirstChild = BeforeChild then
      FirstChild := Child;
    Child.Parent := Self;
    Child.MessageLoop := MessageLoop;
  end
  else
    AttachOwnedChild(Child);
end;

procedure TObjectGI.FreeOwnedChild(Child: TObjectGI);
begin
  UnlinkOwnedChild(Child);
  Child.Free;
end;

procedure TObjectGI.UnlinkOwnedChild(Child: TObjectGI);
begin
  if DepthHint = Child then
  begin
    DepthHint := PreviousDepthHint;
    PreviousDepthHint := nil;
  end
  else if PreviousDepthHint = Child then
    PreviousDepthHint := nil;
  if Child.PrevSibling <> nil then
    Child.PrevSibling.NextSibling := Child.NextSibling;
  if Child.NextSibling <> nil then
    Child.NextSibling.PrevSibling := Child.PrevSibling;
  if LastChild = Child then
    LastChild := Child.PrevSibling;
  if FirstChild = Child then
    FirstChild := Child.NextSibling;
  Child.Parent := nil;
end;

procedure TObjectGI.Reparent(NewParent: TObjectGI);
begin
  Parent.UnlinkOwnedChild(Self);
  NewParent.InsertOwnedChildByDepth(Self, Depth);
end;

procedure TObjectGI.SetMouseViewUpdates(Enabled: Boolean);
begin
  if Enabled = True then
    MessageLoop.AddMouseViewUpdateControl(Self)
  else
    MessageLoop.RemoveMouseViewUpdateControl(Self);
end;

procedure TObjectGI.UpdateAbsolutePosition;
var
  Child: TObjectGI;
begin
  if Parent <> nil then
    AbsolutePosition := Parent.GetChildAbsolutePosition(LocalPosition, PositionModeW)
  else
  begin
    AbsolutePosition.X := LocalPosition.X;
    AbsolutePosition.Y := LocalPosition.Y;
  end;
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active = True then
      Child.UpdateAbsolutePosition;
    Child := Child.NextSibling;
  end;
end;

function TObjectGI.GetChildAbsolutePosition(LocalPosition: TPoint; ModeW: Boolean): TPoint;
begin
  Result.X := AbsolutePosition.X + LocalPosition.X;
  Result.Y := AbsolutePosition.Y + LocalPosition.Y;
end;

procedure TObjectGI.UpdateHitTestBounds;
begin
  HitTestBounds :=
      Classes.Rect(
          AbsolutePosition.X - OriginPoint.X,
          AbsolutePosition.Y - OriginPoint.Y,
          AbsolutePosition.X - OriginPoint.X + ClientSize.X,
          AbsolutePosition.Y - OriginPoint.Y + ClientSize.Y
      );
end;

procedure TObjectGI.UpdateSubtreeHitBounds;
var
  Child: TObjectGI;
begin
  UpdateHitTestBounds;
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active = True then
      Child.UpdateSubtreeHitBounds;
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.SetHelpCallbackRecursive(Callback: TObjectHelpEventGI);
var
  Child: TObjectGI;
begin
  if (HelpText <> '') or Assigned(HelpCallback) then
    HelpCallback := Callback;
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.SetHelpCallbackRecursive(Callback);
    Child := Child.NextSibling;
  end;
end;

function TObjectGI.OffsetChildRect(Rect: TRect; ModeW: Boolean): TRect;
begin
  if not ModeW then
  begin
    Result.Left := LocalPosition.X + Rect.Left;
    Result.Top := LocalPosition.Y + Rect.Top;
    Result.Right := LocalPosition.X + Rect.Right;
    Result.Bottom := LocalPosition.Y + Rect.Bottom;
  end
  else
  begin
    Result.Left := LocalPosition.X + Rect.Left - ScrollOffset.X;
    Result.Top := LocalPosition.Y + Rect.Top - ScrollOffset.Y;
    Result.Right := LocalPosition.X + Rect.Right - ScrollOffset.X;
    Result.Bottom := LocalPosition.Y + Rect.Bottom - ScrollOffset.Y;
  end;
end;

procedure TObjectGI.SetPosition(Position: TPoint);
begin
  if (LocalPosition.X = Position.X) and (LocalPosition.Y = Position.Y) then
    Exit;
  if not Active then
    LocalPosition := Position
  else
  begin
    Invalidate;
    LocalPosition := Position;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
  end;
end;

procedure TObjectGI.SetDepth(NewDepth: Double);
var
  Owner: TObjectGI;
begin
  Owner := Parent;
  if (Owner = nil) or (Depth = NewDepth) then
    Exit;
  Owner.UnlinkOwnedChild(Self);
  Owner.InsertOwnedChildByDepth(Self, NewDepth);
  Invalidate;
end;

procedure TObjectGI.SetDepthByName(const Name: WideString);
var
  Value: WideString;
begin
  Value := UiDepthConfig.GetParamOrMarker(Name);
  if Value <> '' then
    SetDepth(ExtractDecimalToSingleW(Value))
  else
    SetDepth(ExtractDecimalToSingleW(Name));
end;

procedure TObjectGI.SetSize(Size: TPoint);
begin
  if (ClientSize.X = Size.X) and (ClientSize.Y = Size.Y) then
    Exit;
  if not Active then
    ClientSize := Size
  else
  begin
    Invalidate;
    ClientSize := Size;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
  end;
end;

procedure TObjectGI.SetOrigin(Origin: TPoint);
begin
  if (OriginPoint.X = Origin.X) and (OriginPoint.Y = Origin.Y) then
    Exit;
  if not Active then
    OriginPoint := Origin
  else
  begin
    Invalidate;
    OriginPoint := Origin;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
  end;
end;

procedure TObjectGI.SetPositionModeW(Enabled: Boolean);
begin
  if PositionModeW = Enabled then
    Exit;
  if not Active then
    PositionModeW := Enabled
  else
  begin
    Invalidate;
    PositionModeW := Enabled;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
  end;
end;

procedure TObjectGI.SetConfigPath(const Path: WideString);
begin
  LoadFromConfigPath(Path);
  ConfigPath := Path;
end;

function TObjectGI.GetLocalBounds: TRect;
begin
  Result.Left := LocalPosition.X - OriginPoint.X;
  Result.Top := LocalPosition.Y - OriginPoint.Y;
  Result.Right := LocalPosition.X - OriginPoint.X + ClientSize.X;
  Result.Bottom := LocalPosition.Y - OriginPoint.Y + ClientSize.Y;
end;

procedure TObjectGI.SetName(const Name: WideString);
begin
  ControlName := Name;
end;

procedure TObjectGI.SetActive(Enabled: Boolean);
begin
  if Active = Enabled then
    Exit;
  if Enabled = True then
  begin
    Active := Enabled;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
    OnActivate;
  end
  else
  begin
    Invalidate;
    Active := Enabled;
    OnDeactivate;
  end;
end;

procedure TObjectGI.SetHitTestDisabled(Disabled: Boolean);
begin
  if HitTestDisabled = Disabled then
    Exit;
  if Disabled = True then
  begin
    HitTestDisabled := Disabled;
    UpdateAbsolutePosition;
    UpdateSubtreeHitBounds;
    Invalidate;
    OnActivate;
  end
  else
  begin
    Invalidate;
    HitTestDisabled := Disabled;
    OnDeactivate;
  end;
end;

function TObjectGI.FindDeepestChildAtPoint(Point: TPoint): TObjectGI;
var
  Child: TObjectGI;
begin
  Child := LastChild;
  while Child <> nil do
  begin
    if Child.ContainsPoint(Point) then
    begin
      Result := Child.FindDeepestChildAtPoint(Point);
      Exit;
    end;
    Child := Child.PrevSibling;
  end;
  Result := Self;
end;

function TObjectGI.IsOccludedAtPoint(Point: TPoint): Boolean;
begin
  if MessageLoop.QueryPointOcclusionState(Point, Self, nil) = 1 then
    Result := True
  else
    Result := False;
end;

procedure TObjectGI.QueueImageLoad(PendingLoads: TList);
begin
end;

procedure TObjectGI.ProcessMouseMove(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if Assigned(MouseMoveCallback) then
    MouseMoveCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and not Child.ContainsPoint(Point) and (Child.MouseInside = True) then
      Child.OnMouseLeave;
    Child := Child.NextSibling;
  end;
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
    begin
      if Child.MouseInside = False then
        Child.OnMouseEnter;
      Child.ProcessMouseMove(KeyState, Point);
      DispatchNamedEvent(nceMouseMove, Point.X, Point.Y);
    end;
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.OnMouseEnter;
begin
  if Assigned(MouseEnterCallback) then
    MouseEnterCallback(Self);
  if OnMouseEnterCode <> nil then
    MessageLoop.QueueUiCode(OnMouseEnterCode, False);
  MouseInside := True;
  if HelpText <> '' then
    if MessageLoop.HelpLabel <> nil then
      (MessageLoop.HelpLabel as TLabelGI).SetText(HelpText);
end;

procedure TObjectGI.OnMouseLeave;
var
  Child: TObjectGI;
begin
  if Assigned(MouseLeaveCallback) then
    MouseLeaveCallback(Self);
  if OnMouseLeaveCode <> nil then
    MessageLoop.QueueUiCode(OnMouseLeaveCode, False);
  MouseInside := False;
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and (Child.MouseInside = True) then
      Child.OnMouseLeave;
    Child := Child.NextSibling;
  end;
  if HelpText <> '' then
    if MessageLoop.HelpLabel <> nil then
      (MessageLoop.HelpLabel as TLabelGI).SetText('');
end;

procedure TObjectGI.OnActivate;
var
  Child: TObjectGI;
begin
  if Assigned(ActivateCallback) then
    ActivateCallback(Self);
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active = True then
      Child.OnActivate;
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.OnDeactivate;
var
  Child: TObjectGI;
begin
  if Assigned(DeactivateCallback) then
    DeactivateCallback(Self);
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.OnDeactivate;
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.CancelPointerInput;
var
  Child: TObjectGI;
begin
  // Cancellation must never call release/hover callbacks: those can activate
  // buttons or issue orders. Controls reset only their transient press state.
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.CancelPointerInput;
    Child := Child.NextSibling;
  end;
end;

function TObjectGI.GetTouchInteraction: TTouchInteractionGI;
begin
  Result := TouchInteraction;
end;

function FindTouchPressOwner(Control: TObjectGI): TObjectGI;
begin
  Result := nil;
  while Control <> nil do
  begin
    // State images use their stable parent as the tap owner. Buttons embedded
    // in sliders instead participate in the slider's captured drag.
    if Control.GetTouchInteraction in [tiDrag, tiHorizontalDrag] then
      Exit(nil);
    if (Result = nil) and (Control.GetTouchInteraction in [tiTap, tiHold]) then
      Result := Control;
    Control := Control.Parent;
  end;
end;

function TObjectGI.AllowsTouchActivation: Boolean;
var
  Owner: TObjectGI;
begin
  Result := True;
  if not GamePointerInputIsTouch then
    Exit;
  Owner := FindTouchPressOwner(Self);
  Result := (Owner = nil) or (MessageLoop.TouchPressControl = Owner);
end;

function TObjectGI.TouchPressContains(Point: TPoint): Boolean;
begin
  Result := ContainsPoint(Point) and not IsOccludedAtPoint(Point);
end;

function TObjectGI.BeginTouchPress(Point: TPoint): Boolean;
begin
  Result := TouchPressContains(Point);
end;

procedure TObjectGI.CancelTouchPress;
begin
end;

procedure TObjectGI.ScrollByTouch(DX, DY: Double; var RemainderX, RemainderY: Double);
begin
end;

procedure TObjectGI.ProcessLeftButtonDown(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if AllowsTouchActivation and Assigned(LeftButtonDownCallback) then
    LeftButtonDownCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessLeftButtonDown(KeyState, Point);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.ProcessLeftButtonUp(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if AllowsTouchActivation and Assigned(LeftButtonUpCallback) then
    LeftButtonUpCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessLeftButtonUp(KeyState, Point);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.ProcessRightButtonDown(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if Assigned(RightButtonDownCallback) then
    RightButtonDownCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessRightButtonDown(KeyState, Point);
    Child := Child.NextSibling;
  end;
  if OnRightButtonDownCode <> nil then
    MessageLoop.QueueUiCode(OnRightButtonDownCode, False);
end;

procedure TObjectGI.ProcessRightButtonUp(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if Assigned(RightButtonUpCallback) then
    RightButtonUpCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessRightButtonUp(KeyState, Point);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.ProcessLeftButtonDoubleClick(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if AllowsTouchActivation and Assigned(LeftButtonDoubleClickCallback) then
    LeftButtonDoubleClickCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessLeftButtonDoubleClick(KeyState, Point);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.ProcessRightButtonDoubleClick(KeyState: Cardinal; Point: TPoint);
var
  Child: TObjectGI;
begin
  if Assigned(RightButtonDoubleClickCallback) then
    RightButtonDoubleClickCallback(Self, KeyState, Point);
  Child := FirstChild;
  while Child <> nil do
  begin
    if (Child.Active = True) and Child.ContainsPoint(Point) then
      Child.ProcessRightButtonDoubleClick(KeyState, Point);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.BroadcastKeyDown(Key: Cardinal);
var
  Child: TObjectGI;
begin
  if OnKeyDownCode <> nil then
    MessageLoop.ExecuteUiCode(OnKeyDownCode, Key);
  if Assigned(KeyDownCallback) then
    KeyDownCallback(Self, Key);
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.BroadcastKeyDown(Key);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.BroadcastKeyUp(Key: Cardinal);
var
  Child: TObjectGI;
begin
  if Assigned(KeyUpCallback) then
    KeyUpCallback(Self, Key);
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.BroadcastKeyUp(Key);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.OnHoverGained;
begin
end;

procedure TObjectGI.OnHoverLost;
begin
end;

procedure TObjectGI.OnFocusGained;
begin
end;

procedure TObjectGI.OnFocusLost;
begin
end;

procedure TObjectGI.ProcessKeyDown(Key: Integer);
begin
end;

procedure TObjectGI.ProcessCharacter(Character: WideChar);
begin
end;

procedure TObjectGI.OnCaretBlink;
begin
end;

function TObjectGI.ContainsPoint(Point: TPoint): Boolean;
begin
  if (Active = False) or (HitTestDisabled = True) then
  begin
    Result := False;
    Exit;
  end;
  Point := ScreenToLogicalPoint(Point);
  if (Point.X >= HitTestBounds.Left)
      and (Point.Y >= HitTestBounds.Top)
      and (Point.X < HitTestBounds.Right)
      and (Point.Y < HitTestBounds.Bottom) then
    Result := True
  else
    Result := False;
end;

function TObjectGI.HitTestCursor: Boolean;
begin
  Result := ContainsPoint(MessageLoop.GetCursorPoint);
end;

function TObjectGI.FindByNameRecursive(const Name: WideString): TObjectGI;
var
  Child, Found: TObjectGI;
begin
  if ControlName = Name then
  begin
    Result := Self;
    Exit;
  end;
  Child := FirstChild;
  while Child <> nil do
  begin
    Found := Child.FindByNameRecursive(Name);
    if Found <> nil then
    begin
      Result := Found;
      Exit;
    end;
    Child := Child.NextSibling;
  end;
  Result := nil;
end;

function TObjectGI.ToLocalPoint(Point: TPoint): TPoint;
begin
  Result := LogicalToLocalPoint(ScreenToLogicalPoint(Point));
end;

function TObjectGI.LogicalToLocalPoint(Point: TPoint): TPoint;
begin
  Result.X := Point.X - AbsolutePosition.X;
  Result.Y := Point.Y - AbsolutePosition.Y;
end;

function TObjectGI.ToAbsolutePoint(Point: TPoint): TPoint;
begin
  Result.X := Point.X + AbsolutePosition.X;
  Result.Y := Point.Y + AbsolutePosition.Y;
  Result := LogicalToScreenPoint(Result);
end;

function TObjectGI.GetDisplayScale: Single;
var
  Control: TObjectGI;
begin
  Result := 1;
  Control := Self;
  while Control <> nil do
  begin
    Result := Result * Control.DisplayScale;
    if Control.PositionModeW and (Control.Parent <> nil) then
      Result := Result * Control.Parent.ChildWorldScale;
    Control := Control.Parent;
  end;
end;

function TObjectGI.ScreenToLogicalPoint(Point: TPoint): TPoint;
var
  Scale: Single;
begin
  Scale := GetDisplayScale;
  if Scale = 1 then
    Exit(Point);
  Result.X := Floor(Point.X / Scale);
  Result.Y := Floor(Point.Y / Scale);
end;

function TObjectGI.LogicalToScreenPoint(Point: TPoint): TPoint;
var
  Scale: Single;
begin
  Scale := GetDisplayScale;
  if Scale = 1 then
    Exit(Point);
  Result.X := Round(Point.X * Scale);
  Result.Y := Round(Point.Y * Scale);
end;

procedure TObjectGI.DispatchNamedEvent(EventKind: TNamedControlEventGI; Param1, Param2: Integer);
begin
  if Length(ControlName) > 0 then
    MessageLoop.ProcessNamedControlEvent(ControlName, EventKind, Param1, Param2);
end;

procedure TObjectGI.InvalidateRect(Rect: TRect);
var
  Intersection, First, Second: TRect;
begin
  if Active <> True then
    Exit;
  if GetDisplayScale <> 1 then
  begin
    // Parent dirty rectangles use normal coordinates and would clip enlarged
    // pixels. Redraw the complete normal viewport for scaled subtrees.
    MessageLoop.InvalidateViewport;
    Exit;
  end;
  if Parent = nil then
    MessageLoop.QueueUpdateRect(Rect)
  else
  begin
    First := Parent.OffsetChildRect(Rect, PositionModeW);
    Second := Parent.OffsetChildRect(GetLocalBounds, PositionModeW);
    if IntersectRects(Intersection, First, Second) then
      Parent.InvalidateRect(Intersection);
  end;
end;

procedure TObjectGI.Invalidate;
begin
  if MessageLoop.UpdateRectsEnabled and (Parent <> nil) and (Active = True) then
    InvalidateRect(GetLocalBounds);
end;

procedure TObjectGI.InvalidateChildren(IncludePanels: Boolean);
var
  Child: TObjectGI;
begin
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active then
    begin
      if not IncludePanels and (Child is TPanelGI) then
        Child.InvalidateChildren(IncludePanels)
      else
        Child.Invalidate;
    end;
    Child := Child.NextSibling;
  end;
end;

function ScaleClipRect(const Rect: TRect; Scale: Single): TRect;
begin
  if Scale = 1 then
    Exit(Rect);
  Result.Left := Floor(Rect.Left * Scale);
  Result.Top := Floor(Rect.Top * Scale);
  Result.Right := Ceil(Rect.Right * Scale);
  Result.Bottom := Ceil(Rect.Bottom * Scale);
end;

procedure DrawControl(Control: TObjectGI; ClipRect: TRect; Queued: Boolean);
var
  Saved: TGameGraphicsTransform;
  Scale: Single;
  Intersection: TRect;
begin
  Saved := GameGraphicsTransform;
  Scale := Control.GetDisplayScale;
  // Parent clipping is expressed in its logical coordinates. Change domains
  // before intersecting a child whose complete subtree has a display scale.
  ClipRect := ScaleClipRect(ClipRect, Saved.ScaleX / Scale);
  Intersection := ClipRect;
  if not Queued and not IntersectRects(Intersection, ClipRect, Control.HitTestBounds) then
    Exit;
  GameGraphicsTransform := GameGraphicsIdentityTransform;
  GameGraphicsTransform.ScaleX := Scale;
  GameGraphicsTransform.ScaleY := Scale;
  GameGraphicsTransform.PixelAligned := Scale <> 1;
  try
    if Queued then
      Control.DrawUpdateRects(Intersection)
    else
      Control.Draw(Intersection);
  finally
    GameGraphicsTransform := Saved;
  end;
end;

procedure TObjectGI.Draw(ClipRect: TRect);
var
  Child: TObjectGI;
begin
  if MessageLoop.PendingRedraw then
    Exit;
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active then
      DrawControl(Child, ClipRect, False);
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.DrawUpdateRects(ClipRect: TRect);
var
  RectNode: TRectGR;
  Child: TObjectGI;
  Stage: Integer;
  DrawRect, Intersection: TRect;
begin
  Stage := 0;
  Child := nil;
  try
    if IntersectRects(Intersection, ClipRect, HitTestBounds) then
    begin
      Stage := 1;
      Child := FirstChild;
      while Child <> nil do
      begin
        Stage := 2;
        if Child.Active then
          DrawControl(Child, Intersection, True);
        Child := Child.NextSibling;
      end;
      Stage := 3;
      if SkipOwnQueuedDraw = 0 then
      begin
        Stage := 4;
        RectNode := MessageLoop.UpdateRects.FirstRect;
        while RectNode <> nil do
        begin
          Stage := 5;
          if IntersectRects(DrawRect, ScaleClipRect(RectNode.Bounds, 1 / GameGraphicsTransform.ScaleX), Intersection) then
            DrawControl(Self, DrawRect, False);
          RectNode := RectNode.Next;
        end;
      end;
    end;
  except
    on E: Exception do
    begin
      if Child <> nil then
      begin
        AddGameExceptionContext(
            E,
            'TObjectGI.DrawEx; stage=' + IntToStr(Stage) + ', object=' + Child.ControlName + ' (' + Child.ClassName + ')'
        );
      end
      else
        AddGameExceptionContext(E, 'TObjectGI.DrawEx; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TObjectGI.NativeHookB0;
var
  Child: TObjectGI;
begin
  Child := FirstChild;
  while Child <> nil do
  begin
    if Child.Active then
      Child.NativeHookB0;
    Child := Child.NextSibling;
  end;
end;

procedure TObjectGI.PrepareRegionDraw(ClipRect: TRect);
begin
end;

procedure TObjectGI.NativeHookBC(Rect: TRect);
begin
end;

procedure TObjectGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
  Text: WideString;
  Count: Integer;
begin
  Block := UiStyleConfig.GetBlockByPath(Path);
  if Block.CountParams('Pos') > 0 then
  begin
    Text := Block.GetParam('Pos');
    Count := CountDelimitedPartsW(Text, ',');
    if Count >= 2 then
    begin
      LocalPosition.X := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
      LocalPosition.Y := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    end;
    if Count >= 3 then
      SetDepthByName(ExtractDelimitedPartW(Text, 2, ','));
    if Count >= 4 then
      if TrimWideString(ExtractDelimitedPartW(Text, 3, ',')) = 'w' then
        PositionModeW := True;
  end;
  if Block.CountParams('PosZ') > 0 then
    SetDepthByName(Block.GetParam('PosZ'));
  if Block.CountParams('Size') > 0 then
  begin
    Text := Block.GetParam('Size');
    ClientSize.X := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    ClientSize.Y := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
  end;
  if Block.CountParams('Sme') > 0 then
  begin
    Text := Block.GetParam('Sme');
    OriginPoint.X := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    OriginPoint.Y := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
  end;
  if Block.CountParams('Name') > 0 then
    ControlName := TrimWideString(Block.GetParam('Name'));
  if Block.CountParams('Help') > 0 then
    HelpText := LookupLocalizedTextByKey(TrimWideString(Block.GetParam('Help')));
  if Block.CountParams('Active') > 0 then
    if TrimWideString(Block.GetParam('Active')) = 'False' then
      Active := False;
  if Block.CountParams('MouseBlocking') > 0 then
    MouseBlocking := ParseEnabledNameGI(TrimWideString(Block.GetParam('MouseBlocking')));
  if Block.CountParams('MouseBlockingTest') > 0 then
    MouseBlockingTest := ParseEnabledNameGI(TrimWideString(Block.GetParam('MouseBlockingTest')));
  if Block.CountParams('MVUpdate') > 0 then
    SetMouseViewUpdates(ParseEnabledNameGI(TrimWideString(Block.GetParam('MVUpdate'))));
end;

procedure TObjectGI.LoadFromBlock(Block: TBlockParEC);
var
  Count: Integer;
  Text: WideString;

  procedure LoadConfiguredChildren(
      Block: TBlockParEC
  ); { Nested helper of TObjectGI.LoadFromBlock; creates recognized controls and descends through other blocks. }
  var
    Index, Count: Integer;
    Child: TObjectGI;
  begin
    Count := Block.GetBlockCount;
    for Index := 0 to Count - 1 do
    begin
      Child := CreateControlByName(Block.GetBlockNameByIndex(Index), Self);
      if Child <> nil then
        Child.LoadFromBlock(Block.GetBlockByIndex(Index))
      else if (Block.GetBlockNameByIndex(Index) <> 'OnPressCode')
          and (Block.GetBlockNameByIndex(Index) <> 'OnMouseEnterCode')
          and (Block.GetBlockNameByIndex(Index) <> 'OnMouseLeaveCode') then
        LoadConfiguredChildren(Block.GetBlockByIndex(Index));
    end;
  end;

begin
  Clear;
  LoadConfiguredChildren(Block);
  SourceBlock := Block;
  Depth := -1;
  SetDepth(0);
  if Block.CountParams('Style') > 0 then
    SetConfigPath(Block.GetParam('Style'));
  if Block.CountParams('Pos') > 0 then
  begin
    Text := Block.GetParam('Pos');
    Count := CountDelimitedPartsW(Text, ',');
    if Count >= 2 then
    begin
      LocalPosition.X := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
      LocalPosition.Y := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    end;
    if Count >= 3 then
      SetDepthByName(ExtractDelimitedPartW(Text, 2, ','));
    if Count >= 4 then
      if TrimWideString(ExtractDelimitedPartW(Text, 3, ',')) = 'w' then
        PositionModeW := True;
  end;
  if Block.CountParams('PosZ') > 0 then
    SetDepthByName(Block.GetParam('PosZ'));
  if Block.CountParams('Size') > 0 then
    SetSize(GetPointGI(Block.GetParam('Size')));
  if Block.CountParams('Sme') > 0 then
    SetOrigin(GetPointGI(Block.GetParam('Sme')));
  ControlName := '';
  if Block.CountParams('Name') > 0 then
    ControlName := TrimWideString(Block.GetParam('Name'));
  if Block.CountParams('Help') > 0 then
    HelpText := LookupLocalizedTextByKey(TrimWideString(Block.GetParam('Help')));
  Active := True;
  if Block.CountParams('Active') > 0 then
    if TrimWideString(Block.GetParam('Active')) = 'False' then
      Active := False;
  if Block.CountParams('MouseBlocking') > 0 then
    MouseBlocking := ParseEnabledNameGI(TrimWideString(Block.GetParam('MouseBlocking')));
  if Block.CountParams('MouseBlockingTest') > 0 then
    MouseBlockingTest := ParseEnabledNameGI(TrimWideString(Block.GetParam('MouseBlockingTest')));
  if Block.CountParams('MVUpdate') > 0 then
    SetMouseViewUpdates(ParseEnabledNameGI(TrimWideString(Block.GetParam('MVUpdate'))));
  if Block.CountParams('PosAutoCorrection') > 0 then
    AutoOffsetEnabled := ParseEnabledNameGI(TrimWideString(Block.GetParam('PosAutoCorrection')));
  if Block.CountParams('PosAutoCorrectionXCoef') > 0 then
    AutoOffsetScale.X := ExtractDecimalToSingleW(TrimWideString(Block.GetParam('PosAutoCorrectionXCoef')));
  if Block.CountParams('PosAutoCorrectionYCoef') > 0 then
    AutoOffsetScale.Y := ExtractDecimalToSingleW(TrimWideString(Block.GetParam('PosAutoCorrectionYCoef')));
  if Block.CountBlocks('OnKey') > 0 then
    OnKeyDownCode := Block.GetBlock('OnKey');
  if Block.CountBlocks('OnMouseEnterCode') > 0 then
    OnMouseEnterCode := Block.GetBlock('OnMouseEnterCode');
  if Block.CountBlocks('OnMouseLeaveCode') > 0 then
    OnMouseLeaveCode := Block.GetBlock('OnMouseLeaveCode');
  if Block.CountBlocks('OnMouseRightClick') > 0 then
    OnRightButtonDownCode := Block.GetBlock('OnMouseRightClick');
end;

procedure TObjectGI.ReloadFromBlock;
begin
  FreeOwnedChildren;
  LoadFromBlock(SourceBlock);
end;

procedure TObjectGI.UpdateAutoGeometry;
var
  Child: TObjectGI;
begin
  if AutoOffsetEnabled then
  begin
    LocalPosition.X := Round(ExtraScreenWidth * AutoOffsetScale.X + LocalPosition.X);
    LocalPosition.Y := Round(ExtraScreenHeight * AutoOffsetScale.Y + LocalPosition.Y);
  end;
  Child := FirstChild;
  while Child <> nil do
  begin
    Child.UpdateAutoGeometry;
    Child := Child.NextSibling;
  end;
end;

constructor TFormSoundGroup.Create;
begin
  inherited Create;
  Sounds := TStringsEC.Create;
end;

destructor TFormSoundGroup.Destroy;
begin
  Clear;
  Sounds.Free;
  Sounds := nil;
  inherited Destroy;
end;

procedure TFormSoundGroup.Clear;
begin
  Sounds.Clear;
  Section := 0;
end;

procedure TFormSoundGroup.LoadFromBlock(Block: TBlockParEC);
var
  Text: WideString;
  Index, Count: Integer;
begin
  Clear;
  TotalWeight := 0;
  Text := Block.GetParam('NextTime');
  MinDelayMs := StrToInt(ExtractDelimitedPartW(Text, 0, ',-'));
  MaxDelayMs := StrToInt(ExtractDelimitedPartW(Text, 1, ',-'));
  if Block.CountParams('Section') > 0 then
    Section := StrToInt(Block.GetParam('Section'));
  Count := Block.GetParamCount;
  for Index := 0 to Count - 1 do
  begin
    Text := Block.GetParamName(Index);
    if IsIntegerTextW(Text) then
    begin
      Sounds.Add(Block.GetParamValue(Index));
      Sounds.SetDataAt(Sounds.GetCount - 1, Pointer(ExtractDigitsToIntW(Text)));
      TotalWeight := TotalWeight + ExtractDigitsToIntW(Text);
    end;
  end;
end;

procedure TFormSoundGroup.ScheduleNextPlayback;
begin
  NextPlayTick := Cardinal(RandomIntRange(MinDelayMs, MaxDelayMs)) + GameTickCount;
end;

procedure TFormSoundGroup.PlayIfDue;
var
  Weight: Integer;
begin
  if GameTickCount > NextPlayTick then
  begin
    ScheduleNextPlayback;
    Weight := RandomIntRange(0, TotalWeight - 1);
    Sounds.First;
    while not Sounds.IsAtEnd do
    begin
      Weight := Weight - Integer(Sounds.GetCurrentData);
      if Weight < 0 then
        Break;
      Sounds.Next;
    end;
    SoundManager.PlaySound(Sounds.GetCurrentText);
  end;
end;

constructor TMessageLoopGI.Create;
begin
  inherited Create;
  // Animated controls can schedule callbacks while loading the screen layout.
  RefreshTimerTick;
  UpdateRects := TArrayRectGR.Create;
  MouseViewUpdateControls := TList.Create;
  UpdateRectsEnabled := True;
  SoundGroupList := TList.Create;
  PlayTransitionSounds := True;
  SavedBackgroundControl := nil;
  IsOpen := False;
  DeferredCodeBlocks := TList.Create;
  RefreshMouseAfterCode := False;
end;

destructor TMessageLoopGI.Destroy;
begin
  ResetRuntime;
  UpdateRects.Free;
  MouseViewUpdateControls.Free;
  SoundGroupList.Free;
  SoundGroupList := nil;
  DeferredCodeBlocks.Free;
  DeferredCodeBlocks := nil;
  inherited Destroy;
end;

procedure TMessageLoopGI.ResetRuntime;
var
  Index: Integer;
  Item: TObject;
begin
  if SoundGroupList <> nil then
  begin
    for Index := 0 to SoundGroupList.Count - 1 do
    begin
      Item := SoundGroupList[Index];
      Item.Free;
    end;
    SoundGroupList.Clear;
  end;
  if RootUiObject <> nil then
  begin
    RootUiObject.Free;
    RootUiObject := nil;
  end;
  CursorControl := nil;
  FocusedControl := nil;
  HoveredControl := nil;
  while FirstTimer <> nil do
    CancelCallbackTimer(LastTimer);
end;

procedure TMessageLoopGI.QueueUpdateRect(Rect: TRect);
var
  Intersection: TRect;
begin
  if UpdateRectsEnabled then
    if IntersectRects(Intersection, Rect, GameScreenRect) then
      UpdateRects.AddRect(Intersection);
end;

procedure TMessageLoopGI.InvalidateViewport;
begin
  QueueUpdateRect(Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight));
end;

function TMessageLoopGI.FindMouseViewUpdateControl(Control: TObjectGI): Integer;
var
  Index, Count: Integer;
begin
  Count := MouseViewUpdateControls.Count;
  for Index := 0 to Count - 1 do
    if MouseViewUpdateControls[Index] = Control then
    begin
      Result := Index;
      Exit;
    end;
  Result := -1;
end;

procedure TMessageLoopGI.AddMouseViewUpdateControl(Control: TObjectGI);
begin
  if FindMouseViewUpdateControl(Control) < 0 then
    MouseViewUpdateControls.Add(Control);
end;

procedure TMessageLoopGI.RemoveMouseViewUpdateControl(Control: TObjectGI);
var
  Index: Integer;
begin
  Index := FindMouseViewUpdateControl(Control);
  if Index >= 0 then
    MouseViewUpdateControls.Delete(Index);
end;

procedure TMessageLoopGI.InvalidateMouseViewControls;
var
  Count, Index: Integer;
  Control: TObjectGI;
begin
  Count := MouseViewUpdateControls.Count;
  for Index := 0 to Count - 1 do
  begin
    Control := MouseViewUpdateControls[Index];
    Control.Invalidate;
  end;
end;

procedure TMessageLoopGI.DrawWithPopups(Draw: TThreadMethod);
begin
  if PopupController = nil then
  begin
    Draw;
    Exit;
  end;
  RootUiObject.AttachOwnedChild(PopupController);
  try
    Draw;
  finally
    RootUiObject.UnlinkOwnedChild(PopupController);
    PopupController.MessageLoop := nil;
  end;
end;

procedure TMessageLoopGI.DrawQueuedUpdateRects;
var
  RectNode: TRectGR;
begin
  if CursorControl <> nil then
    (CursorControl as TCursorGI).RefreshVisibility;
  if RegionDrawPending and (RegionDrawControl <> nil) then
    RegionDrawControl.PrepareRegionDraw(RegionDrawControl.HitTestBounds);
  PendingRedraw := False;
  RectNode := UpdateRects.FirstRect;
  while RectNode <> nil do
  begin
    RootUiObject.Draw(RectNode.Bounds);
    RectNode := RectNode.Next;
  end;
end;

procedure TMessageLoopGI.DrawQueuedControlRects;
begin
  // Star map, arcade and film draw through this path instead of DrawFrame.
  if CursorControl <> nil then
    (CursorControl as TCursorGI).RefreshVisibility;
  if UpdateRects.FirstRect <> nil then
  begin
    PendingRedraw := True;
    RootUiObject.DrawUpdateRects(Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight));
  end;
end;

procedure TMessageLoopGI.FinishQueuedDraw;
begin
  RegionDrawPending := False;
end;

// UI deadlines are less than half a 32-bit tick cycle apart. Use the signed
// distance for queue ordering, waiting and dispatch, including across wrap.
function TimerDelta(Tick, BaseTick: Cardinal): Integer; inline;
begin
  Result := Integer(Tick - BaseTick);
end;

function TMessageLoopGI.Run: Integer;
var
  LastCaretTick, Tick: Cardinal;
  PresentNow: Boolean;
  WaitMs, TimerWait: Integer;
  Point: TPoint;
  Index: Integer;
  Stage: Integer;
  Background: TGraphBufGI;
begin
  Stage := 0;
  try
    PushMessageLoop(Self);
    try
      ExitCode := 0;
      ContinuousLoop := False;
      Stage := 2;
      // Setting the cursor can start its animation before OnOpen.
      RefreshTimerTick;
      SetCursorByName('Main');
      Stage := 3;
      GetGameMouse(Point);
      CursorControl.SetPosition(Point);
      if CustomCursorEnabled then
        SetCursorActive(True);
      Stage := 4;
      OnOpen;
      Stage := 5;
      RootUiObject.UpdateAbsolutePosition;
      RootUiObject.UpdateSubtreeHitBounds;
      QueueUpdateRect(ViewportRect);
      LastCaretTick := 0;
      CaretBlinkOn := False;
      Stage := 6;
      RootUiObject.OnActivate;
      if (ViewportRect.Right - ViewportRect.Left < GameScreenWidth) or (ViewportRect.Bottom - ViewportRect.Top < GameScreenHeight) then
      begin
        Stage := 7;
        if SavedBackgroundControl = nil then
          SavedBackgroundControl := TGraphBufGI.Create(BackgroundPanel, True);
        Stage := 8;
        Background := SavedBackgroundControl as TGraphBufGI;
        Background.SetDepth(1E30);
        Background.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
        Background.GraphBuf.LoadFromScreen(True);
      end;
      Stage := 9;
      for Index := 0 to SoundGroupList.Count - 1 do
        TFormSoundGroup(SoundGroupList[Index]).ScheduleNextPlayback;
      if PlayTransitionSounds and (OpenSoundName <> '') then
        SoundManager.PlaySound(OpenSoundName);
      Stage := 10;
      while (GR_WinMessage(ProcessWindowMessage) <> 0) and (ExitCode = 0) do
      begin
        if ApplyPendingDisplayChange then
          Break;
        Stage := 11;
        Tick := GameTickCount;
        if Tick - LastCaretTick > 200 then
        begin
          Stage := 12;
          LastCaretTick := Tick;
          if CaretBlinkOn = True then
            CaretBlinkOn := False
          else
            CaretBlinkOn := True;
          if FocusedControl <> nil then
            FocusedControl.OnCaretBlink;
        end;
        if not MemorySnapshotActive then
        begin
          Stage := 13;
          // Keep processing input and timers while the frame limiter waits.
          // Drawing here would enqueue another whole menu onto the same target.
          PresentNow := BeginFramePresentation;
          if PresentNow or (OffscreenTexture <> nil) then
          begin
            if OffscreenTexture <> nil then
              DrawOffscreenTexture
            else
              DrawWithPopups(DrawQueuedUpdateRects);
            FinishQueuedDraw;
            Stage := 17;
            if PresentNow then
              PresentUiFrame(Self);
          end;
          Stage := 19;
          if MusicEnabled and not MusicManager.HasSelectedMusic then
          begin
            Stage := 20;
            SelectMusic;
          end;
          Stage := 21;
          // A deferred draw must not wait for a distant callback. Once it
          // was presented, let an idle menu sleep until its timer or input.
          WaitMs := FrameWaitMs;
          if FirstTimer <> nil then
          begin
            TimerWait := TimerDelta(FirstTimer.DueTick, GameTickCount);
            if PresentNow or (TimerWait < WaitMs) then
              WaitMs := TimerWait;
          end;
          if (WaitMs > 0) and (ExitCode = 0) then
            WaitGameMessages(WaitMs);
          ProcessCallbackTimers;
          if PopupController <> nil then
            PopupController.AdvancePopups(TimerTick, Self);
          Stage := 22;
          for Index := 0 to SoundGroupList.Count - 1 do
            if (TFormSoundGroup(SoundGroupList[Index]).Section = 0) or (TFormSoundGroup(SoundGroupList[Index]).Section = SoundSection) then
              TFormSoundGroup(SoundGroupList[Index]).PlayIfDue;
        end;
      end;
      Stage := 23;
      CancelPointerInput;
      try
        RootUiObject.OnMouseLeave;
        RefreshMouseAfterCode := False;
        for Index := 0 to DeferredCodeBlocks.Count - 1 do
          ExecuteUiCode(TBlockParEC(DeferredCodeBlocks[Index]), 0);
        DeferredCodeBlocks.Clear;
      except
        on E: EBreakMessageGI do
          ;
      end;
      RootUiObject.OnDeactivate;
      if CustomCursorEnabled then
        SetCursorActive(False);
      Stage := 24;
      if PlayTransitionSounds and (CloseSoundName <> '') then
        SoundManager.PlaySound(CloseSoundName);
      Stage := 25;
      ClearTransientControl;
      Stage := 26;
      OnClose;
      Result := ExitCode;
      Stage := 28;
    finally
      PopMessageLoop(Self);
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TMessageLoopGI.Run, ' + RegisteredLoopName + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

function TMessageLoopGI.RunContinuous: Integer;
const
  MaxUpdateMs = 200;
var
  Point: TPoint;
  LastFpsTick, NowTick, LastPresentedFrames: QWord;
  Index, Stage, WaitMs: Integer;

  procedure SampleFrameTime;
  begin
    // Count the entire active iteration, including callbacks and input.
    NowTick := GameTickCount64;
    PendingUpdateMs := Min(NowTick - LastUpdateTick, QWord(MaxUpdateMs));
  end;

begin
  Stage := 0;
  try
    PushMessageLoop(Self);
    try
      ExitCode := 0;
      ContinuousLoop := True;
      Stage := 4;
      RefreshTimerTick;
      SetCursorByName('Main');
      GetGameMouse(Point);
      Stage := 5;
      CursorControl.SetPosition(Point);
      if CustomCursorEnabled then
        SetCursorActive(True);
      Stage := 6;
      OnOpen;
      Stage := 7;
      RootUiObject.UpdateAbsolutePosition;
      Stage := 8;
      RootUiObject.UpdateSubtreeHitBounds;
      Stage := 9;
      QueueUpdateRect(ViewportRect);
      Stage := 10;
      CaretBlinkOn := False;
      RootUiObject.OnActivate;
      Stage := 11;
      if ExitCode = 0 then
        DrawFrame;
      ResetUpdateClock;
      LastFpsTick := LastUpdateTick;
      LastPresentedFrames := GamePresentedFrames;
      Stage := 12;
      for Index := 0 to SoundGroupList.Count - 1 do
        TFormSoundGroup(SoundGroupList[Index]).ScheduleNextPlayback;
      if PlayTransitionSounds and (OpenSoundName <> '') then
        SoundManager.PlaySound(OpenSoundName);
      while (GR_WinMessage(ProcessWindowMessage) <> 0) and (ExitCode = 0) do
      begin
        if ApplyPendingDisplayChange then
          Break;
        Stage := 13;
        if not MemorySnapshotActive then
        begin
          Stage := 17;
          DrawWithPopups(DrawLoopFrame);
          Stage := 19;
          // At low frame caps only the unused part of the simulation
          // budget is available for waiting. Input may wake us early.
          SampleFrameTime;
          WaitMs := Min(FrameWaitMs, MaxUpdateMs - PendingUpdateMs);
          if (WaitMs > 0) and (ExitCode = 0) then
          begin
            WaitGameMessages(WaitMs);
            SampleFrameTime;
          end;
          Stage := 20;
          LastUpdateTick := NowTick;
          if NowTick - LastFpsTick > 500 then
          begin
            Stage := 22;
            // Drawing/update iterations may be discarded by the presentation
            // limiter. Count submitted frames over real elapsed time instead.
            FramesPerSecond := (GamePresentedFrames - LastPresentedFrames) * 1000 div (NowTick - LastFpsTick);
            LastFpsTick := NowTick;
            LastPresentedFrames := GamePresentedFrames;
            if ShowFrameRate then
              (GetByName('FPS') as TLabelGI).SetText('FPS: ' + IntToStr(FramesPerSecond));
          end;
          while PendingUpdateMs > 0 do
          begin
            Stage := 23;
            Dec(PendingUpdateMs);
            AdvanceTimerTick;
            if PopupController <> nil then
              PopupController.AdvancePopups(TimerTick, Self);
          end;
          Stage := 24;
          for Index := 0 to SoundGroupList.Count - 1 do
            if (TFormSoundGroup(SoundGroupList[Index]).Section = 0) or (TFormSoundGroup(SoundGroupList[Index]).Section = SoundSection) then
              TFormSoundGroup(SoundGroupList[Index]).PlayIfDue;
          if MusicEnabled and not MusicManager.HasSelectedMusic then
          begin
            Stage := 25;
            SelectMusic;
          end;
        end
        else
          ResetUpdateClock;
      end;
      Stage := 27;
      CancelPointerInput;
      try
        RootUiObject.OnMouseLeave;
        RefreshMouseAfterCode := False;
        for Index := 0 to DeferredCodeBlocks.Count - 1 do
          ExecuteUiCode(TBlockParEC(DeferredCodeBlocks[Index]), 0);
        DeferredCodeBlocks.Clear;
      except
        on E: EBreakMessageGI do
          ;
      end;
      RootUiObject.OnDeactivate;
      if CustomCursorEnabled then
        SetCursorActive(False);
      Stage := 28;
      if PlayTransitionSounds and (CloseSoundName <> '') then
        SoundManager.PlaySound(CloseSoundName);
      Stage := 29;
      ClearTransientControl;
      Stage := 30;
      OnClose;
      Result := ExitCode;
      Stage := 34;
    finally
      PopMessageLoop(Self);
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TMessageLoopGI.Run2, ' + RegisteredLoopName + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TMessageLoopGI.AdvanceTimerTick;
var
  Timer: PCallbackTimerGI;
  Stage: Integer;
begin
  Stage := 0;
  try
    Inc(TimerTick);
    Stage := 1;
    NextTimerToProcess := FirstTimer;
    while NextTimerToProcess <> nil do
    begin
      Stage := 2;
      if TimerDelta(NextTimerToProcess.DueTick, TimerTick) > 0 then
        Break;
      Stage := 3;
      Timer := NextTimerToProcess;
      NextTimerToProcess := NextTimerToProcess.Next;
      UnlinkCallbackTimer(Timer);
      Stage := 4;
      InsertCallbackTimer(Timer, TimerTick + Cardinal(Timer.RepeatMs));
      Stage := 5;
      Timer.Callback(Timer, Timer.UserData);
      Stage := 6;
    end;
    NextTimerToProcess := nil;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TMessageLoopGI.Takt2, ' + RegisteredLoopName + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TMessageLoopGI.DrawLoopFrame;
begin
  DrawFrame;
end;

procedure TMessageLoopGI.DrawFrame;
begin
  // Visibility changes enqueue cursor rectangles, including on an idle frame.
  if CursorControl <> nil then
    (CursorControl as TCursorGI).RefreshVisibility;
  if UpdateRects.FirstRect <> nil then
  begin
    DrawQueuedUpdateRects;
    FinishQueuedDraw;
  end;
end;

procedure TMessageLoopGI.Present;
begin
  if ContinuousLoop then
  begin
    FullFrameRedrawRequested := True;
    DrawFrame;
  end
  else
  begin
    DrawQueuedUpdateRects;
    FinishQueuedDraw;
    if BeginFramePresentation then
      PresentUiFrame(Self);
  end;
end;

function FindTouchControl(Control: TObjectGI; Point: TPoint): TObjectGI;
var
  Child: TObjectGI;
begin
  Result := nil;
  if not Control.ContainsPoint(Point) then
    Exit;
  Child := Control.LastChild;
  while Child <> nil do
  begin
    Result := FindTouchControl(Child, Point);
    if Result <> nil then
      Exit;
    Child := Child.PrevSibling;
  end;
  // Decorative images and the cursor overlay must not hide the interactive
  // control underneath. Widgets declare gesture ownership, without class tests.
  if Control.MouseBlocking
      or Assigned(Control.LeftButtonDownCallback)
      or Assigned(Control.LeftButtonUpCallback)
      or (Control.GetTouchInteraction <> tiNone) then
    Result := Control;
end;

function FindTouchScrollControl(Root: TObjectGI; Anchor, Current: TPoint): TObjectGI;
var
  Control: TObjectGI;
begin
  Result := nil;
  Control := FindTouchControl(Root, Anchor);
  while Control <> nil do
  begin
    case Control.GetTouchInteraction of
      tiDrag: Exit;
      tiHorizontalDrag:
        if Abs(Current.X - Anchor.X) >= Abs(Current.Y - Anchor.Y) then
          Exit;
      tiScroll: Exit(Control);
    end;
    Control := Control.Parent;
  end;
end;

function FindTouchPressControl(Root: TObjectGI; Point: TPoint): TObjectGI;
begin
  Result := FindTouchPressOwner(FindTouchControl(Root, Point));
end;

procedure TMessageLoopGI.ProcessWindowMessage(Message, WParam: Cardinal; LParam: Integer);
var
  Point: TPoint;
  MoveStep: Integer;
  BreakAfterDoubleClick: Boolean;
  Stage, Index: Integer;
  DX, DY, Scale: Double;
  TouchControl: TObjectGI;

  procedure GetViewportPan(out DX, DY: Double);
  begin
    // GameWindow delivers points and deltas in the logical layout.
    DX := SmallInt(WParam) / 64;
    DY := SmallInt(WParam shr 16) / 64;
  end;

  procedure ProcessViewportPan(Anchor: TPoint);
  var
    DX, DY: Double;
  begin
    GetViewportPan(DX, DY);
    ProcessPanGesture(DX, DY, Anchor);
  end;

begin
  if MemorySnapshotActive then
    Exit;
  if ExitCode <> 0 then
    Exit;
  Stage := 0;
  try
    // WM_GAME_CANCEL_INPUT is broadcast to every loop by MainWindowProc.
    if GamePointerInputIsTouch
        and TouchPressConsumed
        and ((Message = WM_LBUTTONDOWN) or (Message = WM_LBUTTONUP) or (Message = WM_LBUTTONDBLCLK)) then
      Exit;
    if Message = WM_GAME_TOUCH_BEGIN then
    begin
      CancelTouchPress;
      TouchPressConsumed := False;
      TouchPinchAllowed := False;
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
      TouchAnchor := Point;
      TouchPosition := Point;
      if WParam = MK_LBUTTON then
      begin
        TouchControl := FindTouchPressControl(RootUiObject, Point);
        if TouchControl <> nil then
        begin
          TouchPressControl := TouchControl;
          TouchPressConsumed := (TouchControl.GetTouchInteraction = tiHold);
          if not TouchControl.BeginTouchPress(Point) then
          begin
            TouchPressControl := nil;
            TouchPressConsumed := False;
          end;
        end;
      end;
    end
    else if Message = WM_GAME_TOUCH_MOVE then
    begin
      // GameTouch sends the threshold-crossing move before DRAG_BEGIN,
      // which carries the original contact point for hit testing.
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
      TouchPosition := Point;
      if TouchPressControl <> nil then
      begin
        if not TouchPressControl.TouchPressContains(Point) or (FindTouchPressControl(RootUiObject, Point) <> TouchPressControl) then
        begin
          TouchPressConsumed := True;
          CancelTouchPress;
        end;
      end;
    end
    else if Message = WM_GAME_TOUCH_END then
    begin
      // Physical release precedes the recognizer's synthesized down/up events.
      // Clear only the preview: AllowsTouchActivation still needs the borrowed owner.
      if TouchPressControl <> nil then
        TouchPressControl.CancelTouchPress;
    end
    else if Message = WM_GAME_TOUCH_DRAG_BEGIN then
    begin
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
      TouchButton := WParam;
      TouchAnchor := Point;
      TouchScrollControl := nil;
      if TouchButton = MK_LBUTTON then
        TouchScrollControl := FindTouchScrollControl(RootUiObject, TouchAnchor, TouchPosition);
      if (TouchPressControl <> nil) and (TouchPressControl.GetTouchInteraction = tiHold) then
        TouchDragKind := tdPress
      else if TouchScrollControl <> nil then
      begin
        CancelTouchPress;
        TouchPressConsumed := True;
        TouchDragKind := tdScroll;
        TouchScrollX := 0;
        TouchScrollY := 0;
      end
      else if (TouchPressControl <> nil) or TouchPressConsumed then
      begin
        CancelTouchPress;
        TouchPressConsumed := True;
        TouchDragKind := tdPress;
      end
      else if (TouchButton = MK_LBUTTON) and CanPanGesture(Point) then
        TouchDragKind := tdPan
      else if DeferTouchDrag(Point) then
        TouchDragKind := tdDeferred
      else
        TouchDragKind := tdControl;
      PanWheelRemainder := 0;
      GesturePanValid := False;
      if TouchDragKind = tdControl then
      begin
        if TouchButton = MK_RBUTTON then
          ProcessWindowMessage(WM_RBUTTONDOWN, MK_RBUTTON, LParam)
        else
          ProcessWindowMessage(WM_LBUTTONDOWN, MK_LBUTTON, LParam);
      end;
    end
    else if Message = WM_GAME_TOUCH_DRAG_MOVE then
    begin
      if TouchDragKind = tdNone then
        Exit;
      if TouchDragKind = tdScroll then
      begin
        ProcessWindowMessage(WM_MOUSEMOVE, 0, LParam);
        if TouchScrollControl <> nil then
        begin
          GetViewportPan(DX, DY);
          Scale := TouchScrollControl.GetDisplayScale;
          TouchScrollControl.ScrollByTouch(DX / Scale, DY / Scale, TouchScrollX, TouchScrollY);
        end;
      end
      else if TouchDragKind = tdPan then
      begin
        ProcessWindowMessage(WM_MOUSEMOVE, 0, LParam);
        ProcessViewportPan(TouchAnchor)
      end
      else if TouchDragKind in [tdDeferred, tdPress] then
        ProcessWindowMessage(WM_MOUSEMOVE, 0, LParam)
      else
        ProcessWindowMessage(WM_MOUSEMOVE, TouchButton, LParam);
    end
    else if Message = WM_GAME_TOUCH_DRAG_END then
    begin
      if TouchDragKind = tdNone then
        Exit;
      if TouchDragKind = tdDeferred then
      begin
        Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
        if not DeferTouchDrag(Point) then
        begin
          CancelPointerInput;
          Exit;
        end;
        if TouchButton = MK_RBUTTON then
          ProcessWindowMessage(WM_RBUTTONDOWN, MK_RBUTTON, LParam)
        else
          ProcessWindowMessage(WM_LBUTTONDOWN, MK_LBUTTON, LParam);
        // A nested modal may cancel the gesture inside the down callback.
        // Respect that cancellation just as we do for queued tap releases.
        if TouchDragKind = tdNone then
          Exit;
      end;
      if not (TouchDragKind in [tdPan, tdScroll, tdPress]) then
        if TouchButton = MK_RBUTTON then
          ProcessWindowMessage(WM_RBUTTONUP, 0, LParam)
        else
          ProcessWindowMessage(WM_LBUTTONUP, 0, LParam);
      TouchDragKind := tdNone;
      TouchScrollControl := nil;
    end
    else if Message = WM_GAME_PAN_BEGIN then
    begin
      // A second finger may arrive after an ordinary drag has already begun.
      // Cancel the control, without discarding the recognizer's finger state.
      CancelPointerInput;
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
      // Hover mode has no touch-down notification or button capture.
      TouchPinchAllowed := (GamePointerInputIsTouchHover or CanPanGesture(TouchAnchor)) and CanPanGesture(Point);
    end
    else if Message = WM_GAME_PAN then
    begin
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
      ProcessViewportPan(Point);
    end
    else if Message = WM_GAME_PINCH then
    begin
      if TouchPinchAllowed then
      begin
        Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));
        ProcessPinchGesture(WParam / 65536.0, Point);
      end;
    end
    else if Message = WM_GAME_PAN_END then
    begin
      if TouchPinchAllowed then
        EndPinchGesture;
      TouchPinchAllowed := False;
    end
    else if Message = WM_MOUSEMOVE then
    begin
      Point.X := SmallInt(LParam);
      Point.Y := SmallInt(LParam shr 16);
      LastMousePosition.X := Point.X;
      LastMousePosition.Y := Point.Y;
      Stage := 3;
      if CursorControl.Active then
        CursorControl.SetPosition(Point);
      Stage := 4;
      if FocusedControl <> nil then
        FocusedControl.ProcessMouseMove(WParam, Point);
      Stage := 5;
      if RootUiObject.ContainsPoint(Point) then
      begin
        if not RootUiObject.MouseInside then
        begin
          Stage := 6;
          RootUiObject.OnMouseEnter;
        end;
        RootUiObject.ProcessMouseMove(WParam, Point);
      end
      else if RootUiObject.MouseInside = True then
      begin
        Stage := 7;
        RootUiObject.OnMouseLeave;
      end;
    end
    else if Message = WM_MOUSELEAVE then
    begin
      Stage := 8;
      GetGameMouse(Point);

      Stage := 9;
      ProcessWindowMessage(WM_MOUSEMOVE, 0, Word(Point.X) or (Word(Point.Y) shl 16));
      Stage := 10;
      LastMouseMessageTick := GameTickCount;
    end
    else if Message = WM_MOUSEWHEEL then
    begin
      Stage := 11;
      Point := Classes.Point(SmallInt(LParam), SmallInt(LParam shr 16));

      ProcessMouseWheel(Word(WParam), Point, SmallInt(WParam shr 16));
    end
    else if Message = WM_LBUTTONDOWN then
    begin
      Stage := 12;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 13;
        RootUiObject.ProcessLeftButtonDown(WParam, Point);
      end;
    end
    else if Message = WM_LBUTTONUP then
    begin
      Stage := 14;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if FocusedControl <> nil then
      begin
        Stage := 15;
        FocusedControl.ProcessLeftButtonUp(WParam, Point);
      end;
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 16;
        RootUiObject.ProcessLeftButtonUp(WParam, Point);
      end;
    end
    else if Message = WM_RBUTTONDOWN then
    begin
      Stage := 17;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 18;
        RootUiObject.ProcessRightButtonDown(WParam, Point);
      end;
      if StatusLabel.Active then
      begin
        Stage := 19;
        if (DebugControl = nil) or (DebugControl.Parent = ContentPanel) or not DebugControl.ContainsPoint(Point) then
          DebugControl := ContentPanel.FindDeepestChildAtPoint(Point)
        else
          DebugControl := DebugControl.Parent;
        Stage := 20;
        (StatusLabel as TLabelGI)
            .SetText(
                DebugControl.ControlName
                    + ' ('
                    + DebugControl.ClassName
                    + ') Pos='
                    + IntToStr(DebugControl.LocalPosition.X)
                    + ','
                    + IntToStr(DebugControl.LocalPosition.Y));
      end;
    end
    else if Message = WM_RBUTTONUP then
    begin
      Stage := 21;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 22;
        RootUiObject.ProcessRightButtonUp(WParam, Point);
      end;
    end
    else if Message = WM_LBUTTONDBLCLK then
    begin
      Stage := 23;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 24;
        BreakAfterDoubleClick := True;
        try
          RootUiObject.ProcessLeftButtonDown(WParam, Point);
        except
          on E: EBreakMessageGI do
            BreakAfterDoubleClick := True;
        end;
        Stage := 25;
        RootUiObject.ProcessLeftButtonDoubleClick(WParam, Point);
        if BreakAfterDoubleClick then
          BreakUiMessage;
      end;
    end
    else if Message = WM_RBUTTONDBLCLK then
    begin
      Stage := 26;
      Point := Classes.Point(Word(LParam), Word(LParam shr 16));
      if RootUiObject.ContainsPoint(Point) then
      begin
        Stage := 27;
        BreakAfterDoubleClick := True;
        try
          RootUiObject.ProcessRightButtonDown(WParam, Point);
        except
          on E: EBreakMessageGI do
            BreakAfterDoubleClick := True;
        end;
        Stage := 28;
        RootUiObject.ProcessRightButtonDoubleClick(WParam, Point);
        if BreakAfterDoubleClick then
          BreakUiMessage;
      end;
    end
    else if Message = WM_CHAR then
    begin
      Stage := 29;
      if (WParam >= Ord(' ')) and (FocusedControl <> nil) then
      begin
        Stage := 30;
        FocusedControl.ProcessCharacter(WideChar(WParam));
      end;
    end
    else if (Message = WM_KEYDOWN) or ((Message = WM_SYSKEYDOWN) and (WParam in [VK_MENU, VK_LEFT..VK_DOWN, VK_F5])) then
    begin
      Stage := 31;
      RootUiObject.BroadcastKeyDown(WParam);
      if FocusedControl <> nil then
      begin
        Stage := 32;
        FocusedControl.ProcessKeyDown(WParam);
      end;
      Stage := 33;
      if IsVirtualKeyDown(VK_CONTROL) and IsVirtualKeyDown(VK_SHIFT) and not IsVirtualKeyDown(VK_MENU) and Assigned(DebugKeyCallback) then
        DebugKeyCallback(Word(WParam));
      Stage := 34;
      if WParam = VK_F9 then
      begin
        DrawQueuedUpdateRects;
        SaveGameScreenshot(GameRenderer.CaptureScreen(True));
      end;
      Stage := 35;
      if (WParam = Ord('M')) and IsVirtualKeyDown(VK_CONTROL) and IsVirtualKeyDown(VK_SHIFT) and IsVirtualKeyDown(VK_MENU) then
        StatusLabel.SetActive(not StatusLabel.Active);
      Stage := 36;
      if StatusLabel.Active and (DebugControl <> nil) then
      begin
        Stage := 37;
        if GameKeyState(VK_CONTROL) and $8000 = $8000 then
          MoveStep := 10
        else
          MoveStep := 1;
        Stage := 38;
        if WParam = VK_UP then
          DebugControl.SetPosition(Classes.Point(DebugControl.LocalPosition.X, DebugControl.LocalPosition.Y - MoveStep))
        else if WParam = VK_DOWN then
          DebugControl.SetPosition(Classes.Point(DebugControl.LocalPosition.X, DebugControl.LocalPosition.Y + MoveStep))
        else if WParam = VK_LEFT then
          DebugControl.SetPosition(Classes.Point(DebugControl.LocalPosition.X - MoveStep, DebugControl.LocalPosition.Y))
        else if WParam = VK_RIGHT then
          DebugControl.SetPosition(Classes.Point(DebugControl.LocalPosition.X + MoveStep, DebugControl.LocalPosition.Y));
        Stage := 39;
        (StatusLabel as TLabelGI)
            .SetText(
                DebugControl.ControlName
                    + ' ('
                    + DebugControl.ClassName
                    + ') Pos='
                    + IntToStr(DebugControl.LocalPosition.X)
                    + ','
                    + IntToStr(DebugControl.LocalPosition.Y));
      end
      else if StatusLabel.Active and (DebugControl = nil) then
      begin
        Stage := 40;
        (StatusLabel as TLabelGI).SetText('Not object');
      end;
    end
    else if (Message = WM_KEYUP) or ((Message = WM_SYSKEYUP) and (WParam in [VK_MENU, VK_LEFT..VK_DOWN])) then
    begin
      Stage := 41;
      RootUiObject.BroadcastKeyUp(WParam);
    end
    else if Message = WM_PAINT then
    begin
      Stage := 42;
      InvalidateViewport;
    end;
    Stage := 43;
    for Index := 0 to DeferredCodeBlocks.Count - 1 do
      ExecuteUiCode(TBlockParEC(DeferredCodeBlocks[Index]), 0);
    if RefreshMouseAfterCode then
    begin
      Point.X := LastMousePosition.X;
      Point.Y := LastMousePosition.Y;
      RootUiObject.ProcessMouseMove(0, Point);
    end;
    RefreshMouseAfterCode := False;
    DeferredCodeBlocks.Clear;
  except
    on E: EBreakMessageGI do
      ;
    on E: Exception do
    begin
      if Stage in [31, 32] then
        AddGameExceptionContext(E, 'key=' + IntToWideString(WParam));
      AddGameExceptionContext(E, 'TMessageLoopGI.SysMessage; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TMessageLoopGI.RequestClose(ResultCode: Integer);
begin
  ExitCode := ResultCode;
end;

procedure TMessageLoopGI.SetHelpCallback(Callback: TObjectHelpEventGI);
begin
  ContentPanel.SetHelpCallbackRecursive(Callback);
end;

function TMessageLoopGI.GetByName(const Name: WideString): TObjectGI;
begin
  Result := ContentPanel.FindByNameRecursive(Name);
  if Result = nil then
    raise Exception.Create('TMessageLoopGI.GetByName. Name=' + Name);
end;

function TMessageLoopGI.FindControlByPath(const Path: WideString): TObjectGI;
var
  Index, Count: Integer;
begin
  Count := CountDelimitedPartsW(Path, ':');
  if Count <= 1 then
    Result := ContentPanel.FindByNameRecursive(Path)
  else
  begin
    Result := ContentPanel;
    for Index := 0 to Count - 1 do
    begin
      Result := Result.FindByNameRecursive(ExtractDelimitedPartW(Path, Index, ':'));
      if Result = nil then
        Break;
    end;
  end;
end;

procedure TMessageLoopGI.SetFocusedControl(Control: TObjectGI);
begin
  if FocusedControl = Control then
    Exit;
  if FocusedControl <> nil then
    FocusedControl.OnFocusLost;
  FocusedControl := Control;
  if FocusedControl <> nil then
    FocusedControl.OnFocusGained;
end;

procedure TMessageLoopGI.SetHoveredControl(Control: TObjectGI);
var
  Previous: TObjectGI;
begin
  if HoveredControl = Control then
    Exit;
  if HoveredControl <> nil then
  begin
    Previous := HoveredControl;
    HoveredControl := nil;
    Previous.OnHoverLost;
  end;
  HoveredControl := Control;
  if HoveredControl <> nil then
    HoveredControl.OnHoverGained;
end;

procedure TMessageLoopGI.ProcessNamedControlEvent(ControlName: WideString; EventKind: TNamedControlEventGI; Param1, Param2: Integer);
begin
end;

procedure TMessageLoopGI.OnOpen;
begin
  IsOpen := True;
end;

procedure TMessageLoopGI.OnClose;
begin
  IsOpen := False;
end;

procedure TMessageLoopGI.ProcessCallbackTimers;
var
  NowTick: Cardinal;
  Timer: PCallbackTimerGI;
begin
  NowTick := GameTickCount;
  NextTimerToProcess := FirstTimer;
  while NextTimerToProcess <> nil do
  begin
    if TimerDelta(NextTimerToProcess.DueTick, NowTick) > 0 then
      Break;
    Timer := NextTimerToProcess;
    NextTimerToProcess := NextTimerToProcess.Next;
    UnlinkCallbackTimer(Timer);
    InsertCallbackTimer(Timer, NowTick + Cardinal(Timer.RepeatMs));
    Timer.Callback(Timer, Timer.UserData);
  end;
  NextTimerToProcess := nil;
  TimerTick := NowTick;
end;

procedure TMessageLoopGI.SelectMusic;
begin
end;

function TMessageLoopGI.ScheduleCallbackTimer(
    DelayMs, RepeatMs: Integer;
    Callback: TCallbackTimerEventGI;
    UserData: PtrInt
): PCallbackTimerGI;
var
  Timer: PCallbackTimerGI;
begin
  Timer := AllocEC(SizeOf(TCallbackTimerGI));
  Timer.RepeatMs := RepeatMs;
  Timer.UserData := UserData;
  Timer.Callback := Callback;
  InsertCallbackTimer(Timer, TimerTick + Cardinal(DelayMs));
  Result := Timer;
end;

procedure TMessageLoopGI.CancelCallbackTimer(Timer: PCallbackTimerGI);
begin
  if NextTimerToProcess = Timer then
    NextTimerToProcess := Timer.Next;
  UnlinkCallbackTimer(Timer);
  FreeEC(Timer);
end;

procedure TMessageLoopGI.UpdateCallbackTimer(Timer: PCallbackTimerGI; DelayMs, RepeatMs: Integer);
begin
  if (TimerTick + Cardinal(DelayMs) = Timer.DueTick) and (Timer.RepeatMs = RepeatMs) then
    Exit;
  Timer.RepeatMs := RepeatMs;
  UnlinkCallbackTimer(Timer);
  InsertCallbackTimer(Timer, TimerTick + Cardinal(DelayMs));
end;

procedure TMessageLoopGI.UnlinkCallbackTimer(Timer: PCallbackTimerGI);
var
  Slot: Cardinal;
begin
  Slot := Timer.DueTick and High(TimerHeads);
  if TimerHeads[Slot] = Timer then
  begin
    // Cancelling one effect must not lose the insertion point for the
    // thousands of other effects still due on the same tick.
    if (Timer.Next <> nil) and (Timer.Next.DueTick = Timer.DueTick) then
      TimerHeads[Slot] := Timer.Next
    else
      TimerHeads[Slot] := nil;
  end;
  if Timer.Prev <> nil then
    Timer.Prev.Next := Timer.Next
  else
    FirstTimer := Timer.Next;
  if Timer.Next <> nil then
    Timer.Next.Prev := Timer.Prev
  else
    LastTimer := Timer.Prev;
end;

procedure TMessageLoopGI.InsertCallbackTimer(Timer: PCallbackTimerGI; DueTick: Cardinal);
var
  Slot: Cardinal;
  Previous: PCallbackTimerGI;
begin
  Timer.DueTick := DueTick;
  // Thousands of animations can share a deadline. Remember the first
  // match so each new tie still goes in front. A slot collision just
  // costs a normal list search, including across a tick wrap.
  Slot := DueTick and High(TimerHeads);
  Previous := TimerHeads[Slot];
  TimerHeads[Slot] := Timer;
  if (Previous <> nil) and (Previous.DueTick = DueTick) then
    Previous := Previous.Prev
  else if (FirstTimer = nil) or (TimerDelta(FirstTimer.DueTick, DueTick) >= 0) then
    Previous := nil
  else
  begin
    Previous := LastTimer;
    while TimerDelta(Previous.DueTick, DueTick) >= 0 do
      Previous := Previous.Prev;
  end;
  Timer.Prev := Previous;
  if Previous <> nil then
  begin
    Timer.Next := Previous.Next;
    Previous.Next := Timer;
  end
  else
  begin
    Timer.Next := FirstTimer;
    FirstTimer := Timer;
  end;
  if Timer.Next <> nil then
    Timer.Next.Prev := Timer
  else
    LastTimer := Timer;
end;

procedure TMessageLoopGI.ResetUpdateClock;
begin
  // A timer callback can resume playback partway through a batch. Drop
  // the old elapsed time without changing TimerTick or callback deadlines.
  LastUpdateTick := GameTickCount64;
  PendingUpdateMs := 0;
end;

procedure TMessageLoopGI.RefreshTimerTick;
begin
  ResetUpdateClock;
  TimerTick := Cardinal(LastUpdateTick);
end;

procedure TMessageLoopGI.SetCursorImage(const ImagePath: WideString; HotSpot: TPoint);
begin
  if CustomCursorEnabled then
    (CursorControl as TCursorGI).SetImage(ImagePath, HotSpot);
end;

procedure TMessageLoopGI.SetCursorByName(const Name: WideString);
var
  Cursor: TCursorUnit;
begin
  if CustomCursorEnabled then
  begin
    Cursor := FindCursorByName(Name);
    SetCursorImage(Cursor.ImagePath, Cursor.HotSpot);
  end;
end;

function TMessageLoopGI.IsCursorImageSelected(const RegisteredName: WideString): Boolean;
var
  Cursor: TCursorUnit;
begin
  Cursor := FindCursorByName(RegisteredName);
  Result := Cursor.ImagePath = (CursorControl as TCursorGI).ImagePath;
end;

function TMessageLoopGI.IsCursorActive: Boolean;
begin
  Result := CursorControl.Active;
end;

procedure TMessageLoopGI.SetCursorActive(Enabled: Boolean);
begin
  CursorControl.SetActive(Enabled);
end;

procedure TMessageLoopGI.CaptureCursorState(State: PCursorStateGI);
begin
  State^.ImagePath := (CursorControl as TCursorGI).ImagePath;
  State^.Active := IsCursorActive;
  State^.HotSpot := CursorControl.OriginPoint;
  State^.Position := CursorControl.LocalPosition;
end;

procedure TMessageLoopGI.RestoreCursorState(State: PCursorStateGI);
begin
  if CustomCursorEnabled then
  begin
    SetCursorImage(State^.ImagePath, State^.HotSpot);
    SetCursorActive(State^.Active);
    CursorControl.SetPosition(State^.Position);
  end;
end;

procedure TMessageLoopGI.UpdateCursorPosition;
var
  Point: TPoint;
begin
  GetGameMouse(Point);
  CursorControl.SetPosition(Point);
end;

function TMessageLoopGI.GetCursorPoint: TPoint;
begin
  Result := CursorControl.LocalPosition;
end;

function TMessageLoopGI.GetScrollMousePoint(out Point: TPoint): Boolean;
begin
  Result := GameMouseInWindow and GamePointerAllowsEdgeScroll and (GameScreenWidth > 0) and (GameScreenHeight > 0);
  if not Result then
    Exit;
  // Cursor positions already include the alternate viewport's scale or offset.
  Point := GetCursorPoint;
  // Letterbox bars are inside the window/canvas too. Clamp only the scrolling
  // sample, leaving the actual cursor and hit testing untouched.
  Point.X := Math.EnsureRange(Point.X, 0, GameScreenWidth - 1);
  Point.Y := Math.EnsureRange(Point.Y, 0, GameScreenHeight - 1);
end;

procedure TMessageLoopGI.SetSystemCursorPosition(Point: TPoint);
begin
  WarpGameMouse(Point.X, Point.Y);
end;

function TMessageLoopGI.ConsumeTimerTickChange: Boolean;
begin
  if LastObservedTimerTick = TimerTick then
  begin
    Result := False;
    Exit;
  end;
  LastObservedTimerTick := TimerTick;
  Result := True;
end;

function TMessageLoopGI.QueryPointOcclusionState(Point: TPoint; IgnoreControl, StartControl: TObjectGI): Integer;
var
  Child: TObjectGI;
begin
  if StartControl = nil then
    StartControl := RootUiObject;
  if ((StartControl.Parent <> nil) and StartControl.ContainsPoint(Point)) or (StartControl.Parent = nil) then
  begin
    Child := StartControl.LastChild;
    while Child <> nil do
    begin
      Result := QueryPointOcclusionState(Point, IgnoreControl, Child);
      if Result <> 0 then
        Exit;
      Child := Child.PrevSibling;
    end;
    if StartControl.MouseBlocking and (StartControl <> IgnoreControl) then
    begin
      Result := 1;
      Exit;
    end;
  end;
  if StartControl = IgnoreControl then
    Result := -1
  else
    Result := 0;
end;

procedure TMessageLoopGI.ProcessMouseWheel(KeyState: Cardinal; Point: TPoint; Delta: Integer);
begin
end;

function TMessageLoopGI.CanPanGesture(Point: TPoint): Boolean;
begin
  Result := False;
end;

function TMessageLoopGI.DeferTouchDrag(Point: TPoint): Boolean;
begin
  Result := False;
end;

function TMessageLoopGI.AccumulatePanGesture(DX, DY: Double; Position: TPoint): TPoint;
begin
  // Preserve fractional motion until a new gesture or another camera control
  // changes the position. Touch supplies explicit gesture boundaries.
  if not GesturePanValid or (Position.X <> GesturePanPosition.X) or (Position.Y <> GesturePanPosition.Y) then
  begin
    GesturePanX := Position.X;
    GesturePanY := Position.Y;
  end;
  GesturePanValid := True;
  GesturePanX := GesturePanX + DX;
  GesturePanY := GesturePanY + DY;
  GesturePanPosition := Classes.Point(Round(GesturePanX), Round(GesturePanY));
  Result := GesturePanPosition;
end;

procedure TMessageLoopGI.ProcessPanGesture(DX, DY: Double; Point: TPoint);
var
  Steps, Index: Integer;
begin
  if ChildLoop <> nil then
    Exit;
  // Preserve existing per-screen wheel routing and retain slow fractional
  // gestures. Horizontal gestures have no action on non-map screens.
  PanWheelRemainder := PanWheelRemainder - DY / 10;
  Steps := Trunc(PanWheelRemainder);
  PanWheelRemainder := PanWheelRemainder - Steps;
  for Index := 1 to Abs(Steps) do
  begin
    ProcessMouseWheel(0, Point, Sign(Steps) * WHEEL_DELTA);
    if (ExitCode <> 0) or (ChildLoop <> nil) then
      Break;
  end;
end;

procedure TMessageLoopGI.CancelTouchPress;
var
  Control: TObjectGI;
begin
  Control := TouchPressControl;
  // Drop the borrowed reference before callbacks can change the control tree.
  TouchPressControl := nil;
  if Control <> nil then
    Control.CancelTouchPress;
end;

procedure TMessageLoopGI.ProcessPinchGesture(Factor: Double; Point: TPoint);
begin
  // Only screens with an explicit zoom implementation consume pinches.
end;

procedure TMessageLoopGI.EndPinchGesture;
begin
end;

procedure TMessageLoopGI.CancelPointerInput;
begin
  if TouchPinchAllowed then
    EndPinchGesture;
  CancelTouchPress;
  TouchPressConsumed := True;
  TouchDragKind := tdNone;
  TouchScrollControl := nil;
  PanWheelRemainder := 0;
  GesturePanValid := False;
  TouchPinchAllowed := False;
  if RootUiObject <> nil then
    RootUiObject.CancelPointerInput;
end;

procedure TMessageLoopGI.ClearTransientControl;
begin
  InvalidateTransientControl;
  if TransientData <> nil then
  begin
    TransientData.Free;
    TransientData := nil;
  end;
  if TransientControl <> nil then
  begin
    TransientControl.SetActive(False);
    TransientControl.Free;
    TransientControl := nil;
  end;
end;

procedure TMessageLoopGI.InvalidateTransientControl;
var
  WasEnabled: Boolean;
begin
  if TransientControl <> nil then
  begin
    WasEnabled := UpdateRectsEnabled;
    UpdateRectsEnabled := True;
    TransientControl.Invalidate;
    UpdateRectsEnabled := WasEnabled;
  end;
end;

procedure TMessageLoopGI.InitializeDefaults;
var
  LabelControl: TLabelGI;
begin
  RootUiObject := CreateControlByName('Panel', nil);
  RootUiObject.MessageLoop := Self;
  RootUiObject.SetPosition(Classes.Point(0, 0));
  RootUiObject.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  BackgroundPanel := CreateControlByName('Panel', RootUiObject);
  BackgroundPanel.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  BackgroundPanel.SetDepth(1);
  ContentPanel := CreateControlByName('Panel', RootUiObject);
  ContentPanel.SetDepth(0);
  OverlayPanel := CreateControlByName('Panel', RootUiObject);
  OverlayPanel.SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  OverlayPanel.SetDepth(-1);
  StatusLabel := TLabelGI.Create(OverlayPanel);
  LabelControl := StatusLabel as TLabelGI;
  LabelControl.SetActive(False);
  LabelControl.SetFontName(NormalFontName);
  LabelControl.SetDepth(-1E29);
  LabelControl.SetPosition(Classes.Point(5, 5));
  LabelControl.SetSize(Classes.Point(400, 20));
  LabelControl.SetTextAlignX(taxLeft);
  LabelControl.SetTextAlignY(tayCenterEx);
  CursorControl := TCursorGI.Create(OverlayPanel);
  CursorControl.SetDepth(-1E30);
end;

procedure TMessageLoopGI.InitializeFromConfig(ConfigRoot: TBlockParEC; const ScreenName: WideString);
var
  ScreenBlock, SoundBlock: TBlockParEC;
  Text: WideString;
  Index, Count: Integer;
  Group: TFormSoundGroup;
begin
  ResetRuntime;
  InitializeDefaults;
  ScreenBlock := ConfigRoot.GetBlockByPath(ScreenName);
  RegisteredLoopName := ScreenName;
  Text := ScreenBlock.GetParam('Border');
  ViewportRect.Left := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
  ViewportRect.Top := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
  ViewportRect.Right := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
  ViewportRect.Bottom := StrToInt(ExtractDelimitedPartW(Text, 3, ','));
  if ScreenBlock.CountBlocks('Sound') > 0 then
  begin
    SoundBlock := ScreenBlock.GetBlock('Sound');
    if SoundBlock.CountParams('Open') > 0 then
      OpenSoundName := SoundBlock.GetParam('Open');
    if SoundBlock.CountParams('Close') > 0 then
      CloseSoundName := SoundBlock.GetParam('Close');
    Count := SoundBlock.GetBlockCount;
    for Index := 0 to Count - 1 do
    begin
      Group := TFormSoundGroup.Create;
      SoundGroupList.Add(Group);
      Group.LoadFromBlock(SoundBlock.GetBlockByIndex(Index));
    end;
  end;
  ContentPanel.LoadFromBlock(ScreenBlock.GetBlockByPath('Panel'));
  RootUiObject.UpdateAbsolutePosition;
  RootUiObject.UpdateSubtreeHitBounds;
  QueueUpdateRect(ViewportRect);
end;

procedure TMessageLoopGI.InitializeLayout;
begin
  RootUiObject.UpdateAutoGeometry;
end;

procedure TMessageLoopGI.UpdateActionCursor(CanTake: Boolean);
begin
end;

function TMessageLoopGI.GetActionParentLoop: TMessageLoopGI;
begin
  Result := nil;
end;

procedure TMessageLoopGI.QueueUiCode(Block: TBlockParEC; RefreshMouse: Boolean);
begin
  DeferredCodeBlocks.Add(Block);
  if RefreshMouse then
    RefreshMouseAfterCode := True;
end;

procedure TMessageLoopGI.RefreshMouseDispatch;
var
  Point: TPoint;
begin
  Point.X := LastMousePosition.X;
  Point.Y := LastMousePosition.Y;
  RootUiObject.ProcessMouseMove(0, Point);
end;

procedure TMessageLoopGI.ExecuteUiCode(Block: TBlockParEC; Key: Cardinal);
begin
end;

end.
