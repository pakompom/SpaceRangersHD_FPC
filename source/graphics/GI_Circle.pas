unit GI_Circle;

{$I GameOptions.inc}

interface

uses
  EC_BlockPar,
  GI_MessageLoop,
  Types;

type

  TCircleGI = class;

  {$Z1}
  TCircleKindGI = (ckSimple = 0, ckCircle = 1, ckFill = 2, ckShrLight = 3, ckMulLight = 4);

  TCircleGI = class(TObjectGI)
    Kind: TCircleKindGI;
    Color: Cardinal;
    Center: TPoint;
    Radius: Integer;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    procedure SetKind(Value: TCircleKindGI);
    procedure SetColor(Value: Cardinal);
    procedure SetCenter(Value: TPoint);
    procedure SetRadius(Value: Integer);
    procedure LoadShapeProperties(Block: TBlockParEC);
  end;

implementation

uses
  GlobalsV,
  GR_Main,
  GR_DX,
  GI_Main,
  Classes,
  SysUtils,
  Math;

constructor TCircleGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  Kind := ckSimple;
  Color := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  Center := Classes.Point(0, 0);
  Radius := 10;
end;

procedure TCircleGI.Clear;
begin
  Kind := ckSimple;
  Color := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  Center := Classes.Point(0, 0);
  Radius := 10;
  inherited Clear;
end;

procedure TCircleGI.SetKind(Value: TCircleKindGI);
begin
  if Value <> Kind then
  begin
    Kind := Value;
    Invalidate;
  end;
end;

procedure TCircleGI.SetColor(Value: Cardinal);
begin
  if Color <> Value then
  begin
    Color := Value;
    Invalidate;
  end;
end;

procedure TCircleGI.SetCenter(Value: TPoint);
begin
  if (Center.X <> Value.X) or (Center.Y <> Value.Y) then
  begin
    Center := Value;
    Invalidate;
  end;
end;

procedure TCircleGI.SetRadius(Value: Integer);
begin
  if Radius <> Value then
  begin
    Radius := Value;
    Invalidate;
  end;
end;

procedure TCircleGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  LoadShapeProperties(Block);
end;

procedure TCircleGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadShapeProperties(Block);
end;

procedure TCircleGI.LoadShapeProperties(Block: TBlockParEC);
var
  Text: WideString;
begin
  if Block.CountParams('Kind') > 0 then
  begin
    Text := Block.GetParam('Kind');
    if Text = 'Simple' then
      SetKind(ckSimple)
    else if Text = 'Circle' then
      SetKind(ckCircle)
    else if Text = 'Fill' then
      SetKind(ckFill)
    else if Text = 'ShrLight' then
      SetKind(ckShrLight)
    else if Text = 'MulLight' then
      SetKind(ckMulLight);
  end;
  if Block.CountParams('Color') > 0 then
    SetColor(GetColorGI(Block.GetParam('Color')));
  if Block.CountParams('Radius') > 0 then
    SetRadius(StrToInt(Block.GetParam('Radius')));
  if Block.CountParams('Center') > 0 then
    SetCenter(GetPointGI(Block.GetParam('Center')));
end;

procedure TCircleGI.Draw(ClipRect: TRect);
var
  X, Y, R, Top, Bottom: Integer;
begin
  if Kind in [ckSimple, ckFill] then
  begin
    R := Min(HitTestBounds.Bottom - HitTestBounds.Top, HitTestBounds.Right - HitTestBounds.Left) div 2;
    X := (HitTestBounds.Right + HitTestBounds.Left) div 2;
    Y := (HitTestBounds.Bottom + HitTestBounds.Top) div 2;
    if R > 0 then
      DrawCircle(X, Y, R, Color565ToArgb(Color), 255, Ord(Kind = ckFill), @ClipRect);
  end
  else if Radius > 0 then
  begin
    if Kind = ckCircle then
      DrawCircle(Center.X, Center.Y, Radius, Color565ToArgb(Color), 255, 0, @ClipRect)
    else if Kind = ckShrLight then
    begin
      Top := Max(ClipRect.Top, Center.Y - Radius);
      Bottom := Min(ClipRect.Bottom, Center.Y + Radius);
      if Top > ClipRect.Top then
        DrawColoredRect(ClipRect.Left, ClipRect.Top, ClipRect.Right - ClipRect.Left, Top - ClipRect.Top, 0, 127, True, @ClipRect);
      if Bottom < ClipRect.Bottom then
        DrawColoredRect(ClipRect.Left, Bottom, ClipRect.Right - ClipRect.Left, ClipRect.Bottom - Bottom, 0, 127, True, @ClipRect);
      if Bottom <= Top then
        Exit;
      if Center.X - Radius > ClipRect.Left then
        DrawColoredRect(ClipRect.Left, Top, Center.X - Radius - ClipRect.Left, Bottom - Top, 0, 127, True, @ClipRect);
      if Center.X + Radius < ClipRect.Right then
        DrawColoredRect(Center.X + Radius, Top, ClipRect.Right - Center.X - Radius, Bottom - Top, 0, 127, True, @ClipRect);
      DrawCircle(Center.X, Center.Y, Radius, 0, 127, 2, @ClipRect);
    end;
  end;
end;

end.
