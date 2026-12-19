unit PopUp;

{$I GameOptions.inc}

interface

uses
  GI_MessageLoop,
  Classes,
  SyncObjs;

type

  TPopupNotification = record
    Text, ImagePath: WideString;
  end;

  TPopupNotifications = array of TPopupNotification;

  TfPopUpController = class(TObjectGI)
    LastTick: Cardinal;
    PauseRemaining: Cardinal;
    MovingUp: Boolean;
    MotionRemainder: Single;
    QueueLock: TCriticalSection;
    Pending: TPopupNotifications;
    constructor Create;
    destructor Destroy; override;
    function CreatePopup(const Text, ImagePath: WideString): TObjectGI;
    procedure AdvancePopups(Tick: Cardinal; ActiveLoop: TMessageLoopGI);
    procedure MovePopups(Tick: Cardinal);
    procedure QueueNotification(const Text, ImagePath: WideString);
  end;

var

  PopupController: TfPopUpController = nil;

implementation

uses
  GI_Panel,
  GI_Image,
  GI_Label,
  GI_Main,
  GR_Main,
  GlobalsV,
  Math,
  Types;

constructor TfPopUpController.Create;
begin
  inherited Create(nil);
  QueueLock := TCriticalSection.Create;
end;

destructor TfPopUpController.Destroy;
begin
  QueueLock.Free;
  inherited Destroy;
end;

function TfPopUpController.CreatePopup(const Text, ImagePath: WideString): TObjectGI;
var
  LabelControl: TLabelGI;
  Icon, Background: TImageGI;
  Panel: TPanelGI;
begin
  Panel := TPanelGI.Create(Self);
  Background := TImageGI.Create(Panel);
  Background.SetPosition(Classes.Point(0, 0));
  Background.SetImagePath('GI,Bm.FormAchievements.MessageBG');
  Background.SetSize(Background.GetContentSize);
  Background.SetActive(True);
  Panel.SetSize(Background.ClientSize);
  Icon := TImageGI.Create(Panel);
  Icon.SetImagePath(ImagePath);
  Icon.SetSize(Icon.GetContentSize);
  Icon.SetPosition(Classes.Point(27, 41));
  Icon.SetActive(True);
  LabelControl := TLabelGI.Create(Panel);
  LabelControl.SetPosition(Classes.Point(Icon.LocalPosition.X + Icon.ClientSize.X + 15, 54));
  LabelControl.SetSize(Classes.Point(Panel.ClientSize.X - Icon.ClientSize.X - Icon.LocalPosition.X - 30, 72));
  LabelControl.SetFontName(NormalBoldFontName);
  LabelControl.SetTextAlignX(taxCenter);
  LabelControl.SetTextAlignY(tayCenterEx);
  LabelControl.SetWordWrapEnabled(True);
  LabelControl.SetText(Text);
  LabelControl.SetTextColor(CurrentPixelFormat.PackRgbBytes(0, 0, 0));
  LabelControl.SetActive(True);
  Result := Panel;
end;

procedure TfPopUpController.AdvancePopups(Tick: Cardinal; ActiveLoop: TMessageLoopGI);
var
  Popup, Previous: TObjectGI;
  Batch: TPopupNotifications;
  I: Integer;
begin
  // Child controls can outlive a modal, so create them on a registered screen.
  MessageLoop := RegisteredScreens[CurrentScreenId] as TMessageLoopGI;
  if MessageLoop = nil then
    Exit;
  try
    QueueLock.Enter;
    try
      Batch := Pending;
      Pending := nil;
    finally
      QueueLock.Leave;
    end;
    if Length(Batch) > 0 then
    begin
      SetActive(True);
      SetPosition(Classes.Point(0, 0));
      SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
      SetPositionModeW(True);
      for I := 0 to High(Batch) do
      begin
        Previous := LastChild;
        Popup := CreatePopup(Batch[I].Text, Batch[I].ImagePath);
        if Previous = nil then
        begin
          Popup.SetPosition(Classes.Point(GameScreenWidth - Popup.ClientSize.X - 10, GameScreenHeight + 10));
          MotionRemainder := 0;
        end
        else
          Popup.SetPosition(Classes.Point(GameScreenWidth - Popup.ClientSize.X - 10, Previous.LocalPosition.Y + Previous.ClientSize.Y + 10));
        MovingUp := True;
        PauseRemaining := 0;
      end;
    end;
    // Movement invalidates the visible frame, including a temporary modal.
    MessageLoop := ActiveLoop;
    MovePopups(Tick);
  finally
    MessageLoop := nil;
  end;
end;

procedure TfPopUpController.MovePopups(Tick: Cardinal);
var
  Popup: TObjectGI;
  Movement, BottomOffset: Integer;
begin
  if FirstChild = nil then
    LastTick := Tick
  else
  begin
    if PauseRemaining > 0 then
    begin
      PauseRemaining := Max(Tick - LastTick, PauseRemaining) - (Tick - LastTick);
      if PauseRemaining = 0 then
        MovingUp := False;
    end
    else
    begin
      MotionRemainder := MotionRemainder + Max(0, Tick - LastTick) * 0.07;
      if MotionRemainder >= 1 then
      begin
        Movement := Trunc(MotionRemainder);
        MotionRemainder := MotionRemainder - Movement;
        if MovingUp then
        begin
          BottomOffset := LastChild.LocalPosition.Y + LastChild.ClientSize.Y - GameScreenHeight;
          if BottomOffset - Movement <= -10 then
          begin
            Movement := BottomOffset + 10;
            PauseRemaining := 2000;
          end;
          Popup := FirstChild;
          while Popup <> nil do
          begin
            Popup.SetPosition(Classes.Point(Popup.LocalPosition.X, Popup.LocalPosition.Y - Movement));
            Popup := Popup.NextSibling;
          end;
        end
        else
        begin
          Popup := FirstChild;
          while Popup <> nil do
          begin
            Popup.SetPosition(Classes.Point(Popup.LocalPosition.X, Popup.LocalPosition.Y + Movement));
            Popup := Popup.NextSibling;
          end;
        end;
      end;
    end;
    LastTick := Tick;
    if not MovingUp then
      while (LastChild <> nil) and (LastChild.LocalPosition.Y > GameScreenHeight) do
        FreeOwnedChild(LastChild);
    if FirstChild = nil then
      SetActive(False);
  end;
end;

procedure TfPopUpController.QueueNotification(const Text, ImagePath: WideString);
var
  Index: Integer;
begin
  QueueLock.Enter;
  try
    Index := Length(Pending);
    SetLength(Pending, Index + 1);
    Pending[Index].Text := Text;
    Pending[Index].ImagePath := ImagePath;
  finally
    QueueLock.Leave;
  end;
end;

end.
