unit ProtectorateRanks;

{$I GameOptions.inc}

// ShuMercsHQ_Ranks.dll. The script repopulates rank and faction state on load.
// Use the game's own relation and control calculations for every fallback.
interface

{$IFDEF NATIVE_PROTECTORATE_RANKS}
uses
  aGalaxyStruct,
  aGalaxy,
  aPlanet,
  aShip;

procedure RegisterProtectorateRanks;
procedure ResetProtectorateRanks;

function ProtRanksSet(ShipId, Rank: Integer): Integer;
function ProtRanksClear: Integer;
function ProtectorateRankText(Ship: TShip; const Suffix: WideString; out Text: WideString; Next: Boolean = False): Boolean;
function ProtectorateHead(Ship: TShip): Boolean;
function ProtectorateRankImage(Ship: TShip; const Original: WideString; Small: Boolean = False): WideString;
function ProtectorateEmblem(Ship: TShip): Boolean;
function ProtectorateShipRelation(First, Second: TShip; out Value: TPercent): Boolean;
function ProtectoratePlanetRelation(Planet: TPlanet; Ship: TShip; out Value: TPercent): Boolean;
function ProtectorateWarStar(Star: TStar): Boolean;
function ProtectorateTargetable(Player, Target: TShip): Boolean;
function ProtectorateKillCredit(Ship: TShip): Boolean;

type
  TProtectoratePresence = record
    Player, Headquarters: TShip;
    War, Territory, Query: Boolean;
  end;

function ProtectoratePresence(Star: TStar; Query: Boolean): TProtectoratePresence;
function PresenceStanding(const Presence: TProtectoratePresence; Ship: TShip): TShipStanding;
{$ENDIF}

implementation

{$IFDEF NATIVE_PROTECTORATE_RANKS}
uses
  Classes,
  SysUtils,
  Math,
  EC_Expression,
  NativeScriptLibrary,
  GameObjectRegistry,
  aConst,
  aScript,
  aPlayer,
  aTranclucator,
  Globals,
  GI_MessageLoop,
  GI_Label,
  GI_StatusBar;

const
  LibraryName = 'ShuMercsHQ_Ranks';
  Faction = 'Protectorate';
  SubFaction = 'SubFactionProtectorate';
  RankKeys: array[0..8] of WideString = (
      'Trainee', 'Contractor', 'Specialist', 'Inspector', 'Commissar', 'Curator', 'Advisor', 'Commander', 'Head'
  );

type
  TShipReference = record
    Ship: TShip;
    Id: Cardinal;
  end;

var
  Ranks: array[0..511] of record
    ShipId: Cardinal;
    Rank: Byte;
  end;
  RankCount: Integer;
  RanksEnabled, BarEnabled, FactionEnabled: Boolean;
  Emblem, Headquarters, Guest: TShipReference;
  WarGalaxy: TGalaxy;
  WarTurn: Integer;
  WarTick: QWord;
  War: Boolean;

function ShowWarBar(Percent: Integer; Show: Boolean): Integer; forward;

procedure ResetProtectorateRanks;
begin
  if BarEnabled then
    ShowWarBar(0, False);
  RankCount := 0;
  RanksEnabled := False;
  BarEnabled := False;
  FactionEnabled := False;
  Emblem := Default(TShipReference);
  Headquarters := Default(TShipReference);
  Guest := Default(TShipReference);
  WarGalaxy := nil;
  War := False;
end;

function ShipReference(Address: PtrUInt): TShipReference;
begin
  Result := Default(TShipReference);
  if IsLiveGameObject(Pointer(Address)) and (TObject(Address) is TShip) then
  begin
    Result.Ship := TShip(Address);
    Result.Id := Result.Ship.Id;
  end;
end;

function Matches(const Ref: TShipReference; Ship: TShip): Boolean; inline;
begin
  Result := (Ship <> nil) and (Ship = Ref.Ship) and (Ship.Id = Ref.Id);
end;

function LiveHeadquarters: TShip;
begin
  Result := Headquarters.Ship;
  if not IsLiveGameObject(Result) or not (Result is TShip) or not Matches(Headquarters, Result) then
    Result := nil;
end;

function RankIndex(Id: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to RankCount - 1 do
    if Ranks[I].ShipId = Id then
      Exit(I);
  Result := -1;
end;

function ProtRanksSet(ShipId, Rank: Integer): Integer;
var
  Index: Integer;
begin
  Index := RankIndex(ShipId);
  if Index < 0 then
  begin
    if RankCount = Length(Ranks) then
      Exit(0);
    Index := RankCount;
    Inc(RankCount);
    Ranks[Index].ShipId := ShipId;
  end;
  Ranks[Index].Rank := EnsureRange(Rank, Low(RankKeys), High(RankKeys));
  Result := 1;
end;

function ProtRanksClear: Integer;
begin
  RankCount := 0;
  Result := 1;
end;

function DisplayRank(Ship: TShip): Integer;
var
  Index: Integer;
begin
  if RanksEnabled and (Ship <> nil) then
  begin
    Index := RankIndex(Ship.Id);
    if Index >= 0 then
      Exit(Ranks[Index].Rank);
  end;
  Result := -1;
end;

function ProtectorateRankText(Ship: TShip; const Suffix: WideString; out Text: WideString; Next: Boolean): Boolean;
var
  Rank: Integer;
  Key: WideString;
begin
  Rank := DisplayRank(Ship);
  Result := Rank >= 0;
  if not Result then
    Exit;
  if Next then
    Rank := Min(7, Rank + 1);
  Key := 'RankProtectorate.' + RankKeys[Rank] + Suffix;
  if Suffix = '.Text' then
    Text := LocalizedColorText(Key)
  else
    Text := LocalizedText(Key);
end;

function ProtectorateHead(Ship: TShip): Boolean;
begin
  Result := DisplayRank(Ship) = 8;
end;

function ProtectorateRankImage(Ship: TShip; const Original: WideString; Small: Boolean): WideString;
var
  Rank: Integer;
begin
  Rank := DisplayRank(Ship);
  if Rank < 0 then
    Result := Original
  else if Small then
    Result := 'GI,Bm.FormShip2.2PtRank' + IntToStr(Rank + 1)
  else
    Result := 'GI,Bm.FormRating2.2PtRank' + IntToStr(Rank + 1);
end;

function ProtectorateEmblem(Ship: TShip): Boolean;
begin
  Result := Matches(Emblem, Ship);
end;

function FactionTag(Ship: TShip): WideString; inline;
begin
  if (Ship <> nil) and (Ship.ScriptShip <> nil) then
    Result := TScriptShip(Ship.ScriptShip).StateText
  else
    Result := '';
end;

function IsProtectorate(const Tag: WideString): Boolean; inline;
begin
  Result := (Tag = Faction) or (Copy(Tag, 1, Length(SubFaction)) = SubFaction);
end;

function Independent(Ship: TShip): Boolean; inline;
begin
  Result := (Ship <> nil) and (Ship.CurrentStanding = ssCustom) and (FactionTag(Ship) = Faction);
end;

function InWar: Boolean;
var
  I, J: Integer;
  Star: TStar;
  Now: QWord;
begin
  if not FactionEnabled or (Galaxy = nil) or Galaxy.Destroying then
    Exit(False);
  Now := GetTickCount64;
  if (WarGalaxy = Galaxy) and (WarTurn = Galaxy.CurrentTurn) and (Now - WarTick < 250) then
    Exit(War);
  WarGalaxy := Galaxy;
  WarTurn := Galaxy.CurrentTurn;
  WarTick := Now;
  War := FactionTag(LiveHeadquarters) = Faction;
  if not War and (Galaxy.Stars <> nil) then
    for I := 0 to Galaxy.Stars.Count - 1 do
    begin
      Star := Galaxy.Stars[I];
      if Star = nil then
        Continue;
      War := Star.Status.HostileFaction = Faction;
      if not War and (Star.Ships <> nil) then
        for J := 0 to Star.Ships.Count - 1 do
          if Independent(TShip(Star.Ships[J])) then
          begin
            War := True;
            Break;
          end;
      if War then
        Break;
    end;
  Result := War;
end;

function Principal(Ship: TShip): TShip; inline;
begin
  Result := Ship;
  if (Ship is TTranclucator) and (TTranclucator(Ship).OwnerShip <> nil) then
    Result := TTranclucator(Ship).OwnerShip;
end;

function ProtectorateShipRelation(First, Second: TShip; out Value: TPercent): Boolean;
var
  A, B, Player, Member, Other: TShip;
  MemberA, MemberB: Boolean;
begin
  Result := False;
  if not FactionEnabled or (First = Second) or (First = nil) or (Second = nil)
      or ((Galaxy <> nil) and (Galaxy.SpecialSimulationMode <> 0)) then
    Exit;
  A := Principal(First);
  B := Principal(Second);
  Player := GetPlayer;
  if A = Player then
    MemberA := InWar
  else
    MemberA := Independent(A);
  if B = Player then
    MemberB := InWar
  else
    MemberB := Independent(B);
  if not (MemberA or MemberB) then
    Exit;
  Result := True;
  Value := 0;
  if (First.EnemyShip = Second) or (Second.EnemyShip = First) then
    Exit;
  Value := 100;
  if MemberA and MemberB then
    Exit;
  if MemberA then
  begin
    Member := A;
    Other := B;
  end
  else
  begin
    Member := B;
    Other := A;
  end;
  if Matches(Guest, Other) then
    Exit;
  if Member <> Player then
    Exit((Other.TypeId in [rstRangerCenter..rstCustomStation])
        and ((Other.CurrentStanding = ssNeutral) or (Other.TypeId = rstBusinessCenter)));
  Value := 0;
  Result := (Other.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive])
      and (Other.PartnerShip <> Player) and (Other.TypeId <> rstBusinessCenter);
end;

function ProtectoratePlanetRelation(Planet: TPlanet; Ship: TShip; out Value: TPercent): Boolean;
begin
  Result := False;
  if not FactionEnabled or (Planet.OwnerId = oiUninhabited) or (Ship = nil) or (Planet.CurrentStar = nil) then
    Exit;
  Ship := Principal(Ship);
  if Ship = GetPlayer then
  begin
    Value := 100;
    Result := (Planet.CurrentStar.Status.HostileFaction = Faction) and InWar;
  end
  else
  begin
    Value := 0;
    Result := (Planet.OwnerId <= oiGaal) and (Planet.CurrentStar.Status.HostileFaction = '') and Independent(Ship);
  end;
end;

function ProtectorateWarStar(Star: TStar): Boolean;
begin
  Result := FactionEnabled and (Star.Status.HostileFaction = Faction) and InWar;
end;

function ProtectorateTargetable(Player, Target: TShip): Boolean;
begin
  Result := FactionEnabled and (Player = GetPlayer) and (Target <> nil)
      and (Target.TypeId in [rstRangerCenter..rstCustomStation]) and (Target.TypeId <> rstBusinessCenter)
      and (Target.TargetingRestriction <> 1) and (Target.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive])
      and not Matches(Headquarters, Target) and InWar;
end;

function ProtectorateKillCredit(Ship: TShip): Boolean;
begin
  Result := FactionEnabled and Independent(Ship);
end;

function OwnsTerritory(Star: TStar): Boolean;
var
  I: Integer;
  Planet: TPlanet;
begin
  if IsProtectorate(Star.Status.HostileFaction) then
    Exit(True);
  if Star.Planets <> nil then
    for I := 0 to Star.Planets.Count - 1 do
    begin
      Planet := Star.Planets[I];
      if (Planet <> nil) and (Planet.OwnerId <> oiUninhabited) and IsProtectorate(Planet.CustomFaction) then
        Exit(True);
    end;
  Result := False;
end;

function ProtectoratePresence(Star: TStar; Query: Boolean): TProtectoratePresence;
begin
  Result := Default(TProtectoratePresence);
  if not FactionEnabled then
    Exit;
  Result.Territory := OwnsTerritory(Star);
  Result.Query := Query;
  Result.Player := GetPlayer;
  if (Result.Player <> nil) and (Result.Player.CurrentStar <> Star) then
    Result.Player := nil;
  if Result.Territory or Query then
    Result.Headquarters := LiveHeadquarters;
  if Result.Territory or Query or (Result.Player <> nil) then
    Result.War := InWar;
end;

// The DLL temporarily rewrites standings around GetControlPresence. Evaluate
// the same substitutions locally so nested control checks see the real ships.
function PresenceStanding(const Presence: TProtectoratePresence; Ship: TShip): TShipStanding;
begin
  Result := Ship.CurrentStanding;
  if Presence.War and (Ship = Presence.Player) then
    Exit(ssCustom);
  if not (Presence.Territory or Presence.Query) or not (Ship.TypeId in [rstRangerCenter..rstCustomStation]) then
    Exit;
  if Ship = Presence.Headquarters then
  begin
    if Presence.Territory and (Result <> ssCustom) then
      if Presence.War then
        Result := ssCustom
      else
        Result := ssCoalitionMilitary;
  end
  else if (Result = ssNeutral) or ((Ship.TypeId = rstBusinessCenter) and (Presence.War or Presence.Query)) then
    Result := ssUnaligned;
end;

function ScriptStar(Address: PtrUInt): TStar;
begin
  Result := nil;
  if (Address <> 0) and (Galaxy <> nil) and (Galaxy.Stars <> nil) and (Galaxy.Stars.IndexOf(Pointer(Address)) >= 0) then
    Result := TStar(Address);
end;

function InSpace(Ship, Player: TShip): Boolean;
begin
  Result := (Ship <> nil) and not Ship.InHyperspace
      and ((Ship.CurrentPlanet = nil) or (Ship.CurrentPlanet.OwnerId <> oiUninhabited))
      and ((Ship.DockedTo = nil) or (Ship = Player));
end;

function Ally(Ship, Player: TShip): Boolean;
begin
  Result := (Ship = Player) or Matches(Headquarters, Ship) or IsProtectorate(FactionTag(Ship));
end;

function StarPresence(Star: TStar): Integer;
var
  Party, Coalition, Dominators, Pirates, Custom: Boolean;
  Player, Ship: TShip;
  I: Integer;
begin
  if not FactionEnabled or (Star = nil) then
    Exit(-1);
  Star.GetControlPresence(Party, Coalition, Dominators, Pirates, Custom, True);
  Result := Ord(Coalition) * 2 + Ord(Dominators) * 4 + Ord(Pirates) * 8 + Ord(Party) * 32;
  Player := GetPlayer;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if not InSpace(Ship, Player) then
      Continue;
    if Ally(Ship, Player) then
      Result := Result or 1
    else if Ship.CurrentStanding = ssCustom then
      Result := Result or 16;
    if Ship.TypeId = rstBusinessCenter then
      Result := Result or 64;
  end;
end;

function StarCount(Star: TStar): Integer;
var
  Player, Ship: TShip;
  I, Allies, Coalition: Integer;
begin
  if not FactionEnabled or (Star = nil) then
    Exit(0);
  Allies := 0;
  Coalition := 0;
  Player := GetPlayer;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if not InSpace(Ship, Player) or (Ship.TypeId in [rstRangerCenter..rstCustomStation]) then
      Continue;
    if Ally(Ship, Player) then
      Inc(Allies)
    else if Ship.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive] then
      Inc(Coalition);
  end;
  Result := (Min(Allies, $FFFF) shl 16) or Min(Coalition, $FFFF);
end;

function ShowWarBar(Percent: Integer; Show: Boolean): Integer;
var
  Root, Panel, Bar, Caption, FrameL, FrameM, FrameR, Title: TObjectGI;
  Width, Height: Integer;
begin
  if not BarEnabled then
    Exit(0);
  if (StarMapScreen = nil) or (StarMapScreen.RootUiObject = nil) then
    Exit(-41);
  Root := StarMapScreen.RootUiObject;
  Panel := Root.FindByNameRecursive('ShuHQWarPanel');
  if Panel = nil then
    Exit(-42);
  if Show then
  begin
    Bar := Panel.FindByNameRecursive('ShuHQWarBar');
    Caption := Panel.FindByNameRecursive('ShuHQWarValue');
    FrameL := Panel.FindByNameRecursive('ShuHQWarFrameL');
    FrameM := Panel.FindByNameRecursive('ShuHQWarFrameM');
    FrameR := Panel.FindByNameRecursive('ShuHQWarFrameR');
    Title := Panel.FindByNameRecursive('ShuHQWarTitle');
    if not (Bar is TStatusBarGI) or not (Caption is TLabelGI) or (FrameL = nil) or (FrameM = nil)
        or (FrameR = nil) or (Title = nil) then
      Exit(-43);
    Width := Max(400, Root.ClientSize.X div 2);
    Height := Max(480, Root.ClientSize.Y);
    Panel.SetSize(Point(Width, 48));
    Panel.SetPosition(Point(-(Width div 2), 6 - Height div 2));
    FrameL.SetPosition(Point(0, 0));
    FrameM.SetPosition(Point(16, 0));
    FrameM.SetSize(Point(Width - 32, 48));
    FrameR.SetPosition(Point(Width - 16, 0));
    Bar.SetPosition(Point(10, 24));
    Bar.SetSize(Point(Width - 20, 20));
    Title.SetPosition(Point(14, 3));
    Title.SetSize(Point(Width div 2 - 14, 18));
    Caption.SetPosition(Point(Width div 2, 3));
    Caption.SetSize(Point(Width div 2 - 14, 18));
    Percent := EnsureRange(Percent, 0, 100);
    TStatusBarGI(Bar).SetValue(Percent);
    TLabelGI(Caption).SetText(IntToStr(Percent) + ' %');
  end;
  Panel.SetActive(Show);
  Result := 1;
end;

procedure SF_RanksInit(av: array of TVarEC; Code: TCodeEC);
begin
  RanksEnabled := True;
  av[0].SetInt(2); // Both strings and images are supplied by native UI hooks.
end;

procedure SF_RanksImages(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(RanksEnabled));
end;

procedure SF_RanksSet(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ProtRanksSet(av[1].GetInt, av[2].GetInt));
end;

procedure SF_RanksRemove(av: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
begin
  Index := RankIndex(av[1].GetInt);
  if Index >= 0 then
  begin
    Dec(RankCount);
    Ranks[Index] := Ranks[RankCount];
  end;
  av[0].SetInt(Ord(Index >= 0));
end;

procedure SF_RanksClear(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ProtRanksClear);
end;

procedure SF_RanksCount(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(RankCount);
end;

procedure SF_RanksVersion(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(7);
end;

procedure SF_WarBarInit(av: array of TVarEC; Code: TCodeEC);
begin
  BarEnabled := True;
  av[0].SetInt(1);
end;

procedure SF_WarBarShow(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ShowWarBar(av[1].GetInt, av[2].GetInt <> 0));
end;

procedure SF_PlayerEmblem(av: array of TVarEC; Code: TCodeEC);
begin
  if av[2].GetInt <> 0 then
    Emblem := ShipReference(av[1].GetDword)
  else
    Emblem := Default(TShipReference);
  av[0].SetInt(1);
end;

procedure SF_FactionInit(av: array of TVarEC; Code: TCodeEC);
begin
  FactionEnabled := True;
  // The November game changed TPlanet.NextDay. ShuMercsHQ_Prot's ProtX28
  // supplies the remaining $38 bits for the new economy and garrison logic.
  av[0].SetInt($3C7);
end;

procedure SF_FactionChained(av: array of TVarEC; Code: TCodeEC);
begin
  // The original reports pre-existing x86 jumps at its hook sites.
  av[0].SetInt(0);
end;

procedure SF_FactionRefresh(av: array of TVarEC; Code: TCodeEC);
begin
  WarGalaxy := nil;
  av[0].SetInt(Ord(InWar));
end;

procedure SF_FactionWar(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(InWar));
end;

procedure SF_FactionVersion(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(4);
end;

procedure SF_StarPresence(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(StarPresence(ScriptStar(av[1].GetDword)));
end;

procedure SF_StarCount(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(StarCount(ScriptStar(av[1].GetDword)));
end;

procedure SF_KCSet(av: array of TVarEC; Code: TCodeEC);
begin
  Headquarters := ShipReference(av[1].GetDword);
  av[0].SetInt(Ord(Headquarters.Ship <> nil));
end;

procedure SF_GuestSet(av: array of TVarEC; Code: TCodeEC);
begin
  Guest := ShipReference(av[1].GetDword);
  av[0].SetInt(Ord(Guest.Ship <> nil));
end;

procedure RegisterProtectorateRanks;
begin
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksInit', @SF_RanksInit);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksImages', @SF_RanksImages);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksSet,int,int', @SF_RanksSet);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksRemove,int', @SF_RanksRemove);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksClear', @SF_RanksClear);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksCount', @SF_RanksCount);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtRanksVersion', @SF_RanksVersion);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtWarBarInit', @SF_WarBarInit);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtWarBarShow,int,int', @SF_WarBarShow);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtWarBar,int,int', @SF_WarBarShow);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtPlayerEmblem,dword,int', @SF_PlayerEmblem);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtFactionInit', @SF_FactionInit);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtFactionChained', @SF_FactionChained);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtFactionRefresh', @SF_FactionRefresh);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtFactionWar', @SF_FactionWar);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtFactionVersion', @SF_FactionVersion);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtStarPresence,dword', @SF_StarPresence);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtStarCount,dword', @SF_StarCount);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtKCSet,dword', @SF_KCSet);
  RegisterNativeScriptFunction(LibraryName, 'int,ProtGuestSet,dword', @SF_GuestSet);
end;
{$ENDIF}

end.
