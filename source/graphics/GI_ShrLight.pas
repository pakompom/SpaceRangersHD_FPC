unit GI_ShrLight;

{$I GameOptions.inc}

interface

uses
  EC_BlockPar,
  GI_MessageLoop,
  Types;

type

  TShrLightGI = class;

  TShrLightGI = class(TObjectGI)
    LightShift: Integer;
    procedure Clear; override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    procedure SetLightShift(Value: Integer);
    procedure LoadLightProperties(Block: TBlockParEC);
  end;

implementation

uses
  GameDiagnostics,
  GlobalsV,
  GR_DX,
  GR_Main,
  SysUtils;

var
  ShiftWarningLogged: Boolean = False;

constructor TShrLightGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  LightShift := 1;
end;

procedure TShrLightGI.Clear;
begin
  LightShift := 1;
  inherited Clear;
end;

procedure TShrLightGI.SetLightShift(Value: Integer);
begin
  if LightShift <> Value then
  begin
    LightShift := Value;
    Invalidate;
  end;
end;

procedure TShrLightGI.LoadFromConfigPath(const Path: WideString);
begin
  inherited LoadFromConfigPath(Path);
  LoadLightProperties(UiStyleConfig.GetBlockByPath(Path));
end;

procedure TShrLightGI.LoadFromBlock(Block: TBlockParEC);
begin
  inherited LoadFromBlock(Block);
  LoadLightProperties(Block);
end;

procedure TShrLightGI.LoadLightProperties(Block: TBlockParEC);
begin
  if Block.CountParams('ShrLight') > 0 then
    SetLightShift(StrToInt(AnsiString(Block.GetParam('ShrLight'))));
end;

procedure TShrLightGI.Draw(ClipRect: TRect);
var
  Alpha: Integer;
begin
  case LightShift of
    0: Exit;
    -2: Alpha := 64;
    // Keep the original hardware shading for the arcade result panels (2).
    -1, 1, 2: Alpha := 128;
  else
    Alpha := 255;
    if not ShiftWarningLogged then
    begin
      ShiftWarningLogged := True;
      LogGameMessage(gllWarning, 'renderer', UnicodeFormat('Unsupported ShrLight shift=%d; config=%s', [LightShift, ConfigPath]));
    end;
  end;
  DrawColoredRect(ClipRect.Left, ClipRect.Top, ClipRect.Right - ClipRect.Left, ClipRect.Bottom - ClipRect.Top, 0, Alpha, True, @ClipRect);
end;

end.
