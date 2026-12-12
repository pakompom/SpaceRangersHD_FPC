unit GI_ShipLayout;

{$I GameOptions.inc}

interface

uses
  Types,
  GI_MessageLoop;

// Called once after each fresh ship control tree has been loaded. This prepares
// replacement artwork and reparents controls; it is not a repeatable relayout.
procedure PrepareMobileShipInventory(Screen: TMessageLoopGI; StorageCount, HoldColumns, HoldRows: Integer);
procedure PlaceMobileShipInventory(Screen: TMessageLoopGI; const Bounds: TRect; ShowStorage, ShowDestroyer: Boolean);

implementation

uses
  Classes,
  Math,
  SysUtils,
  GameWindow,
  GlobalsV,
  GI_Main,
  GI_Image,
  GI_GraphButton,
  GI_Label,
  GI_Panel,
  GI_Artwork,
  GR_GraphBuf;

type
  // Scaling an icon subtree normally also scales its absolute origin. Anchor
  // these icons to the grid each time their sliding parent moves instead.
  TScaledContentsPanelGI = class(TPanelGI)
    ContentScale: Single;
    function GetChildAbsolutePosition(LocalPosition: TPoint; ModeW: Boolean): TPoint; override;
  end;

function TScaledContentsPanelGI.GetChildAbsolutePosition(LocalPosition: TPoint; ModeW: Boolean): TPoint;
begin
  Result := ScaledChildPosition(AbsolutePosition, LocalPosition, ContentScale);
end;

procedure PlaceMobileShipInventory(Screen: TMessageLoopGI; const Bounds: TRect; ShowStorage, ShowDestroyer: Boolean);
const
  Gap = 12;
var
  Service, Storage, Body, Bridge: TObjectGI;
  BodyPosition, ServiceSize, StorageSize: TPoint;
  Width, Height, BodyWidth, Left, Top, SideHeight, SideTop, SideWidth, DrawerWidth, Inset, RowWidth: Integer;
  ScaleBody, ScaleService, ScaleStorage, MaxService, MaxStorage, RowFit, StackFit, Fit: Single;

  function RowTop(X, PanelHeight: Integer): Integer;
  begin
    if X >= Bounds.Left + Inset then
      Result := Bounds.Top + Gap + (Height - PanelHeight) div 2
    else
      Result := SideTop + (SideHeight - PanelHeight) div 2;
  end;

begin
  Service := Screen.GetByName('SC_Panel');
  Storage := Screen.GetByName('MobileStorage');
  Service.SetActive(ShowStorage);
  Storage.SetActive(ShowStorage);
  Body := Screen.GetByName('UsePanel').Parent;
  BodyPosition := Body.LocalPosition;
  // Keep the slide-out Use action clear of storage. Only the destroyer
  // needs the extra panel beyond the pilot and cargo artwork on the right.
  BodyWidth := Body.ClientSize.X;
  if not ShowDestroyer then
    Dec(BodyWidth, Screen.GetByName('PanelDestr').ClientSize.X);
  Width := Bounds.Right - Bounds.Left - 2 * Gap;
  Height := Bounds.Bottom - Bounds.Top - 2 * Gap;
  Inset := EnsureRange(MobileControlsInset, Gap, Height div 2);
  ScaleBody := Min(GetGameMobileUiScale, Height / Body.ClientSize.Y);
  if ShowStorage then
  begin
    // Leave room for Android's Controls button above the left column.
    SideTop := Bounds.Top + Inset;
    SideHeight := Bounds.Bottom - Gap - SideTop;
    MaxService := Min(GetGameMobileUiScale(0.9), Height / Service.ClientSize.Y);
    MaxStorage := Min(GetGameMobileUiScale(1.15), Height / Storage.ClientSize.Y);
    ScaleService := Min(MaxService, SideHeight / Service.ClientSize.Y);
    ScaleStorage := Min(MaxStorage, SideHeight / Storage.ClientSize.Y);
    // Use a single column when the extra height lets all three panels
    // stay larger than they would in a row.
    RowFit :=
        Min(1, (Width - 2 * Gap) / (Service.ClientSize.X * ScaleService + Storage.ClientSize.X * ScaleStorage + BodyWidth * ScaleBody));
    StackFit :=
        Min(1, (Width - Gap) / (Max(Service.ClientSize.X * ScaleService, Storage.ClientSize.X * ScaleStorage) + BodyWidth * ScaleBody));
    StackFit := Min(StackFit, (SideHeight - Gap) / (Service.ClientSize.Y * ScaleService + Storage.ClientSize.Y * ScaleStorage));
    Fit := Max(RowFit, StackFit);
    ScaleService := ScaleService * Fit;
    ScaleStorage := ScaleStorage * Fit;
    // On wide screens storage clears the toggle even at the left margin.
    // Grow the service panel too if the entire row fits beside the toggle.
    if (RowFit = 1) and (Round(Service.ClientSize.X * ScaleService) + 2 * Gap >= Inset) then
    begin
      RowWidth := Width - 2 * Gap - Ceil(BodyWidth * ScaleBody);
      ScaleStorage := Min(MaxStorage, (RowWidth - Round(Service.ClientSize.X * ScaleService)) / Storage.ClientSize.X);
      if RowWidth - 2 * (Inset - Gap) >= Round(Storage.ClientSize.X * ScaleStorage) + Round(Service.ClientSize.X * MaxService) then
        ScaleService := MaxService;
    end;
    ServiceSize := Point(Round(Service.ClientSize.X * ScaleService), Round(Service.ClientSize.Y * ScaleService));
    StorageSize := Point(Round(Storage.ClientSize.X * ScaleStorage), Round(Storage.ClientSize.Y * ScaleStorage));
    if StackFit > RowFit then
      SideWidth := Max(ServiceSize.X, StorageSize.X)
    else
      SideWidth := ServiceSize.X + Gap + StorageSize.X;
    ScaleBody := Min(ScaleBody, (Width - SideWidth - Gap) / BodyWidth);
    Left := Bounds.Left + Gap + (Width - SideWidth - Gap - Round(BodyWidth * ScaleBody)) div 2;
    if StackFit > RowFit then
    begin
      Top := SideTop + (SideHeight - ServiceSize.Y - Gap - StorageSize.Y) div 2;
      PlaceControlAtScreen(Service, Point(Left + (SideWidth - ServiceSize.X) div 2, Top), ScaleService);
      Inc(Top, ServiceSize.Y + Gap);
      PlaceControlAtScreen(Storage, Point(Left + (SideWidth - StorageSize.X) div 2, Top), ScaleStorage);
    end
    else
    begin
      PlaceControlAtScreen(Service, Point(Left, RowTop(Left, ServiceSize.Y)), ScaleService);
      PlaceControlAtScreen(Storage, Point(Left + ServiceSize.X + Gap, RowTop(Left + ServiceSize.X + Gap, StorageSize.Y)), ScaleStorage);
    end;
    Inc(Left, SideWidth + Gap);
  end
  else
  begin
    // Center the ship in flight. Only the drawer can safely extend under
    // the Controls button since it opens halfway down the screen.
    DrawerWidth := Screen.GetByName('PanelRight').Parent.LocalPosition.X;
    ScaleBody := Min(ScaleBody, Min(Width / BodyWidth, (Width + Gap - Inset) / (BodyWidth - DrawerWidth)));
    Left := Max(Gap, Inset - Round(DrawerWidth * ScaleBody));
    Left := Bounds.Left + Max(Left, Gap + (Width - Round((BodyWidth + DrawerWidth) * ScaleBody)) div 2);
  end;
  Top := Bounds.Top + Gap + (Height - Round(Body.ClientSize.Y * ScaleBody)) div 2;
  PlaceControlAtScreen(Body, Point(Left, Top), ScaleBody);
  // The capital-ship bridge button is a sibling of the equipment panel.
  Bridge := Screen.GetByName('CustomBridgeInto');
  Bridge.DisplayScale := Body.DisplayScale;
  Bridge.SetPosition(
      Point(Bridge.LocalPosition.X - BodyPosition.X + Body.LocalPosition.X, Bridge.LocalPosition.Y - BodyPosition.Y + Body.LocalPosition.Y)
  );
end;

procedure PrepareMobileShipInventory(Screen: TMessageLoopGI; StorageCount, HoldColumns, HoldRows: Integer);
var
  Service, Storage, StorageClip, Grid, Child, Next: TObjectGI;
  StorageImage, HoldImage: TImageGI;
  Source: TGraphBufGR;
  CellScale: Single;
  Height, RemovedHeight, I, X, Y, CellWidth, CellHeight: Integer;
  GridPosition, GridSize, OriginalGridSize: TPoint;
  ScaledGrid: TScaledContentsPanelGI;
  Cell: TRect;

  // The wrapper keeps a larger button anchored while its original sliding
  // parent moves. Its normal/pressed images and callbacks stay on the button.
  procedure EnlargeButton(const Name: WideString; Factor: Single; KeepBottom: Boolean = False);
  var
    Button: TGraphButtonGI;
    Wrapper: TScaledContentsPanelGI;
    Position, Size: TPoint;
  begin
    Button := Screen.GetByName(Name) as TGraphButtonGI;
    Position := Button.LocalPosition;
    Size := Button.ClientSize;
    if KeepBottom then
      Dec(Position.Y, Round(Size.Y * (Factor - 1) / 2));
    Wrapper := TScaledContentsPanelGI.Create(Button.Parent);
    Wrapper.ContentScale := Factor;
    Wrapper.SetName(Name + 'TouchFrame');
    Wrapper.SetPosition(Point(Position.X - Round(Size.X * (Factor - 1) / 2), Position.Y - Round(Size.Y * (Factor - 1) / 2)));
    Wrapper.SetSize(Point(Ceil(Size.X * Factor), Ceil(Size.Y * Factor)));
    Wrapper.SetDepth(Button.Depth);
    Button.Reparent(Wrapper);
    Button.DisplayScale := Factor;
    Button.SetPosition(Point(0, 0));
    Button.HitKind := gbhRect;
  end;

  procedure PrepareCargoActions;
  const
    Names: array[0..4] of WideString = ('LoadRocketsInHold', 'SellAllFromHold', 'SortTypeRH', 'SortSizeRH', 'SortMoneyRH');
  var
    Actions: TScaledContentsPanelGI;
    Button: TGraphButtonGI;
    Index, ColumnWidth, RowHeight, ActionTop, ActionBottom: Integer;
    Scale: Single;
  begin
    // Keep the enlarged cells at their previous size. Their two removed rows
    // become a separate action bay, rather than a row of tiny desktop buttons.
    ActionTop := GridPosition.Y + GridSize.Y + 7;
    ActionBottom := Screen.GetByName('FromRH').LocalPosition.Y - 13;
    ColumnWidth := OriginalGridSize.X div 2;
    RowHeight := (ActionBottom - ActionTop) div 3;
    Button := Screen.GetByName(Names[0]) as TGraphButtonGI;
    Scale := Min((ColumnWidth - 8) / Button.ClientSize.X, (RowHeight - 5) / Button.ClientSize.Y);
    Actions := TScaledContentsPanelGI.Create(Grid.Parent);
    Actions.SetName('MobileHoldActions');
    Actions.ContentScale := Scale;
    Actions.SetPosition(Point(GridPosition.X, ActionTop));
    Actions.SetSize(Point(OriginalGridSize.X, ActionBottom - ActionTop));
    Actions.SetDepth(Button.Depth);
    for Index := 0 to High(Names) do
    begin
      Button := Screen.GetByName(Names[Index]) as TGraphButtonGI;
      Button.Reparent(Actions);
      Button.DisplayScale := Scale;
      Button.SetPosition(
          Point(
              Round(((Index mod 2) * ColumnWidth + (ColumnWidth - Button.ClientSize.X * Scale) / 2) / Scale),
              Round(((Index div 2) * RowHeight + (RowHeight - Button.ClientSize.Y * Scale) / 2) / Scale)
          )
      );
      Button.HitKind := gbhRect;
    end;
    EnlargeButton('UpRH', 1.5);
    EnlargeButton('DownRH', 1.5);
    // Separate the arrows as they grow; their original centers are only 24 px apart.
    with Screen.GetByName('UpRH').Parent do
      SetPosition(Point(LocalPosition.X, LocalPosition.Y - 8));
    with Screen.GetByName('DownRH').Parent do
      SetPosition(Point(LocalPosition.X, LocalPosition.Y + 8));
    EnlargeButton('FromRH', 1.2, True);
    EnlargeButton('ExitRH', 1.2, True);
  end;

  procedure PrepareImage(Image: TImageGI);
  var
    Path: WideString;
  begin
    Path := Image.GetImagePath;
    Delete(Path, 1, Pos(',', Path));
    LoadOriginalGiArtwork(Path, Source);
    Image.SetImagePath('GraphBuf');
    Image.AutoUpdateFlags := 0;
    Image.GraphBufControl.SourceHasPerPixelAlpha := True;
    Image.SetImageKindX(ikxLeft);
    Image.SetImageKindY(ikyTop);
  end;

begin
  if not GameMobileUiEnabled then
    Exit;
  Service := Screen.GetByName('SC_Panel');
  Storage := Screen.GetByName('SC_Storage_Panel');
  StorageClip := Storage.Parent;
  // Let the service and storage panels move independently.
  StorageClip.Reparent(Service.Parent);
  StorageClip.SetDepth(Service.Depth);
  StorageClip.SetName('MobileStorage');
  RemovedHeight := (7 - StorageCount div 3) * 43;
  StorageImage := Storage.FirstChild as TImageGI;
  Source := TGraphBufGR.Create(False);
  try
    PrepareImage(StorageImage);
    // The last 29 source rows are the cable behind the original stacked drawer.
    Height := 399 - RemovedHeight;
    StorageImage.GraphBufControl.GraphBuf.AllocateRgbaTight(Source.Width, Height);
    StorageImage.GraphBufControl.GraphBuf.CopyRect32(Point(0, 0), Source, Rect(0, 0, Source.Width, 361 - RemovedHeight));
    StorageImage.GraphBufControl.GraphBuf.CopyRect32(Point(0, 361 - RemovedHeight), Source, Rect(0, 361, Source.Width, 399));
    StorageImage.SetSize(Point(Source.Width, Height));
    Storage.SetSize(Point(Source.Width, Height));
    Storage.SetPosition(Point(0, 0));
    StorageClip.SetSize(Storage.ClientSize);
    Child := Storage.FirstChild;
    while Child <> nil do
    begin
      if (Child <> StorageImage) and (Child.LocalPosition.Y >= 340) then
        Child.SetPosition(Point(Child.LocalPosition.X, Child.LocalPosition.Y - RemovedHeight));
      Child := Child.NextSibling;
    end;
    // The grid remains visible; mobile no longer needs the sliding drawer tab.
    Screen.GetByName('SC_Up').SetActive(False);
    Screen.GetByName('SC_Down').SetActive(False);
    Service.SetSize(Point(Service.ClientSize.X, 318));
    Child := Service.FirstChild;
    while Child <> nil do
    begin
      Next := Child.NextSibling;
      if (Child is TLabelGI) and (Child.ClientSize.X > Service.ClientSize.X) then
      begin
        if Child.LocalPosition.Y > 250 then
        begin
          Child.Reparent(Storage);
          Child.SetPosition(Point(0, Storage.ClientSize.Y - 31));
          Child.SetSize(Point(Storage.ClientSize.X, 20));
          Child.SetDepth(StorageImage.Depth - 1);
          TLabelGI(Child).SetTextAlignY(tayCenter);
          TLabelGI(Child).SetFontName(SmoothBigFontName);
        end
        else
        begin
          Child.SetPosition(Point(0, Child.LocalPosition.Y));
          Child.SetSize(Point(Service.ClientSize.X, Child.ClientSize.Y));
        end;
      end;
      Child := Next;
    end;

    Grid := Screen.GetByName('PanelItemRH');
    GridPosition := Grid.LocalPosition;
    OriginalGridSize := Grid.ClientSize;
    GridSize := Point(OriginalGridSize.X, OriginalGridSize.Y * HoldRows div 7);
    Grid.SetSize(GridSize);
    HoldImage := Screen.GetByName('RHOpen') as TImageGI;
    PrepareImage(HoldImage);
    HoldImage.GraphBufControl.GraphBuf.AllocateRgbaTight(Source.Width, Source.Height);
    HoldImage.GraphBufControl.GraphBuf.CopyRect32(Point(0, 0), Source, Rect(0, 0, Source.Width, Source.Height));
    // Clear the former lower cells and tiny action strip with the same inset
    // background. The frame, heading and bottom navigation retain their skin.
    HoldImage.GraphBufControl.GraphBuf.DrawNinePatch(
        GridPosition.X,
        GridPosition.Y + GridSize.Y,
        OriginalGridSize.X,
        OriginalGridSize.Y - GridSize.Y + 28,
        Source,
        Rect(GridPosition.X, GridPosition.Y, GridPosition.X + 42, GridPosition.Y + 42),
        Rect(20, 20, 20, 20)
    );
    // Rebuild only the cell area; keep the original frame, heading and footer.
    // Each cell uses the old bevels, with larger flat interiors.
    for Y := 0 to HoldRows - 1 do
      for X := 0 to HoldColumns - 1 do
      begin
        Cell :=
            Rect(
                GridPosition.X + X * GridSize.X div HoldColumns,
                GridPosition.Y + Y * GridSize.Y div HoldRows,
                GridPosition.X + (X + 1) * GridSize.X div HoldColumns,
                GridPosition.Y + (Y + 1) * GridSize.Y div HoldRows
            );
        HoldImage.GraphBufControl.GraphBuf.DrawNinePatch(
            Cell.Left,
            Cell.Top,
            Cell.Right - Cell.Left,
            Cell.Bottom - Cell.Top,
            Source,
            Rect(GridPosition.X, GridPosition.Y, GridPosition.X + 42, GridPosition.Y + 42),
            Rect(20, 20, 20, 20)
        );
      end;
    CellScale := Min(GridSize.X / HoldColumns, GridSize.Y / HoldRows) / 42;
    ScaledGrid := TScaledContentsPanelGI.Create(Grid.Parent);
    ScaledGrid.ContentScale := CellScale;
    ScaledGrid.SetName(Grid.ControlName);
    ScaledGrid.SetDepth(Grid.Depth);
    ScaledGrid.SetPosition(GridPosition);
    ScaledGrid.SetSize(GridSize);
    while Grid.FirstChild <> nil do
      Grid.FirstChild.Reparent(ScaledGrid);
    Grid.Parent.FreeOwnedChild(Grid);
    Grid := ScaledGrid;
    for I := 0 to HoldColumns * HoldRows - 1 do
    begin
      X := I mod HoldColumns;
      Y := I div HoldColumns;
      CellWidth := Round(GridSize.X / HoldColumns / CellScale);
      CellHeight := Round(GridSize.Y / HoldRows / CellScale);
      Child := Screen.GetByName('RHItem' + IntToStr(I));
      Child.DisplayScale := CellScale;
      Child.SetPosition(Point(Round(X * GridSize.X / HoldColumns / CellScale), Round(Y * GridSize.Y / HoldRows / CellScale)));
      Child.SetSize(Point(CellWidth - 2, CellHeight - 2));
    end;
    PrepareCargoActions;
    EnlargeButton('S_Left', 1.6);
    EnlargeButton('S_Right', 1.6);
    EnlargeButton('ToRH', 1.2, True);
    EnlargeButton('Exit', 1.2, True);
    EnlargeButton('Storage_Up', 1.6);
    EnlargeButton('Storage_Down', 1.6);
    Screen.RootUiObject.UpdateAbsolutePosition;
    Screen.RootUiObject.UpdateSubtreeHitBounds;
  finally
    Source.Free;
  end;
end;

end.
