unit GI_XviD;

{$I GameOptions.inc}

interface

uses
  GI_MessageLoop,
  GameAVI;

type
  TxvidGI = class(TObjectGI)
  private
    AviFile: TGameAVI;
    DecodedFrameCount, FrameCount: Integer;
    FramesPerSecond: Double;
    FillViewport: Boolean;
  public
    procedure Clear; override;
    function ImageOpen(const FileName: WideString; FillViewport: Boolean): Boolean;
    procedure ImageClose;
    function SetPlaybackTime(TimeMs: Double): Boolean;
    procedure SetFramePosition(Frame: Integer);
  end;

implementation

uses
  GameDiagnostics,
  SysUtils,
  GameGraphics,
  GR_Main;

procedure TxvidGI.Clear;
begin
  ImageClose;
  inherited Clear;
end;

function TxvidGI.ImageOpen(const FileName: WideString; FillViewport: Boolean): Boolean;
begin
  ImageClose;
  try
    if GameRenderer = nil then
      raise Exception.Create('Video playback requires a renderer');
    AviFile := TGameAVI.Create(FileName);
    FramesPerSecond := AviFile.FramesPerSecond;
    FrameCount := AviFile.FrameCount;
    DecodedFrameCount := 0;
    Self.FillViewport := FillViewport;
    OffscreenTexture := GameRenderer.CreateTexture(AviFile.Width, AviFile.Height, pfXRGB8888);
    SetFramePosition(1);
    Result := True;
  except
    on E: Exception do
    begin
      LogCurrentGameException('video', 'opening movie ' + FileName, gllWarning);
      ImageClose;
      Result := False;
    end;
  end;
end;

procedure TxvidGI.ImageClose;
begin
  FreeAndNil(AviFile);
  OffscreenTexture := nil;
end;

function TxvidGI.SetPlaybackTime(TimeMs: Double): Boolean;
var
  Frame: Integer;
begin
  Frame := Round(0.001 * TimeMs * FramesPerSecond);
  Result := Frame >= FrameCount;
  if Result then
    Frame := FrameCount - 1;
  SetFramePosition(Frame);
end;

procedure TxvidGI.SetFramePosition(Frame: Integer);
var
  Pixels: TGamePixels;
begin
  while (AviFile <> nil) and (Frame > DecodedFrameCount) do
  begin
    OffscreenTexture.Lock(Pixels);
    try
      AviFile.DecodeFrame(DecodedFrameCount, Pixels.Bits, Pixels.Pitch);
    finally
      OffscreenTexture.Unlock;
    end;
    Inc(DecodedFrameCount);
    OffscreenFillViewport := FillViewport;
    OffscreenFrameUpdated := True;
    if DecodedFrameCount = FrameCount then
      FreeAndNil(AviFile);
  end;
end;

end.
