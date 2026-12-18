unit GI_Cursor;

{$I GameOptions.inc}

interface

uses
  GI_Image,
  GI_MessageLoop,
  Types;

type

  TNativeCursorFrames = class
    Handles: array of Pointer;
    Indices: array of Integer;
    Delays: array of Integer;
    constructor Create(Path: WideString; Origin: TPoint);
    destructor Destroy; override;
  end;

  TCursorGI = class(TObjectGI)
  private
    ImageControl: TImageGI;
    Frames: TNativeCursorFrames;
    FrameIndex: Integer;
    AnimationTimer: PCallbackTimerGI;
    procedure StopAnimation;
    procedure ApplyFrame(Index: Integer);
    procedure AdvanceAnimation(Timer: PCallbackTimerGI; UserData: PtrInt);
    function NativeVisible: Boolean;
    procedure UpdateCursor(WasNativeVisible: Boolean);
  public
    ImagePath: WideString;
    constructor Create(Owner: TObjectGI);
    procedure Clear; override;
    procedure SetImage(Path: WideString; Origin: TPoint);
    procedure SetOrigin(Origin: TPoint); override;
    procedure SetActive(Enabled: Boolean); override;
    procedure RefreshVisibility;
  end;

implementation

uses
  GameWindow,
  Classes,
  EC_Cache,
  EC_CacheGAI,
  EC_CacheGI,
  EC_Str,
  GR_GraphBuf,
  GR_gi,
  GR_Main,
  Math,
  SysUtils,
  SDL2;

constructor TCursorGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  ImageControl := TImageGI.Create(Self);
  Active := False;
end;

procedure TCursorGI.StopAnimation;
begin
  if AnimationTimer <> nil then
  begin
    MessageLoop.CancelCallbackTimer(AnimationTimer);
    AnimationTimer := nil;
  end;
end;

procedure TCursorGI.Clear;
begin
  if NativeVisible then
    SDL_ShowCursor(SDL_DISABLE);
  StopAnimation;
  FreeAndNil(Frames);
  ImagePath := '';
  ImageControl.SetImagePath('');
end;

procedure TCursorGI.SetImage(Path: WideString; Origin: TPoint);
var
  Previous: TNativeCursorFrames;
  UseNative, WasNativeVisible: Boolean;
begin
  // Drag handlers can request the same image on every mouse move.
  UseNative := ShowSystemMouse and (Path <> '');
  if (Path = ImagePath) and (Origin.X = OriginPoint.X) and (Origin.Y = OriginPoint.Y) and (UseNative = (Frames <> nil)) then
    Exit;
  WasNativeVisible := NativeVisible;
  Previous := Frames;
  if UseNative then
    Frames := TNativeCursorFrames.Create(Path, Origin)
  else
  begin
    ImageControl.Clear;
    ImageControl.SetPosition(Classes.Point(-Origin.X, -Origin.Y));
    ImageControl.SetImagePath(Path);
    SetSize(ImageControl.GetContentSize);
    ImageControl.SetSize(ClientSize);
    Frames := nil;
  end;
  try
    StopAnimation;
    if UseNative then
      ImageControl.SetImagePath('');
    inherited SetOrigin(Origin);
    ImagePath := Path;
    UpdateCursor(WasNativeVisible);
  finally
    // Freeing the selected cursor makes SDL select the default arrow.
    Previous.Free;
  end;
end;

procedure TCursorGI.SetOrigin(Origin: TPoint);
begin
  SetImage(ImagePath, Origin);
end;

procedure TCursorGI.SetActive(Enabled: Boolean);
var
  WasNativeVisible: Boolean;
begin
  if Active = Enabled then
    Exit;
  WasNativeVisible := NativeVisible;
  inherited SetActive(Enabled);
  UpdateCursor(WasNativeVisible);
end;

function TCursorGI.NativeVisible: Boolean;
begin
  // Settings can change while the old screen still owns its cursor.
  Result := Active and (Frames <> nil) and (Length(Frames.Indices) > 0);
end;

procedure TCursorGI.UpdateCursor(WasNativeVisible: Boolean);
begin
  if NativeVisible then
    ApplyFrame(0)
  else
    StopAnimation;
  if NativeVisible <> WasNativeVisible then
    SDL_ShowCursor(Ord(NativeVisible));
  RefreshVisibility;
end;

procedure TCursorGI.RefreshVisibility;
begin
  ImageControl.SetActive(Active and not NativeVisible and GamePointerCursorVisible);
end;

procedure TCursorGI.ApplyFrame(Index: Integer);
var
  Delay: Integer;
begin
  FrameIndex := Index;
  SDL_SetCursor(Frames.Handles[Frames.Indices[Index]]);
  if Length(Frames.Indices) < 2 then
    Exit;
  Delay := Frames.Delays[Index];
  if AnimationTimer = nil then
    AnimationTimer := MessageLoop.ScheduleCallbackTimer(Delay, Delay, AdvanceAnimation)
  else
    MessageLoop.UpdateCallbackTimer(AnimationTimer, Delay, Delay);
end;

procedure TCursorGI.AdvanceAnimation(Timer: PCallbackTimerGI; UserData: PtrInt);
begin
  ApplyFrame((FrameIndex + 1) mod Length(Frames.Indices));
end;

function CreateNativeCursor(Buffer: TGraphBufGR; Hotspot: TPoint): Pointer;
var
  Surface: Pointer;
  Padded: TGraphBufGR;
  Offset: TPoint;
begin
  Padded := nil;
  try
    // Commodity icons and cropped animation frames can put the game's hotspot
    // outside their bitmap. SDL requires it inside the surface. Transparent
    // padding preserves the image's position relative to the pointer; clamping
    // the hotspot would visibly move it.
    if (Hotspot.X < 0) or (Hotspot.Y < 0) or (Hotspot.X >= Buffer.Width) or (Hotspot.Y >= Buffer.Height) then
    begin
      Offset := Classes.Point(Max(0, -Hotspot.X), Max(0, -Hotspot.Y));
      Padded := TGraphBufGR.Create(False);
      Padded.AllocateRgbaTight(Max(Buffer.Width, Hotspot.X + 1) + Offset.X, Max(Buffer.Height, Hotspot.Y + 1) + Offset.Y);
      Padded.FillRect32(Classes.Rect(0, 0, Padded.Width, Padded.Height), 0);
      Padded.CopyRect32(Offset, Buffer, Classes.Rect(0, 0, Buffer.Width, Buffer.Height));
      Inc(Hotspot.X, Offset.X);
      Inc(Hotspot.Y, Offset.Y);
      Buffer := Padded;
    end;
    // The game's cursor images use the same BGRA bytes as the original DIB.
    // SDL copies the surface into the cursor, so the decoded frame can be reused.
    Surface :=
        SDL_CreateRGBSurfaceFrom(Buffer.GetPixels, Buffer.Width, Buffer.Height, 32, Buffer.PitchBytes, $FF0000, $FF00, $FF, $FF000000);
    if Surface = nil then
      RaiseWideMessage('Cursor surface: ' + string(SDL_GetError));
    try
      Result := SDL_CreateColorCursor(Surface, Hotspot.X, Hotspot.Y);
      if Result = nil then
        RaiseWideMessage('Cursor: ' + string(SDL_GetError));
    finally
      SDL_FreeSurface(Surface);
    end;
  finally
    Padded.Free;
  end;
end;

constructor TNativeCursorFrames.Create(Path: WideString; Origin: TPoint);
var
  Control: TCacheControlEC;
  Gai: TCGaiEC;
  Frame: TgiGR;
  Index: Integer;
  Kind: WideString;
  Buffer: TGraphBufGR;
  Hotspot: TPoint;
begin
  inherited Create;
  Kind := ExtractNextDelimitedPartW(Path, ',');
  if Kind = 'GAI' then
    Control := TCGaiControlEC.Create
  else if Kind = 'GI' then
    Control := TCGiControlEC.Create
  else
    Exit;
  Buffer := nil;
  try
    Control.SetCacheKey(Path);
    Buffer := TGraphBufGR.Create(False);
    if Kind = 'GAI' then
    begin
      Gai := AcquireCachedGai(Control);
      SetLength(Handles, Gai.GetFrameCount);
      SetLength(Indices, Gai.GetSequenceFrameCount(0));
      SetLength(Delays, Length(Indices));
      Gai.FillSequenceFrameIndexTable(0, Pointer(Indices), SizeOf(Integer));
      Gai.FillSequenceFrameDelayTable(0, Pointer(Delays), SizeOf(Integer));
      for Index := 0 to High(Handles) do
      begin
        Frame := Gai.LoadFrameGi(Index);
        Frame.DecodeToGraphBuf(Buffer, False);
        Hotspot.X := Origin.X - (Frame.GetBoundsRect.Left - Gai.GetBoundsRect.Left);
        Hotspot.Y := Origin.Y - (Frame.GetBoundsRect.Top - Gai.GetBoundsRect.Top);
        Handles[Index] := CreateNativeCursor(Buffer, Hotspot);
      end;
    end
    else
    begin
      SetLength(Handles, 1);
      SetLength(Indices, 1);
      AcquireCachedGi(Control).DecodeToGraphBuf(Buffer);
      Handles[0] := CreateNativeCursor(Buffer, Origin);
    end;
  finally
    Control.Release;
    Control.Free;
    Buffer.Free;
  end;
end;

destructor TNativeCursorFrames.Destroy;
var
  Handle: Pointer;
begin
  for Handle in Handles do
    if Handle <> nil then
      SDL_FreeCursor(Handle);
  inherited Destroy;
end;

end.
