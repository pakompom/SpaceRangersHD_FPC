unit MatrixText;

{$I GameOptions.inc}

interface

uses
  GR_GraphBuf,
  Types;

procedure DrawBattleText(
    Buffer: TGraphBufGR;
    Text, FontName: PWideChar;
    Color: Cardinal;
    Width, Height, AlignX, AlignY, Wrap, OffsetX, OffsetY: Integer;
    SourceClip: TRect
);

implementation

uses
  Classes,
  GameGraphics,
  GR_Main,
  EC_CacheFont;

procedure DrawBattleText(
    Buffer: TGraphBufGR;
    Text, FontName: PWideChar;
    Color: Cardinal;
    Width, Height, AlignX, AlignY, Wrap, OffsetX, OffsetY: Integer;
    SourceClip: TRect
);
var
  Control: TCFontControlEC;
  Font: TCFontEC;
  Layout: TTaggedTextLayoutEC;
  Pixels: TGamePixels;
  Clip: TRect;
begin
  Font := nil;
  Layout := nil;
  Control := TCFontControlEC.Create;
  try
    Control.SetCacheKey(WideString(FontName));
    Font := AcquireCachedFont(Control);
    Font.ResetTextMeasureState;
    if (Width = 0) and (Wrap <> 0) then
      RaiseWideMessage('robot text');
    Layout := TTaggedTextLayoutEC.Create(Font, WideString(Text), Width, Wrap <> 0);
    if Width = 0 then
    begin
      Width := Layout.Size.X + 4;
      SourceClip.Right := Width;
    end;
    if Height = 0 then
    begin
      Height := Layout.Size.Y + 4;
      SourceClip.Bottom := Height;
    end;
    Buffer.AllocateRgbaTight(Width, Height);
    Buffer.ClearPixels;
    if not Types.IntersectRect(Clip, Classes.Rect(0, 0, Width, Height), SourceClip) then
      Exit;
    // MatrixGame uses 1 for baseline centering, 2 for bottom and 3 for top.
    case AlignY of
      1: AlignY := 2;
      2: AlignY := 3;
      3: AlignY := 0;
    end;
    Font.DefaultColor := Color;
    Pixels.Bits := Buffer.GetPixels;
    Pixels.Pitch := Buffer.PitchBytes;
    Layout.Draw(Pixels, Clip, Width, Height, AlignX, AlignY, 2, OffsetX, OffsetY);
  finally
    Layout.Free;
    if Font <> nil then
      Control.Release;
    Control.Free;
  end;
end;

end.
