unit ProtectorateItems;

{$I GameOptions.inc}

interface

{$IFDEF NATIVE_PROTECTORATE}
uses
  aGalaxy,
  aItem,
  aShip;

procedure RegisterProtectorateItems;
procedure ResetProtectorateItems;
procedure EnableProtectorateItemFilter;
procedure ApplyProtectorateOwner(Item: TEquipment; var Owner: WideString);
function ProtectorateAllowsModule(Item: TEquipment; ModuleIndex: Integer): Boolean;
function ProtectorateAllowsImprovement(Item: TEquipment): Boolean;
function ProtectorateBlocksDocking(Station, Ship: TShip): Boolean;
procedure AppendProtectorateBounty(Ship: TShip; var Name: WideString);
procedure PrepareProtectorateDrop(Ship: TShip; Item: TItem; Drop: PMovingDropItemEntry = nil);
function ProtectorateDropGraphic(Item: TItem; out Key: WideString): Boolean;
{$ENDIF}

implementation

{$IFDEF NATIVE_PROTECTORATE}
uses
  SysUtils,
  EC_Struct,
  EC_Expression,
  EC_Str,
  NativeScriptLibrary,
  aConst,
  aGalaxyStruct,
  aPlayer,
  Protectorate;

const
  MercenaryFaction = 'SubFactionPlayerMercsFixedStanding';
  DefaultAlivePercent = 150;

var
  BadgeEnabled, SeriesEnabled, ItemFilterEnabled, DropBoxEnabled: Boolean;
  BattleshipModule: Integer = -1;
  SeriesModules: array[1..7] of Integer = (-1, -1, -1, -1, -1, -1, -1);
  DeadLine, DeadOrAliveLine: WideString;
  AlivePercent: Integer = DefaultAlivePercent;

procedure ResetProtectorateItems;
begin
  BadgeEnabled := False;
  SeriesEnabled := False;
  ItemFilterEnabled := False;
  DropBoxEnabled := False;
  BattleshipModule := -1;
  FillChar(SeriesModules, SizeOf(SeriesModules), $FF);
  DeadLine := '';
  DeadOrAliveLine := '';
  AlivePercent := DefaultAlivePercent;
end;

procedure EnableProtectorateItemFilter;
begin
  ItemFilterEnabled := True;
end;

function IsSeriesModule(ModuleIndex: Integer): Boolean;
var
  I: Integer;
begin
  if ModuleIndex >= 0 then
    for I := Low(SeriesModules) to High(SeriesModules) do
      if SeriesModules[I] = ModuleIndex then
        Exit(True);
  Result := False;
end;

function IsProtectorateHull(Hull: THull): Boolean;
var
  Name: WideString;
begin
  if Hull.CustomFaction <> '' then
    Exit(False);
  if (BattleshipModule >= 0) and (Hull.SpecialModuleIndex = BattleshipModule + 1) then
    Exit(True);
  if (Hull.HullSeries < 0) or (Hull.HullSeries >= Length(HullSeriesDefinitions)) then
    Exit(False);
  Name := HullSeriesDefinitions[Hull.HullSeries].SystemName;
  Result := (Length(Name) = 12) and (Copy(Name, 1, 11) = 'ProtHull900') and (Name[12] >= '1') and (Name[12] <= '7');
end;

function HasSeriesModule(Item: TEquipment): Boolean;
begin
  Result := (Item.ItemType in [t_FuelTanks..t_CustomWeapon]) and (Item.SpecialModuleIndex > 0)
      and IsSeriesModule(Item.SpecialModuleIndex - 1);
end;

procedure ApplyProtectorateOwner(Item: TEquipment; var Owner: WideString);
begin
  // Only override the displayed emblem. Item ownership and stats must stay intact.
  if BadgeEnabled and (Item.CustomFaction = '')
      and (((Item is THull) and IsProtectorateHull(THull(Item))) or HasSeriesModule(Item)) then
    Owner := MercenaryFaction;
end;

function ProtectorateAllowsModule(Item: TEquipment; ModuleIndex: Integer): Boolean;
begin
  Result := True;
  if not SeriesEnabled or (Item.ItemType = t_Hull) or (ModuleIndex < 0) or (ModuleIndex > High(Word)) then
    Exit;
  if (Item.CustomFaction <> MercenaryFaction) and not HasSeriesModule(Item) then
    Exit;
  // Module ids in script/config are zero-based, equipped ids are one-based.
  Result := (Item.MicroModuleIndex = ModuleIndex + 1) or (Item.SpecialModuleIndex = ModuleIndex + 1)
      or IsSeriesModule(ModuleIndex)
      or (Pos('<' + MercenaryFaction + '>', MicroModuleTemplates[ModuleIndex].AllowedCustomHullFactions) > 0);
end;

function ProtectorateAllowsImprovement(Item: TEquipment): Boolean;
begin
  Result := not ItemFilterEnabled or ((Item.CustomFaction <> MercenaryFaction)
      and not ((Item is THull) and IsProtectorateHull(THull(Item))) and not HasSeriesModule(Item));
end;

function ProtectorateBlocksDocking(Station, Ship: TShip): Boolean;
begin
  Result := ItemFilterEnabled and (Station.TypeId = rstDominion) and (Ship <> nil)
      and (Ship = GetPlayer) and (ProtectorateMode <> 0);
end;

procedure AppendProtectorateBounty(Ship: TShip; var Name: WideString);
var
  I: Integer;
  Info: PCustomShipInfo;
  Line: WideString;
  Alive: Cardinal;
begin
  if (DeadLine = '') or (Name = '') or (Ship.CustomShipInfos = nil) or (Ship.CustomShipInfos.Count > 512) then
    Exit;
  for I := 0 to Ship.CustomShipInfos.Count - 1 do
  begin
    Info := Ship.CustomShipInfos[I];
    if (Info = nil) or Info.DeleteQueued or (Info.TypeName <> 'ShuMercs_HeadBountyInfo') then
      Continue;
    if Info.Data[1] <= 0 then
      Exit;
    if (Info.TextData2 = 'DeadOrAlive') and (DeadOrAliveLine <> '') then
      Line := DeadOrAliveLine
    else
      Line := DeadLine;
    Alive := Cardinal((Int64(Info.Data[1]) * AlivePercent + 50) div 100);
    Line := ReplaceAllWideString(Line, '<BountyAlive>', UIntToStr(Alive));
    Line := ReplaceAllWideString(Line, '<Bounty>', IntToStr(Info.Data[1]));
    Name := Copy(Name + #13#10 + Line, 1, 1023);
    Exit;
  end;
end;

// The DLL persists the container variant in the fractional bytes of the
// coordinates. Keep the same representation for existing saves and moving drops.
procedure DropMarker(Item: TItem; out X, Y: Byte);
var
  Value: Cardinal;
begin
  Value := Cardinal(Item.Id * Cardinal($9E3779B1));
  X := Byte(Value shr 16);
  Y := Byte(Value shr 24);
  if X = 0 then
    X := $5A;
  if Y = 0 then
    Y := $A5;
end;

function InDropRange(const Position: TPointF): Boolean;
begin
  Result := (Abs(Position.X) < 8191) and (Abs(Position.Y) < 8191);
end;

function IsDropSource(Ship: TShip): Boolean;
var
  Key: WideString;
begin
  if (Ship = nil) or (ProtectorateMode = 0) then
    Exit(False);
  if (Ship = GetPlayer) or ProtectorateOwnsShip(Ship) then
    Exit(True);
  Key := Ship.TypeNameOverrideKey;
  Result := ((Ship.TypeId = stRanger) and (Key = 'ProtOperative'))
      or ((Ship.TypeId = stTransport) and (Ship.ScriptShip <> nil)
          and ((Key = 'ProtFleetE') or (Key = 'ProtFleetL') or (Key = 'ProtFleetT')));
end;

procedure PrepareProtectorateDrop(Ship: TShip; Item: TItem; Drop: PMovingDropItemEntry);
var
  X, Y: Byte;

  procedure Stamp(var Position: TPointF);
  begin
    Position.X := ((Integer(Trunc(Position.X * 256)) and not $FF) or X) / 256;
    Position.Y := ((Integer(Trunc(Position.Y * 256)) and not $FF) or Y) / 256;
  end;

begin
  if not DropBoxEnabled then
    Exit;
  Item.ReleaseGraphObject;
  if not IsDropSource(Ship) or not InDropRange(Item.Position) or ((Drop <> nil) and not InDropRange(Drop.Destination)) then
    Exit;
  DropMarker(Item, X, Y);
  Stamp(Item.Position);
  if Drop <> nil then
    Stamp(Drop.Destination);
end;

function ProtectorateDropGraphic(Item: TItem; out Key: WideString): Boolean;
var
  X, Y: Byte;
begin
  Result := False;
  if not DropBoxEnabled or not InDropRange(Item.Position) then
    Exit;
  DropMarker(Item, X, Y);
  if (Byte(Trunc(Item.Position.X * 256)) <> X) or (Byte(Trunc(Item.Position.Y * 256)) <> Y) then
    Exit;
  if Item.Weight < 30 then
    Key := 'Protectorate0'
  else if Item.Weight < 60 then
    Key := 'Protectorate1'
  else if Item.Weight < 100 then
    Key := 'Protectorate2'
  else
    Key := 'Protectorate3';
  Result := True;
end;

procedure SF_ProtDropBoxOn(av: array of TVarEC; Code: TCodeEC);
begin
  DropBoxEnabled := True;
  av[0].SetInt(63); // Four fixed drops, moving drops, and container rendering.
end;

procedure SF_ProtOwnBadge(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].GetInt >= 0 then
    BattleshipModule := av[1].GetInt;
  BadgeEnabled := True;
  av[0].SetInt(1);
end;

procedure SF_ProtSeriesSet(av: array of TVarEC; Code: TCodeEC);
var
  Slot: Integer;
begin
  Slot := av[1].GetInt;
  if Slot = 0 then
    FillChar(SeriesModules, SizeOf(SeriesModules), $FF)
  else if (Slot >= Low(SeriesModules)) and (Slot <= High(SeriesModules)) then
  begin
    SeriesModules[Slot] := av[2].GetInt;
    if SeriesModules[Slot] < 0 then
      SeriesModules[Slot] := -1;
  end;
  BadgeEnabled := True;
  SeriesEnabled := True;
  EnableProtectorateItemFilter;
  av[0].SetInt(3); // Both equipment and weapon compatibility checks are active.
end;

procedure SF_ProtBountyLine(av: array of TVarEC; Code: TCodeEC);
  function Template(const Text: WideString): WideString;
  var
    I: Integer;
  begin
    Result := Copy(Text, 1, 255);
    I := Pos(#0, Result);
    if I > 0 then
      SetLength(Result, I - 1);
  end;

begin
  DeadLine := Template(av[1].GetString);
  DeadOrAliveLine := Template(av[2].GetString);
  if (av[3].GetInt >= 1) and (av[3].GetInt <= 1000) then
    AlivePercent := av[3].GetInt;
  av[0].SetInt(15); // Scene, hangar and both star map name labels.
end;

procedure RegisterProtectorateItems;
begin
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtDropBoxOn', @SF_ProtDropBoxOn);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOwnBadge,int', @SF_ProtOwnBadge);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtSeriesSet,int,int', @SF_ProtSeriesSet);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtBountyLine,str,str,int', @SF_ProtBountyLine);
end;
{$ENDIF}
end.
