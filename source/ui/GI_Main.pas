unit GI_Main;

{$I GameOptions.inc}

interface

uses
  Types,
  GI_MessageLoop,
  SysUtils,
  EC_Struct;

const

  agfPosition = $01;

  agfSize = $02;

type

  {$Z1}
  TImageKindXGI = (ikxLeftFill = 0, ikxCenterFill = 1, ikxRightFill = 2, ikxLeft = 3, ikxCenter = 4, ikxRight = 5);

  {$Z1}
  TImageKindYGI = (ikyTopFill = 0, ikyCenterFill = 1, ikyBottomFill = 2, ikyTop = 3, ikyCenter = 4, ikyBottom = 5);

  {$Z1}
  TTextAlignXGI = (taxLeft = 0, taxCenter = 1, taxRight = 2, taxAuto = 3);

  {$Z1}
  TTextAlignYGI = (tayTop = 0, tayCenter = 1, tayCenterEx = 2, tayBottom = 3, tayAuto = 4);

procedure DrawBeveledBorder(const Bounds, Clip: TRect; Light, Dark: Cardinal);

function ImageTileBounds(
    const Bounds, Clip: TRect;
    Width, Height: Integer;
    KindX: TImageKindXGI;
    KindY: TImageKindYGI;
    out Tiles: TRect
): Boolean;

function CreateControlByName(Name: WideString; Owner: TObjectGI): TObjectGI;

function ParseImageKindXName(Name: WideString): TImageKindXGI;

function ParseImageKindYName(Name: WideString): TImageKindYGI;

function ParseTextAlignXName(Name: WideString): TTextAlignXGI;

function ParseTextAlignYName(Name: WideString): TTextAlignYGI;

function ParseEnabledNameGI(Name: WideString): Boolean;

function GetColorGI(ColorText: WideString): Cardinal;

function GetPointGI(PointText: WideString): TPoint;

function GetFloatPointGI(PointText: WideString): TPointF;

function GetRectGI(RectText: WideString): TRect;

function ParseAutoGeometryFlagsGI(Values: WideString): Integer;

// Position is the rendered control origin in game-screen coordinates, not
// physical pixels or HitTestBounds.TopLeft. EffectiveScale includes ancestors.
// Retain fractional positions until the final rounding to control coordinates.
procedure PlaceControlAtScreen(Control: TObjectGI; const Position: TPointF; EffectiveScale: Single); overload;
procedure PlaceControlAtScreen(Control: TObjectGI; const Position: TPoint; EffectiveScale: Single); overload;

// Anchor a scaled child to its parent's unscaled absolute origin. Used by
// independently sized markers and inventory cells whose parent can move.
function ScaledChildPosition(const ParentPosition, ChildPosition: TPoint; RelativeScale: Single): TPoint;
function ControlViewportBounds(Control: TObjectGI): TRect;
function ControlIntersectsViewport(Control: TObjectGI; Margin: Single = 0): Boolean;

function MobileControlsInset: Integer;
procedure FitMobileControl(Control: TObjectGI; const Bounds: TRect; MaximumScale: Single = 0; PreferredDpScale: Single = 1);

procedure BreakUiMessage;

implementation

uses
  BreakMessageGIException,
  GameWindow,
  Math,
  GR_GraphBuf,
  GI_XviD,
  GI_PolyLine,
  GI_SpaceImg,
  GI_SpaceCircle,
  GI_StarFieldImg,
  EC_CachePalBitmap,
  EC_CacheRotateBuf,
  EC_CachePlanetTempl,
  EC_CacheLightPal,
  GR_DX,
  EC_CacheBitmap,
  GI_StarFieldM,
  GI_StarField,
  GI_GraphBuf,
  GI_ShrLight,
  GI_Frame,
  GI_Circle,
  GI_Line,
  GI_Grid,
  GI_RadioGroup,
  GI_CheckBox,
  GI_Planet,
  GI_PlanetButton,
  GI_StatusBar,
  GI_CountBar,
  GI_ScrollBar,
  GI_Edit,
  GI_Label,
  GI_Zone,
  GI_GraphButton,
  GI_TextButton,
  GI_SimpleButton,
  GI_Door,
  GI_MultiImage,
  GI_GAIFile,
  GI_GAI,
  GI_GI,
  GI_AImage,
  GI_InfiniteImage,
  GI_Image,
  GI_RotateImageGAI,
  GI_RotateImage5,
  GI_RotateImage2,
  GI_RotateImage,
  GI_SBPath,
  GI_AlphaImage,
  GI_TransImage,
  GI_SimpleImage,
  GI_Window,
  GI_PanelScrollBar,
  GI_Panel,
  GR_Main,
  GlobalsV,
  EC_Str,
  Classes;

procedure DrawBeveledBorder(const Bounds, Clip: TRect; Light, Dark: Cardinal);
begin
  Light := Color565ToArgb(Light);
  Dark := Color565ToArgb(Dark);
  with Bounds do
  begin
    DrawAlphaLine(Left, Top, Right - 1, Top, Light, 255, @Clip);
    DrawAlphaLine(Left, Top, Left, Bottom - 1, Light, 255, @Clip);
    DrawAlphaLine(Left, Bottom - 1, Right - 1, Bottom - 1, Dark, 255, @Clip);
    DrawAlphaLine(Right - 1, Top, Right - 1, Bottom - 1, Dark, 255, @Clip);
  end;
end;

function ImageTileBounds(
    const Bounds, Clip: TRect;
    Width, Height: Integer;
    KindX: TImageKindXGI;
    KindY: TImageKindYGI;
    out Tiles: TRect
): Boolean;
begin
  Result := False;
  if (Width <= 0) or (Height <= 0) then
    Exit;
  // The first origin must stay on the same tile grid for partial redraws
  // and single-pixel hit tests. CenterFill has no legacy drawing mode.
  case KindX of
    ikxLeftFill: Tiles.Left := Bounds.Left + Max(0, Clip.Left - Bounds.Left) div Width * Width;
    ikxRightFill: Tiles.Left := Bounds.Right - (Bounds.Right - Clip.Left + Width - 1) div Width * Width;
    ikxLeft: Tiles.Left := Bounds.Left;
    ikxRight: Tiles.Left := Bounds.Right - Width;
    ikxCenter: Tiles.Left := Bounds.Left + (Bounds.Right - Bounds.Left) div 2 - Width div 2;
  else
    Exit;
  end;
  case KindY of
    ikyTopFill: Tiles.Top := Bounds.Top + Max(0, Clip.Top - Bounds.Top) div Height * Height;
    ikyBottomFill: Tiles.Top := Bounds.Bottom - (Bounds.Bottom - Clip.Top + Height - 1) div Height * Height;
    ikyTop: Tiles.Top := Bounds.Top;
    ikyBottom: Tiles.Top := Bounds.Bottom - Height;
    ikyCenter: Tiles.Top := Bounds.Top + (Bounds.Bottom - Bounds.Top) div 2 - Height div 2;
  else
    Exit;
  end;
  if KindX in [ikxLeftFill, ikxRightFill] then
    Tiles.Right := Min(Clip.Right, Bounds.Right)
  else
    Tiles.Right := Tiles.Left + Width;
  if KindY in [ikyTopFill, ikyBottomFill] then
    Tiles.Bottom := Min(Clip.Bottom, Bounds.Bottom)
  else
    Tiles.Bottom := Tiles.Top + Height;
  Result := (Tiles.Left < Tiles.Right) and (Tiles.Top < Tiles.Bottom);
end;

function CreateControlByName(Name: WideString; Owner: TObjectGI): TObjectGI;
begin
  if Name = 'Panel' then
    Result := TPanelGI.Create(Owner)
  else if Name = 'PanelScrollBar' then
    Result := TPanelScrollBarGI.Create(Owner)
  else if Name = 'Window' then
    Result := TWindowGI.Create(Owner)
  else if Name = 'SimpleImage' then
    Result := TSimpleImageGI.Create(Owner)
  else if Name = 'TransImage' then
    Result := TTransImageGI.Create(Owner)
  else if Name = 'AlphaImage' then
    Result := TAlphaImageGI.Create(Owner)
  else if Name = 'RotateImage' then
    Result := TRotateImageGI.Create(Owner)
  else if Name = 'RotateImage2' then
    Result := TRotateImage2GI.Create(Owner)
  else if Name = 'RotateImage5' then
    Result := TRotateImage5GI.Create(Owner)
  else if Name = 'RotateImageGAI' then
    Result := TRotateImageGaiGI.Create(Owner)
  else if Name = 'Image' then
    Result := TImageGI.Create(Owner)
  else if Name = 'InfiniteImage' then
    Result := TInfiniteImageGI.Create(Owner)
  else if Name = 'AImage' then
    Result := TAImageGI.Create(Owner)
  else if Name = 'GI' then
    Result := TgiGI.Create(Owner)
  else if Name = 'GAI' then
    Result := TgaiGI.Create(Owner)
  else if Name = 'GAIFile' then
    Result := TGAIFileGI.Create(Owner)
  else if Name = 'MultiImage' then
    Result := TMultiImageGI.Create(Owner)
  else if Name = 'Door' then
    Result := TDoorGI.Create(Owner)
  else if Name = 'SimpleButton' then
    Result := TSimpleButtonGI.Create(Owner)
  else if Name = 'TextButton' then
    Result := TTextButtonGI.Create(Owner)
  else if Name = 'GraphButton' then
    Result := TGraphButtonGI.Create(Owner)
  else if Name = 'Zone' then
    Result := TZoneGI.Create(Owner)
  else if Name = 'Label' then
    Result := TLabelGI.Create(Owner)
  else if Name = 'Edit' then
    Result := TEditGI.Create(Owner)
  else if Name = 'ScrollBar' then
    Result := TScrollBarGI.Create(Owner)
  else if Name = 'CountBar' then
    Result := TCountBarGI.Create(Owner)
  else if Name = 'SBPath' then
    Result := TSBPathGI.Create(Owner)
  else if Name = 'StatusBar' then
    Result := TStatusBarGI.Create(Owner)
  else if Name = 'Planet' then
    Result := TPlanetGI.Create(Owner)
  else if Name = 'PlanetButton' then
    Result := TPlanetButtonGI.Create(Owner)
  else if Name = 'CheckBox' then
    Result := TCheckBoxGI.Create(Owner)
  else if Name = 'RadioGroup' then
    Result := TRadioGroupGI.Create(Owner)
  else if Name = 'Grid' then
    Result := TGridGI.Create(Owner)
  else if Name = 'Line' then
    Result := TLineGI.Create(Owner)
  else if Name = 'Circle' then
    Result := TCircleGI.Create(Owner)
  else if Name = 'Frame' then
    Result := TFrameGI.Create(Owner)
  else if Name = 'ShrLight' then
    Result := TShrLightGI.Create(Owner)
  else if Name = 'GraphBuf' then
    Result := TGraphBufGI.Create(Owner, False)
  else if Name = 'StarField' then
    Result := TStarFieldGI.Create(Owner)
  else if Name = 'StarFieldM' then
    Result := TStarFieldMGI.Create(Owner)
  else if Name = 'StarFieldImg' then
    Result := TStarFieldImgGI.Create(Owner)
  else if Name = 'SpaceCircle' then
    Result := TSpaceCircleGI.Create(Owner)
  else if Name = 'SpaceImg' then
    Result := TSpaceImgGI.Create(Owner)
  else if Name = 'PolyLine' then
    Result := TPolyLineGI.Create(Owner)
  else if Name = 'XviD' then
    Result := TxvidGI.Create(Owner)
  else
    Result := nil;
end;

function ParseImageKindXName(Name: WideString): TImageKindXGI;
begin
  if Name = 'LeftFill' then
    Result := ikxLeftFill
  else if Name = 'CenterFill' then
    Result := ikxCenterFill
  else if Name = 'RightFill' then
    Result := ikxRightFill
  else if Name = 'Left' then
    Result := ikxLeft
  else if Name = 'Center' then
    Result := ikxCenter
  else if Name = 'Right' then
    Result := ikxRight
  else
    raise Exception.Create('GetITDXbyNameGI. name=' + Name);
end;

function ParseImageKindYName(Name: WideString): TImageKindYGI;
begin
  if Name = 'TopFill' then
    Result := ikyTopFill
  else if Name = 'CenterFill' then
    Result := ikyCenterFill
  else if Name = 'BottomFill' then
    Result := ikyBottomFill
  else if Name = 'Top' then
    Result := ikyTop
  else if Name = 'Center' then
    Result := ikyCenter
  else if Name = 'Bottom' then
    Result := ikyBottom
  else
    raise Exception.Create('GetITDYbyNameGI. name=' + Name);
end;

function ParseTextAlignXName(Name: WideString): TTextAlignXGI;
begin
  if Name = 'Left' then
    Result := taxLeft
  else if Name = 'Center' then
    Result := taxCenter
  else if Name = 'Right' then
    Result := taxRight
  else if Name = 'Auto' then
    Result := taxAuto
  else
    raise Exception.Create('GetTTAXbyNameGI. name=' + Name);
end;

function ParseTextAlignYName(Name: WideString): TTextAlignYGI;
begin
  if Name = 'Top' then
    Result := tayTop
  else if Name = 'Center' then
    Result := tayCenter
  else if Name = 'CenterEx' then
    Result := tayCenterEx
  else if Name = 'Bottom' then
    Result := tayBottom
  else if Name = 'Auto' then
    Result := tayAuto
  else
    raise Exception.Create('GetTTAYbyNameGI. name=' + Name);
end;

function ParseEnabledNameGI(Name: WideString): Boolean;
begin
  if (Name = 'Yes') or (Name = 'yes') or (Name = 'True') or (Name = 'true') or (Name = 'TRUE') or (Name = '1') then
    Result := True
  else
    Result := False;
end;

function GetColorGI(ColorText: WideString): Cardinal;
begin
  if CountDelimitedPartsW(ColorText, ',') < 3 then
    raise Exception.Create('GetColorGI. color=' + ColorText);
  Result :=
      CurrentPixelFormat.PackRgbBytes(
          StrToInt(ExtractDelimitedPartW(ColorText, 0, ',')),
          StrToInt(ExtractDelimitedPartW(ColorText, 1, ',')),
          StrToInt(ExtractDelimitedPartW(ColorText, 2, ','))
      );
end;

function GetPointGI(PointText: WideString): TPoint;
begin
  if CountDelimitedPartsW(PointText, ',') < 2 then
    raise Exception.Create('GetPointGI. tstr=' + PointText);
  Result := Classes.Point(StrToInt(ExtractDelimitedPartW(PointText, 0, ',')), StrToInt(ExtractDelimitedPartW(PointText, 1, ',')));
end;

function GetFloatPointGI(PointText: WideString): TPointF;
begin
  if CountDelimitedPartsW(PointText, ',') < 2 then
    raise Exception.Create('GetFloatPointGI. tstr=' + PointText);
  Result :=
      MakePointF(
          ExtractDecimalToSingleW(ExtractDelimitedPartW(PointText, 0, ',')),
          ExtractDecimalToSingleW(ExtractDelimitedPartW(PointText, 1, ','))
      );
end;

function GetRectGI(RectText: WideString): TRect;
begin
  if CountDelimitedPartsW(RectText, ',') < 4 then
    raise Exception.Create('GetRectGI. tstr=' + RectText);
  Result.Left := StrToInt(ExtractDelimitedPartW(RectText, 0, ','));
  Result.Top := StrToInt(ExtractDelimitedPartW(RectText, 1, ','));
  Result.Right := StrToInt(ExtractDelimitedPartW(RectText, 2, ','));
  Result.Bottom := StrToInt(ExtractDelimitedPartW(RectText, 3, ','));
end;

function ParseAutoGeometryFlagsGI(Values: WideString): Integer;
var
  Index, Count, Flags: Integer;
  Part: WideString;
begin
  Flags := 0;
  Count := CountDelimitedPartsW(Values, ',');
  for Index := 0 to Count - 1 do
  begin
    Part := LowerCaseWideString(TrimWideString(ExtractDelimitedPartW(Values, Index, ',')));
    if Part = 'pos' then
      Flags := Flags or agfPosition
    else if Part = 'size' then
      Flags := Flags or agfSize;
  end;
  Result := Flags;
end;

procedure PlaceControlAtScreen(Control: TObjectGI; const Position: TPointF; EffectiveScale: Single);
var
  InheritedScale: Single;
  Local: TPoint;
  ScaleChanged: Boolean;
begin
  if (Control = nil) or (EffectiveScale <= 0) then
    Exit;
  InheritedScale := 1;
  if Control.Parent <> nil then
  begin
    InheritedScale := Control.Parent.GetDisplayScale;
    if Control.PositionModeW then
      InheritedScale := InheritedScale * Control.Parent.ChildWorldScale;
  end;
  ScaleChanged := Control.DisplayScale <> EffectiveScale / InheritedScale;
  Control.DisplayScale := EffectiveScale / InheritedScale;
  Control.UpdateAbsolutePosition;
  Local := Control.LocalPosition;
  Inc(Local.X, Round(Position.X / EffectiveScale) - Control.AbsolutePosition.X);
  Inc(Local.Y, Round(Position.Y / EffectiveScale) - Control.AbsolutePosition.Y);
  Control.SetPosition(Local);
  Control.UpdateAbsolutePosition;
  Control.UpdateSubtreeHitBounds;
  // SetPosition may be a no-op when only scale changes at the same origin.
  if ScaleChanged and (Control.MessageLoop <> nil) then
    Control.MessageLoop.InvalidateViewport;
end;

procedure PlaceControlAtScreen(Control: TObjectGI; const Position: TPoint; EffectiveScale: Single);
begin
  PlaceControlAtScreen(Control, MakePointF(Position.X, Position.Y), EffectiveScale);
end;

function ScaledChildPosition(const ParentPosition, ChildPosition: TPoint; RelativeScale: Single): TPoint;
begin
  Result := Point(Round(ParentPosition.X / RelativeScale) + ChildPosition.X, Round(ParentPosition.Y / RelativeScale) + ChildPosition.Y);
end;

function ControlViewportBounds(Control: TObjectGI): TRect;
var
  Scale: Single;
begin
  Scale := Control.GetDisplayScale;
  Result := Rect(0, 0, Ceil(GameScreenWidth / Scale), Ceil(GameScreenHeight / Scale));
end;

function ControlIntersectsViewport(Control: TObjectGI; Margin: Single): Boolean;
var
  Scale: Single;
begin
  Scale := Control.GetDisplayScale;
  with Control.HitTestBounds do
    Result :=
        not ((Cardinal(GameScreenWidth) * -Margin > Right * Scale)
            or (Cardinal(GameScreenWidth) * (1 + Margin) < Left * Scale)
            or (Cardinal(GameScreenHeight) * -Margin > Bottom * Scale)
            or (Cardinal(GameScreenHeight) * (1 + Margin) < Top * Scale));
end;

function MobileControlsInset: Integer;
var
  Presentation: TGamePresentation;
  Edge: Double;
begin
  // GameActivity.createTools places a 48 dp square in the top left corner.
  // Leave another 8 dp between it and adjacent touch targets.
  Result := 0;
  if not GameWindowIsMobile then
    Exit;
  Presentation := GetGameUiPresentation;
  Edge := 56 * Presentation.Metrics.Density;
  if (Presentation.OutputRect.Left < Edge) and (Presentation.OutputRect.Top < Edge) then
    Result := Ceil(Edge / Presentation.PixelScale);
end;

procedure FitMobileControl(Control: TObjectGI; const Bounds: TRect; MaximumScale: Single; PreferredDpScale: Single);
var
  ControlBounds: TRect;
  Width, Height: Integer;
  Scale: Single;
  Position: TPointF;
begin
  if not GameMobileUiEnabled or (Control = nil) then
    Exit;
  // Inactive panels defer geometry updates until shown, but still need fitting.
  Control.UpdateAbsolutePosition;
  Control.UpdateSubtreeHitBounds;
  ControlBounds := Control.HitTestBounds;
  Width := ControlBounds.Right - ControlBounds.Left;
  Height := ControlBounds.Bottom - ControlBounds.Top;
  if (Width <= 0) or (Height <= 0) or (Bounds.Right <= Bounds.Left) or (Bounds.Bottom <= Bounds.Top) then
    Exit;
  // Desired size is in dp, independently of the display's pixel resolution.
  // Tight bounds can reduce it continuously; integer-first fitting discarded
  // useful room and changed size abruptly at physical-resolution thresholds.
  Scale := Min(GetGameMobileUiScale(PreferredDpScale), Min((Bounds.Right - Bounds.Left) / Width, (Bounds.Bottom - Bounds.Top) / Height));
  if MaximumScale > 0 then
    Scale := Min(Scale, MaximumScale);
  Position.X := (Bounds.Left + Bounds.Right) / 2 + (Control.AbsolutePosition.X - (ControlBounds.Left + ControlBounds.Right) / 2) * Scale;
  Position.Y := (Bounds.Top + Bounds.Bottom) / 2 + (Control.AbsolutePosition.Y - (ControlBounds.Top + ControlBounds.Bottom) / 2) * Scale;
  PlaceControlAtScreen(Control, Position, Scale);
end;

procedure BreakUiMessage;
begin
  raise EBreakMessageGI.Create('No error');
end;

end.
