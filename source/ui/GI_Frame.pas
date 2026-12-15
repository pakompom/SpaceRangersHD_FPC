unit GI_Frame;

{$I GameOptions.inc}

interface

uses
  EC_BlockPar,
  GI_MessageLoop,
  Types;

type

  TFrameGI = class;

  {$Z1}
  TFrameKindGI = (fkHide = 0, fkRect = 1);

  TFrameGI = class(TObjectGI)
    Kind: TFrameKindGI;
    Color: Cardinal;
    FillColor: Cardinal;
    Fill: Boolean;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
    procedure SetKind(Value: TFrameKindGI);
    procedure SetColor(Value: Cardinal);
    procedure SetFillColor(Value: Cardinal);
    procedure SetFill(Value: Boolean);
    procedure LoadFrameProperties(Block: TBlockParEC);
  end;

implementation

uses
  GlobalsV,
  GI_Main,
  GR_DX,
  GR_Main;

constructor TFrameGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  Kind := fkHide;
  Fill := False;
end;

destructor TFrameGI.Destroy;
begin
  inherited Destroy;
end;

procedure TFrameGI.Clear;
begin
  Kind := fkHide;
  inherited Clear;
end;

procedure TFrameGI.SetKind(Value: TFrameKindGI);
begin
  if Kind <> Value then
  begin
    Kind := Value;
    Invalidate;
  end;
end;

procedure TFrameGI.SetColor(Value: Cardinal);
begin
  if Color <> Value then
  begin
    Color := Value;
    Invalidate;
  end;
end;

procedure TFrameGI.SetFillColor(Value: Cardinal);
begin
  if FillColor <> Value then
  begin
    FillColor := Value;
    Invalidate;
  end;
end;

procedure TFrameGI.SetFill(Value: Boolean);
begin
  if Fill <> Value then
  begin
    Fill := Value;
    Invalidate;
  end;
end;

procedure TFrameGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadFrameProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TFrameGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadFrameProperties(Block);
end;

procedure TFrameGI.LoadFrameProperties(Block: TBlockParEC);
begin
  if Block.CountParams('Kind') > 0 then
  begin
    if Block.GetParam('Kind') = 'Hide' then
      Kind := fkHide
    else if Block.GetParam('Kind') = 'Rect' then
      Kind := fkRect;
  end;
  if Block.CountParams('Color') > 0 then
    SetColor(GetColorGI(Block.GetParam('Color')));
  if Block.CountParams('ColorFill') > 0 then
    SetFillColor(GetColorGI(Block.GetParam('ColorFill')));
  if Block.CountParams('Fill') > 0 then
    SetFill(ParseEnabledNameGI(Block.GetParam('Fill')));
end;

procedure TFrameGI.Draw(ClipRect: TRect);
begin
  if Fill then
    DrawColoredRect(
        ClipRect.Left,
        ClipRect.Top,
        ClipRect.Right - ClipRect.Left,
        ClipRect.Bottom - ClipRect.Top,
        Color565ToArgb(FillColor),
        255,
        True,
        @ClipRect
    );
  if Kind = fkRect then
    DrawBeveledBorder(HitTestBounds, ClipRect, Color, Color);
end;

end.
