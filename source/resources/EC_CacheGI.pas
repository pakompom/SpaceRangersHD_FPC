unit EC_CacheGI;

{$I GameOptions.inc}

interface

uses
  Classes,
  EC_Buf,
  EC_Cache,
  GR_DX,
  GR_GraphBuf,
  GR_gi,
  Types,
  GameGraphics;

type

  TCGiControlEC = class;

  TCGiEC = class;

  TCGiControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCGiEC = class(TCacheDataEC)
    Image: TgiGR;
    SurfaceCache: TTextureGR;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
    procedure Draw(X, Y, Alpha: Integer; const ClipRect: TRect; MirrorHorizontal: Boolean = False);
    procedure ApplyWideScreenLayoutFixups(SourceBuffer: TBufEC; const ResourceKey: WideString);
  end;

function AcquireCachedGi(Control: TCacheControlEC): TCGiEC;
function CreateGiTexture(Image: TgiGR; Left, Top, W, H: Integer): IGameImage;

implementation

uses
  GameDiagnostics,
  EC_Mem,
  EC_Str,
  GI_LayoutMetrics,
  GR_Main,
  Math,
  SysUtils;

procedure TCGiControlEC.QueueLoadIfMissing(PendingLoads: TList);
var
  Control: TCGiControlEC;
begin
  if RetainCount > 0 then
    Exit;
  if BoundData <> nil then
    Exit;
  if HasEmptyCacheKey then
    Exit;
  if GlobalCache.FindDataByKeyAndClass(CacheKey, TCGiEC) = nil then
  begin
    Control := TCGiControlEC.Create;
    GlobalCache.ResetControl(Control);
    Control.SetCacheKey(CacheKey);
    PendingLoads.Add(Control);
  end;
end;

function TCGiControlEC.CreateData: TCacheDataEC;
begin
  Result := TCGiEC.Create;
end;

function AcquireCachedGi(Control: TCacheControlEC): TCGiEC;
begin
  Result := Control.AcquireDataFromConfig(TCGiEC) as TCGiEC;
end;

function TCGiControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireCachedGi(Self);
end;

constructor TCGiEC.Create;
begin
  inherited Create;
  Image := TgiGR.Create;
end;

destructor TCGiEC.Destroy;
begin
  Image.Free;
  FreeTextureCache(SurfaceCache);
  inherited Destroy;
end;

function CreateGiTexture(Image: TgiGR; Left, Top, W, H: Integer): IGameImage;
var
  Data: TGamePixels;
begin
  if (W <= 0) or (H <= 0) then
    Exit(nil);
  if (Image.Header.Format = 0) and (Image.Header.AlphaMask = 0) then
    Result := GR_CreateTexture(W, H, pfRGB565)
  else
    Result := GR_CreateTexture(W, H, pfARGB8888);
  Result.Lock(Data);
  try
    if Image.Header.Format = 0 then
      Image.DecodeRawRegion(Data.Bits, Data.Pitch, Left, Top, W, H, True)
    else
      Image.DecodeToPixels(Data.Bits, Data.Pitch, True);
  finally
    Result.Unlock;
  end;
end;

procedure TCGiEC.Draw(X, Y, Alpha: Integer; const ClipRect: TRect; MirrorHorizontal: Boolean);
var
  Size: TPoint;
  Left, Top, W, H, Index, DestX: Integer;
  Texture: IGameImage;
  Decoded: array of Cardinal;

  function CreateTile: IGameImage;
  begin
    if (Image.Header.Format = 0) or ((W = Size.X) and (H = Size.Y)) then
      Exit(CreateGiTexture(Image, Left, Top, W, H));
    // Encoded planes can span tile boundaries. Decode once, including transparent gaps.
    if Decoded = nil then
    begin
      SetLength(Decoded, SizeInt(Size.X) * Size.Y);
      Image.DecodeToPixels(@Decoded[0], Size.X * 4, False);
    end;
    Result := CreateTextureFromPixels(W, H, pfARGB8888, @Decoded[Top * Size.X + Left], Size.X * 4);
  end;

begin
  Size := Image.GetContentSize;
  if (Size.X <= 0) or (Size.Y <= 0) then
    Exit;
  if SurfaceCache = nil then
    SurfaceCache := CreateTextureCache;
  Top := 0;
  Index := 0;
  while Top < Size.Y do
  begin
    H := Min(Size.Y - Top, MaxTextureSize.Y);
    Left := 0;
    while Left < Size.X do
    begin
      W := Min(Size.X - Left, MaxTextureSize.X);
      Texture := SurfaceCache.GetSurface(Index);
      if Texture = nil then
      begin
        Texture := CreateTile;
        SurfaceCache.SetSurface(Texture, Index);
      end;
      if MirrorHorizontal then
        DestX := X + Size.X - Left - W
      else
        DestX := X + Left;
      DrawTexture(Texture, DestX, Y + Top, Alpha, RgbWhite, @ClipRect, MirrorHorizontal);
      Inc(Index);
      Inc(Left, W);
    end;
    Inc(Top, H);
  end;
end;

procedure TCGiEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
begin
  ApplyWideScreenLayoutFixups(SourceBuffer, CacheKey);
  Image.LoadRawGiFromBuffer(SourceBuffer);
  ResidentBytes := Image.DataSize;
end;

procedure TCGiEC.ApplyWideScreenLayoutFixups(SourceBuffer: TBufEC; const ResourceKey: WideString);
var
  WorkingImage: TgiGR;
  LayoutSize: TPoint;
  LayoutWidth, LayoutHeight, ExtraWidth, LayoutExtraHeight: Integer;
  Quiet: Boolean;
  SourceGraph, DestGraph: TGraphBufGR;
  VerticalAlign, ImageWidth, ImageHeight: Integer;
  Header: PgiHeaderGR;
  HeaderBytes: Pointer;
  Delta, Remainder, ExtraHeight: Integer;
  HudWidth, HudHeight, Separator: Integer;
  HudKey, HudPrefix, HudDimensions: WideString;
  ContentKey: WideString;
  ContentExtraHeight, ContentHeight: Integer;
  PreserveAlpha: Boolean;
  DialogueExpansion: TDialogueExpansion;

  procedure RenderGiBufferToGraphBuf(SourceBuffer: TBufEC; DestGraphBuf: TGraphBufGR);
  begin
    WorkingImage := TgiGR.Create;
    WorkingImage.LoadRawGiFromBuffer(SourceBuffer);
    DestGraphBuf.AllocateRgbaTight(WorkingImage.GetContentSize.X, WorkingImage.GetContentSize.Y);
    WorkingImage.DecodeToGraphBuf(DestGraphBuf, False);
    WorkingImage.ClearData;
    WorkingImage.Free;
  end;

  procedure StoreGraphBufAsRawGiBuffer(DestBuffer: TBufEC; SourceGraphBuf: TGraphBufGR; StorageMode: Integer);
  begin
    WorkingImage := TgiGR.Create;
    WorkingImage.CreateFromGraphBuf(SourceGraphBuf, StorageMode);
    DestBuffer.Clear;
    DestBuffer.AddBytes(WorkingImage.Data, WorkingImage.DataSize);
    WorkingImage.ClearData;
    WorkingImage.Free;
  end;

  procedure StoreGraphBufAsGiBuffer(DestBuffer: TBufEC; SourceGraphBuf: TGraphBufGR; TopLeft: TPoint);
  begin
    WorkingImage := TgiGR.Create;
    WorkingImage.CreateFormat2FromGraphBuf(SourceGraphBuf, TopLeft);
    DestBuffer.Clear;
    DestBuffer.AddBytes(WorkingImage.Data, WorkingImage.DataSize);
    WorkingImage.ClearData;
    WorkingImage.Free;
  end;

  procedure LogWideScreenGiRescaleDone;
  begin
    if not Quiet then
      LogGameMessage(gllDebug, 'resources', 'Rescaled GI image ' + ResourceKey);
  end;
begin
  LayoutSize := GetNormalGameLayoutSize;
  LayoutWidth := LayoutSize.X;
  LayoutHeight := LayoutSize.Y;
  ExtraWidth := LayoutWidth - 1024;
  LayoutExtraHeight := LayoutHeight - 768;
  ExtraHeight := LayoutExtraHeight;
  if ExtraHeight < 0 then
    ExtraHeight := 0;
  Quiet := False;
  ContentKey := ResourceKey;
  ContentExtraHeight := LayoutExtraHeight;
  Separator := Pos('?content-height=', ContentKey);
  if (Separator > 0)
      and TryStrToInt(Copy(ContentKey, Separator + Length('?content-height='), MaxInt), ContentHeight)
      and (ContentHeight > 0) then
  begin
    // The same dialogue artwork can be cached for different content heights.
    // Its frame and controls must reserve exactly the same HUD space.
    ContentKey := Copy(ContentKey, 1, Separator - 1);
    ContentExtraHeight := ContentHeight - 768;
  end;
  DialogueExpansion := MeasureDialogueExpansion(ContentExtraHeight + 768);
  HudWidth := LayoutWidth;
  HudHeight := LayoutHeight;
  HudKey := 'Bm.PanelMain2.' + GiResourceSuffix + 'BG';
  HudPrefix := HudKey + '?mobile-hud=';
  if Pos(HudPrefix, ResourceKey) = 1 then
  begin
    // Keep the compact HUD independent of whichever screen is active when it loads.
    HudDimensions := Copy(ResourceKey, Length(HudPrefix) + 1, MaxInt);
    Separator := Pos(',', HudDimensions);
    if (Separator > 0)
        and TryStrToInt(Copy(HudDimensions, 1, Separator - 1), HudWidth)
        and TryStrToInt(Copy(HudDimensions, Separator + 1, MaxInt), HudHeight)
        and (HudWidth >= 1024)
        and (HudWidth <= LayoutWidth)
        and (HudHeight >= 480)
        and (HudHeight <= LayoutHeight) then
      HudKey := ResourceKey;
  end;
  // Auto-positioned HUD images need a new bottom origin even at 1024px wide.
  if ((HudWidth <> 1024) or (HudHeight <> 768)) and (ResourceKey = HudKey) then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(HudWidth, SourceGraph.Height);
    DestGraph
        .DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height), Classes.Rect(430, 0, 593, 0));
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, HudHeight - DestGraph.Height - 1));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if ((ExtraWidth > 0) or (ExtraHeight > 0)) and (ResourceKey = 'Bm.FormMain2.2AnimMain') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, Max(Cardinal(LayoutHeight), 768));
    Delta := (ExtraWidth div 2 div 3) * 3;
    if Cardinal(LayoutWidth) >= 1600 then
      Delta := Delta - 249;
    Remainder := ExtraHeight mod 3;
    if Remainder <> 0 then
      Remainder := 3 - Remainder;
    DestGraph.DrawNinePatch(
        0,
        0,
        Delta,
        0,
        SourceGraph,
        Classes.Rect(0, Remainder, 3, SourceGraph.Height),
        Classes.Rect(0, 0, 0, 765 - Remainder)
    );
    DestGraph.DrawNinePatch(
        Delta,
        0,
        0,
        0,
        SourceGraph,
        Classes.Rect(3, Remainder, SourceGraph.Width - 4, SourceGraph.Height),
        Classes.Rect(1005, 0, 0, 765 - Remainder)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormGov2.' + GiResourceSuffix + 'TWin') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    Delta := DialogueExpansion.Text;
    Remainder := DialogueExpansion.Choices;
    DestGraph.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta + Remainder);
    DestGraph.DrawNinePatch(
        0,
        0,
        DestGraph.Width,
        Delta + 530,
        SourceGraph,
        Classes.Rect(0, 0, SourceGraph.Width, 530),
        Classes.Rect(0, 380, 0, 147)
    );
    DestGraph.DrawNinePatch(
        0,
        Delta + 530,
        DestGraph.Width,
        Remainder + 90,
        SourceGraph,
        Classes.Rect(0, 530, SourceGraph.Width, SourceGraph.Height),
        Classes.Rect(0, 0, 0, 87)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormGov2.' + GiResourceSuffix + 'TWinB') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    Delta := DialogueExpansion.Choices;
    DestGraph.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta);
    DestGraph.DrawNinePatch(
        0,
        0,
        DestGraph.Width,
        DestGraph.Height,
        SourceGraph,
        Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height),
        Classes.Rect(0, 97, 0, 53)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ContentExtraHeight <> 0) and (ContentKey = 'Bm.FormInfo3.' + GiResourceSuffix + 'BG') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    Delta := 3;
    Delta := (EnsureRange(ContentExtraHeight, 449 - SourceGraph.Height, 432) div Delta) * Delta;
    DestGraph.AllocateRgbaTight(SourceGraph.Width, SourceGraph.Height + Delta);
    DestGraph.DrawNinePatch(
        0,
        0,
        DestGraph.Width,
        DestGraph.Height,
        SourceGraph,
        Classes.Rect(0, 0, SourceGraph.Width, SourceGraph.Height),
        Classes.Rect(0, 449, 0, 148)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormShop2.2bg') then
  begin
    Delta := MeasureShopExpansion(LayoutWidth).Width;
    if Delta <> 0 then
    begin
      SourceGraph := TGraphBufGR.Create(False);
      RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
      DestGraph := TGraphBufGR.Create(False);
      DestGraph.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height);
      DestGraph.DrawNinePatch(0, 0, Delta div 2 + 226, 34, SourceGraph, Classes.Rect(0, 0, 226, 34), Classes.Rect(225, 0, 0, 0));
      DestGraph.DrawNinePatch(Delta div 2 + 226, 0, 0, 34, SourceGraph, Classes.Rect(226, 0, 0, 34), Classes.Rect(326, 0, 213, 0));
      DestGraph.DrawNinePatch(0, 34, 0, 354, SourceGraph, Classes.Rect(0, 34, 0, 388), Classes.Rect(218, 0, 548, 0));
      DestGraph.DrawNinePatch(0, 388, Delta div 2 + 226, 0, SourceGraph, Classes.Rect(0, 388, 226, 0), Classes.Rect(225, 0, 0, 0));
      DestGraph.DrawNinePatch(Delta div 2 + 226, 388, 0, 0, SourceGraph, Classes.Rect(226, 388, 0, 0), Classes.Rect(326, 0, 213, 0));
      SourceGraph.Clear;
      SourceGraph.Free;
      StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
      DestGraph.Clear;
      DestGraph.Free;
      LogWideScreenGiRescaleDone;
    end;
  end
  else if (ExtraWidth > 0)
      and ((ResourceKey = 'Bm.FormShop2.2Fei')
          or (ResourceKey = 'Bm.FormShop2.2Gaal')
          or (ResourceKey = 'Bm.FormShop2.2Peleng')
          or (ResourceKey = 'Bm.FormShop2.2People')) then
  begin
    Delta := MeasureShopExpansion(LayoutWidth).Width;
    if Delta <> 0 then
    begin
      SourceGraph := TGraphBufGR.Create(False);
      RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
      DestGraph := TGraphBufGR.Create(False);
      DestGraph.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height);
      DestGraph.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(121, 0, 483, 0));
      SourceGraph.Clear;
      SourceGraph.Free;
      StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
      DestGraph.Clear;
      DestGraph.Free;
      LogWideScreenGiRescaleDone;
    end;
  end
  else if (ExtraHeight > 0)
      and ((ResourceKey = 'Bm.FormOptions2.' + GiResourceSuffix + 'Left')
          or (ResourceKey = 'Bm.FormOptions2.' + GiResourceSuffix + 'Right')) then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(SourceGraph.Width, LayoutExtraHeight + SourceGraph.Height);
    DestGraph
        .DrawNinePatch(0, 0, 37, DestGraph.Height, SourceGraph, Classes.Rect(0, 0, 37, SourceGraph.Height), Classes.Rect(0, 324, 0, 338));
    DestGraph.DrawNinePatch(
        37,
        0,
        193,
        DestGraph.Height,
        SourceGraph,
        Classes.Rect(37, 0, 230, SourceGraph.Height),
        Classes.Rect(0, 280, 0, 375)
    );
    DestGraph.DrawNinePatch(
        230,
        0,
        513,
        DestGraph.Height,
        SourceGraph,
        Classes.Rect(230, 0, 743, SourceGraph.Height),
        Classes.Rect(0, 325, 0, 337)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormGameSet2.' + GiResourceSuffix + 'Footer') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
    DestGraph.DrawNinePatch(0, 0, ExtraWidth div 2 + 342, 0, SourceGraph, Classes.Rect(0, 0, 342, 0), Classes.Rect(341, 0, 0, 0));
    DestGraph.CopyRect32(Classes.Point(ExtraWidth div 2 + 342, 0), SourceGraph, Classes.Rect(342, 0, 682, SourceGraph.Height));
    DestGraph.DrawNinePatch(
        ExtraWidth div 2 + 682,
        0,
        ExtraWidth div 2 + 342,
        0,
        SourceGraph,
        Classes.Rect(682, 0, 0, 0),
        Classes.Rect(0, 0, 341, 0)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ResourceKey = 'Bm.FormIntro2.PanelTop') or (ResourceKey = 'Bm.FormEnd2.PanelTop') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
    DestGraph.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(0, 0, 0, 0));
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsRawGiBuffer(SourceBuffer, DestGraph, 1);
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ExtraWidth > 0) and (ResourceKey = 'Bm.FormIntro2.PanelBottom') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
    DestGraph.DrawNinePatch(0, 0, ExtraWidth div 2 + 302, 0, SourceGraph, Classes.Rect(0, 0, 302, 0), Classes.Rect(301, 0, 0, 0));
    DestGraph.DrawNinePatch(ExtraWidth div 2 + 302, 0, 0, 0, SourceGraph, Classes.Rect(302, 0, 0, 0), Classes.Rect(420, 0, 301, 0));
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsRawGiBuffer(SourceBuffer, DestGraph, 1);
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if ResourceKey = 'Bm.FormEnd2.PanelBottom' then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, SourceGraph.Height);
    DestGraph.DrawNinePatch(0, 0, 0, 0, SourceGraph, Classes.Rect(0, 0, 0, 0), Classes.Rect(0, 0, 154, 0));
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsRawGiBuffer(SourceBuffer, DestGraph, 1);
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if ((ExtraWidth > 0) or (ExtraHeight > 0)) and (ResourceKey = 'Bm.FormPQuest2.2Panel') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    DestGraph.AllocateRgbaTight(LayoutWidth, LayoutHeight);
    Delta := 39 - ExtraWidth;
    if Delta < 0 then
      Delta := 0;
    DestGraph.DrawNinePatch(
        0,
        LayoutExtraHeight div 2 + 492,
        0,
        0,
        SourceGraph,
        Classes.Rect(Delta, 492, 0, 0),
        Classes.Rect(302 - Delta, 0, 760, 275)
    );
    DestGraph.DrawNinePatch(
        0,
        0,
        0,
        LayoutExtraHeight div 2 + 492,
        SourceGraph,
        Classes.Rect(Delta, 0, 0, 492),
        Classes.Rect(345 - Delta, 410, 717, 81)
    );
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if ((ExtraWidth > 0) or (ExtraHeight > 0))
      and (((FindTextOffsetW(ResourceKey, 'Bm.FormPQuest2.2S') = 0)
              and IsIntegerTextW(CopyWideStringUnchecked(ResourceKey, 18, Length(ResourceKey) - 17)))
          or ((FindTextOffsetW(ResourceKey, 'Bm.FormPQuest2.') = 0) and (FindTextOffsetW(ResourceKey, 'rescale') > 0))) then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    DestGraph := TGraphBufGR.Create(False);
    Delta := ExtraWidth - 39;
    if Delta < 0 then
      Delta := 0;
    DestGraph.AllocateRgbaTight(SourceGraph.Width + Delta, SourceGraph.Height + ExtraHeight);
    DestGraph.DrawNinePatch(0, 0, 0, ExtraHeight div 2 + 500, SourceGraph, Classes.Rect(0, 0, 0, 500), Classes.Rect(289, 385, 289, 114));
    DestGraph.DrawNinePatch(0, ExtraHeight div 2 + 500, 0, 0, SourceGraph, Classes.Rect(0, 500, 0, 0), Classes.Rect(289, 0, 289, 206));
    SourceGraph.Clear;
    SourceGraph.Free;
    StoreGraphBufAsGiBuffer(SourceBuffer, DestGraph, Classes.Point(0, 0));
    DestGraph.Clear;
    DestGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else if (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'WBbg')
      or (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'CBbg')
      or (ResourceKey = 'Bm.FormRuins.' + GiResourceSuffix + 'DestroyerBridgebg') then
  begin
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    SourceGraph.RescaleRgbaLinear(LayoutWidth, LayoutHeight, True, 1, 1);
    StoreGraphBufAsGiBuffer(SourceBuffer, SourceGraph, Classes.Point(0, 0));
    SourceGraph.Clear;
    SourceGraph.Free;
    LogWideScreenGiRescaleDone;
  end
  else
  begin
    VerticalAlign := 1;
    PreserveAlpha := FindTextOffsetW(ResourceKey, 'Alpha') > 0;
    repeat
      if (ResourceKey = 'Bm.FormAbout2.Bg')
          or (ResourceKey = 'Bm.FormGameSet2.2bg')
          or (ResourceKey = 'Bm.FormOptions2.2Bg')
          or (ResourceKey = 'Bm.FormScore2.2bg')
          or (FindTextOffsetW(ResourceKey, 'Bm.City.') = 0)
          or ((FindTextOffsetW(ResourceKey, 'Bm.Gov.') = 0)
              and ((FindTextOffsetW(ResourceKey, 'MalocBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'MalocPirateBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'PelengBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'PelengPirateBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'PeopleBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'PeoplePirateBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'FeiBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'FeiPirateBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'GaalBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'GaalPirateBG') > 0)
                  or (FindTextOffsetW(ResourceKey, 'PirateBG') > 0))) then
        Break;
      if FindTextOffsetW(ResourceKey, 'Bm.FormRuins.') = 0 then
      begin
        if FindTextOffsetW(ResourceKey, 'BKbg') > 0 then
        begin
          VerticalAlign := 2;
          Break;
        end
        else if (FindTextOffsetW(ResourceKey, 'MCbg') > 0)
            or (FindTextOffsetW(ResourceKey, 'PBbg') > 0)
            or (FindTextOffsetW(ResourceKey, 'RCbg') > 0)
            or (FindTextOffsetW(ResourceKey, 'SBbg') > 0)
            or (FindTextOffsetW(ResourceKey, 'WBbg2') > 0)
            or ((FindTextOffsetW(ResourceKey, 'bg') > 0) and (FindTextOffsetW(ResourceKey, 'table') <= 0)) then
          Break;
      end;
      if FindTextOffsetW(ResourceKey, 'Bm.PlanetBG') = 0 then
      begin
        if SourceBuffer.DataSize < SizeOf(TgiHeaderGR) then
          Exit;
        HeaderBytes := AllocEC(SizeOf(TgiHeaderGR));
        System.Move(Pointer(SourceBuffer.Data)^, Pointer(HeaderBytes)^, SizeOf(TgiHeaderGR));
        Header := HeaderBytes;
        ImageWidth := Header.Bounds.Right - Header.Bounds.Left;
        ImageHeight := Header.Bounds.Bottom - Header.Bounds.Top;
        FreeEC(HeaderBytes);
        if (ImageWidth > 1024) or (ImageHeight > 768) then
          Break;
      end;
      if FindTextOffsetW(ResourceKey, 'Bm.FormLoad2.Shutter') <> 0 then
        Exit;
      PreserveAlpha := True;
      Quiet := True;
    until True;
    SourceGraph := TGraphBufGR.Create(False);
    RenderGiBufferToGraphBuf(SourceBuffer, SourceGraph);
    Delta := SourceGraph.Width;
    Remainder := SourceGraph.Height;
    SourceGraph.RescaleRgbaLinear(LayoutWidth, LayoutHeight, True, 1, VerticalAlign);
    if (Delta <> SourceGraph.Width) or (Remainder <> SourceGraph.Height) then
    begin
      if PreserveAlpha then
        StoreGraphBufAsGiBuffer(SourceBuffer, SourceGraph, Classes.Point(0, 0))
      else
        StoreGraphBufAsRawGiBuffer(SourceBuffer, SourceGraph, 1);
    end;
    SourceGraph.Clear;
    SourceGraph.Free;
    LogWideScreenGiRescaleDone;
  end;
end;

end.
