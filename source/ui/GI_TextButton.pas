unit GI_TextButton;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_BlockPar,
  EC_CacheBitmap,
  EC_CacheFont,
  GI_MessageLoop,
  Types;

type
  TTextButtonKindGI = (tbMomentary, tbToggle);

  TTextButtonGI = class;

  TTextButtonGI = class(TObjectGI)
  private
    TouchPreview: Boolean;
  public
    FontCache: TCFontControlEC;
    ImageCache: TCBitmapControlEC;
    Kind: TTextButtonKindGI;
    Caption: WideString;
    CaptionColor: Cardinal;
    CaptionActiveColor: Cardinal;
    BorderLightColor: Cardinal;
    BorderDarkColor: Cardinal;
    Hover: Boolean;
    Down: Boolean;
    DownCallback: TObjectNotifyEventGI;
    UpCallback: TObjectNotifyEventGI;
    procedure Clear; override;
    procedure QueueImageLoad(PendingLoads: TList); override;
    procedure LoadFromConfigPath(const Path: WideString); override;
    procedure OnMouseEnter; override;
    procedure OnMouseLeave; override;
    procedure OnActivate; override;
    procedure OnDeactivate; override;
    procedure CancelPointerInput; override;
    function BeginTouchPress(Point: TPoint): Boolean; override;
    procedure CancelTouchPress; override;
    procedure ProcessLeftButtonDown(KeyState: Cardinal; Point: TPoint); override;
    procedure ProcessLeftButtonUp(KeyState: Cardinal; Point: TPoint); override;
    procedure Draw(ClipRect: TRect); override;
    procedure LoadFromBlock(Block: TBlockParEC); override;
    constructor Create(Owner: TObjectGI);
    destructor Destroy; override;
  end;

implementation

uses
  SysUtils,
  EC_Str,
  GameGraphics,
  GR_DX,
  GR_Main,
  GI_Main;

constructor TTextButtonGI.Create(Owner: TObjectGI);
begin
  inherited Create(Owner);
  TouchInteraction := tiTap;
  FontCache := TCFontControlEC.Create;
  ImageCache := TCBitmapControlEC.Create;
  CaptionColor := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  CaptionActiveColor := CurrentPixelFormat.PackRgbBytes(255, 0, 0);
  BorderLightColor := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  BorderDarkColor := CurrentPixelFormat.PackRgbBytes(55, 55, 55);
  Kind := tbMomentary;
end;

destructor TTextButtonGI.Destroy;
begin
  FontCache.Free;
  FontCache := nil;
  ImageCache.Free;
  ImageCache := nil;
  inherited Destroy;
end;

procedure TTextButtonGI.Clear;
begin
  CancelTouchPress;
  inherited Clear;
  CaptionColor := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  CaptionActiveColor := CurrentPixelFormat.PackRgbBytes(255, 0, 0);
  BorderLightColor := CurrentPixelFormat.PackRgbBytes(255, 255, 255);
  BorderDarkColor := CurrentPixelFormat.PackRgbBytes(55, 55, 55);
  Caption := '';
  MouseBlocking := True;
end;

procedure TTextButtonGI.OnActivate;
begin
  inherited OnActivate;
  if HitTestCursor then
    Hover := True
  else
    Hover := False;
  if Kind = tbMomentary then
    Down := False;
  Invalidate;
end;

procedure TTextButtonGI.OnDeactivate;
begin
  CancelTouchPress;
  inherited OnDeactivate;
  Hover := False;
  Down := False;
  Invalidate;
end;

procedure TTextButtonGI.CancelPointerInput;
begin
  CancelTouchPress;
  inherited CancelPointerInput;
  // Only normal buttons have a transient press. A latched button's Down state
  // is its value; keep it, and never dispatch release callbacks on cancellation.
  if (Kind = tbMomentary) and Down then
  begin
    Down := False;
    Invalidate;
  end;
end;

function TTextButtonGI.BeginTouchPress(Point: TPoint): Boolean;
begin
  Result := inherited BeginTouchPress(Point);
  if Result then
  begin
    TouchPreview := True;
    Invalidate;
  end;
end;

procedure TTextButtonGI.CancelTouchPress;
begin
  if not TouchPreview then
    Exit;
  TouchPreview := False;
  Invalidate;
end;

procedure TTextButtonGI.OnMouseEnter;
begin
  inherited OnMouseEnter;
  if not IsOccludedAtPoint(LogicalToScreenPoint(AbsolutePosition)) then
  begin
    Hover := True;
    Invalidate;
  end;
end;

procedure TTextButtonGI.OnMouseLeave;
begin
  inherited OnMouseLeave;
  if Kind = tbMomentary then
  begin
    if Down then
    begin
      Down := False;
      DispatchNamedEvent(nceButtonUp, 0, 0);
      if Assigned(UpCallback) then
        UpCallback(Self);
    end;
  end;
  Hover := False;
  Invalidate;
end;

procedure TTextButtonGI.ProcessLeftButtonDown(KeyState: Cardinal; Point: TPoint);
begin
  if not AllowsTouchActivation then
    Exit;
  inherited ProcessLeftButtonDown(KeyState, Point);
  if IsOccludedAtPoint(Point) then
    Exit;
  if Kind = tbMomentary then
  begin
    Down := True;
    DispatchNamedEvent(nceButtonDown, Point.X, Point.Y);
    if Assigned(DownCallback) then
      DownCallback(Self);
  end
  else
  begin
    if Down then
    begin
      Down := False;
      DispatchNamedEvent(nceButtonUp, Point.X, Point.Y);
      if Assigned(UpCallback) then
        UpCallback(Self);
    end
    else
    begin
      Down := True;
      DispatchNamedEvent(nceButtonDown, Point.X, Point.Y);
      if Assigned(DownCallback) then
        DownCallback(Self);
    end;
  end;
  Invalidate;
end;

procedure TTextButtonGI.ProcessLeftButtonUp(KeyState: Cardinal; Point: TPoint);
begin
  if not AllowsTouchActivation then
    Exit;
  inherited ProcessLeftButtonUp(KeyState, Point);
  if IsOccludedAtPoint(Point) then
    Exit;
  if Kind = tbMomentary then
  begin
    Down := False;
    Invalidate;
    DispatchNamedEvent(nceButtonUp, Point.X, Point.Y);
    if Assigned(UpCallback) then
      if MessageLoop.ConsumeTimerTickChange then
        UpCallback(Self);
  end;
end;

procedure TTextButtonGI.LoadFromConfigPath(const Path: WideString);
var
  Block: TBlockParEC;
  Text: WideString;
  Red, Green, Blue: Byte;
begin
  inherited LoadFromConfigPath(Path);
  Block := UiStyleConfig.GetBlockByPath(Path);
  if Block.CountParams('Font') > 0 then
    FontCache.SetCacheKey(Block.GetParam('Font'));
  if Block.CountParams('Caption') > 0 then
  begin
    Caption := Block.GetParam('Caption');
    if LanguageDataConfig.CountParamsByPath(Caption) > 0 then
      Caption := LanguageDataConfig.GetParamByPathOrMarker(Caption);
  end;
  if Block.CountParams('Image') > 0 then
    ImageCache.SetCacheKey(Block.GetParam('Image'));
  if Block.CountParams('CaptionColor') > 0 then
  begin
    Text := Block.GetParam('CaptionColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    CaptionColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('CaptionActiveColor') > 0 then
  begin
    Text := Block.GetParam('CaptionActiveColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    CaptionActiveColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('BorderLightColor') > 0 then
  begin
    Text := Block.GetParam('BorderLightColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    BorderLightColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('BorderDarkColor') > 0 then
  begin
    Text := Block.GetParam('BorderDarkColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    BorderDarkColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('Kind') > 0 then
  begin
    if Block.GetParam('Kind') = 'Normal' then
      Kind := tbMomentary
    else
      Kind := tbToggle;
  end;
end;

procedure TTextButtonGI.LoadFromBlock(Block: TBlockParEC);
var
  Text: WideString;
  Red, Green, Blue: Byte;
begin
  inherited LoadFromBlock(Block);
  if Block.CountParams('Font') > 0 then
    FontCache.SetCacheKey(Block.GetParam('Font'));
  if Block.CountParams('Caption') > 0 then
  begin
    Caption := Block.GetParam('Caption');
    if LanguageDataConfig.CountParamsByPath(Caption) > 0 then
      Caption := LanguageDataConfig.GetParamByPathOrMarker(Caption);
  end;
  if Block.CountParams('Image') > 0 then
    ImageCache.SetCacheKey(Block.GetParam('Image'));
  if Block.CountParams('CaptionColor') > 0 then
  begin
    Text := Block.GetParam('CaptionColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    CaptionColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('CaptionActiveColor') > 0 then
  begin
    Text := Block.GetParam('CaptionActiveColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    CaptionActiveColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('BorderLightColor') > 0 then
  begin
    Text := Block.GetParam('BorderLightColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    BorderLightColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('BorderDarkColor') > 0 then
  begin
    Text := Block.GetParam('BorderDarkColor');
    Red := StrToInt(ExtractDelimitedPartW(Text, 0, ','));
    Green := StrToInt(ExtractDelimitedPartW(Text, 1, ','));
    Blue := StrToInt(ExtractDelimitedPartW(Text, 2, ','));
    BorderDarkColor := CurrentPixelFormat.PackRgbBytes(Red, Green, Blue);
  end;
  if Block.CountParams('Kind') > 0 then
  begin
    if Block.GetParam('Kind') = 'Normal' then
      Kind := tbMomentary
    else
      Kind := tbToggle;
  end;
end;

procedure TTextButtonGI.Draw(ClipRect: TRect);
var
  Font: TCFontEC;
  Bitmap: TCBitmapEC;
  Texture: IGameImage;
begin
  if (ImageCache <> nil) and (ImageCache.CacheKey <> '') then
  begin
    Bitmap := AcquireOrCreateBitmap(ImageCache);
    try
      DrawTexture(Bitmap.Bitmap.GetTexture, HitTestBounds.Left, HitTestBounds.Top, 255, RgbWhite, @ClipRect, False);
    finally
      ImageCache.Release;
    end;
  end;
  if (Caption <> '') and (ClientSize.X > 0) and (ClientSize.Y > 0) then
  begin
    Font := AcquireCachedFont(FontCache);
    try
      Font.ResetTextMeasureState;
      if Hover then
        Font.DefaultColor := Color565ToArgb(CaptionActiveColor)
      else
        Font.DefaultColor := Color565ToArgb(CaptionColor);
      Font.RenderTaggedTextToTexture(Caption, ClientSize.X, ClientSize.Y, Ord(taxCenter), Ord(tayCenter), False, nil, Texture);
      DrawTexture(Texture, HitTestBounds.Left, HitTestBounds.Top, 255, RgbWhite, @ClipRect, False);
    finally
      FontCache.Release;
    end;
  end;
  if Down or TouchPreview then
    DrawBeveledBorder(HitTestBounds, ClipRect, BorderDarkColor, BorderLightColor)
  else
    DrawBeveledBorder(HitTestBounds, ClipRect, BorderLightColor, BorderDarkColor);
  inherited Draw(ClipRect);
end;

procedure TTextButtonGI.QueueImageLoad(PendingLoads: TList);
begin
  FontCache.QueueLoadIfMissing(PendingLoads);
  if ImageCache <> nil then
    ImageCache.QueueLoadIfMissing(PendingLoads);
end;

end.
