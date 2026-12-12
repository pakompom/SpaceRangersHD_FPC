unit Protectorate;

{$I GameOptions.inc}
{$LEGACYPC24 OFF}
{$DELPHIORDER OFF}
{$EXCESSPRECISION OFF}

interface

{$IFDEF NATIVE_PROTECTORATE}
uses
  EC_Struct, aGalaxyStruct;

function ProtectorateBlocksStation(Star: TObject; StationType: TStationType): Boolean;
function ProtectorateStationTarget(Source, Target: TObject): TObject;
function ProtectorateStationNews(Target: TObject; const Original: WideString): WideString;
function ProtectorateBlocksDispatch(Planet: TObject): Boolean;
function ProtectorateGroupCount(Count: Integer): Integer;
function ProtectorateGroupNews(Group: TObject): Boolean;
function ProtectorateLiberated(Star: TObject; Previous: TStarFaction): Boolean;
procedure ProtectorateRecordKill(Killer, Victim: TObject);
function ProtectorateMercenary(Victim: TObject): Boolean;
function ProtectorateMercHooks: Boolean;
procedure ProtectorateTruceTurn(Ship: TObject);
procedure ProtectorateUnbindDefenders(Planet: TObject);
function ProtectorateAgent(Ship: TObject): Boolean;
procedure ProtectorateAgentDay(Ship: TObject);
procedure ProtectorateAgentOrder(Ship: TObject);
function ProtectorateOperatives: Boolean;
function ProtectorateRating(Ranger: TObject; Excluded: Boolean): Boolean;
function ProtectorateCanVisit(Ship, Star: TObject; Allowed: Boolean): Boolean;
function ProtectorateFleetDay(Ship: TObject): Boolean;
function ProtectorateFleetCombat(Ship: TObject): Boolean;
function ProtectorateFleetTargets(Ship: TObject): Boolean;
function ProtectorateFleetDestination(Ship: TObject; out Destination: TObject): Boolean;
function ProtectorateFleetFallback(Ship: TObject): TObject;
function ProtectorateScienceStation(Ship: TObject): Boolean;
function ProtectorateRepairCost(Cost: Integer): Integer;
function ProtectorateRepairArtefacts(Ship, Excluded: TObject; Apply: Boolean): Integer;
function ProtectorateFlagshipExcluded(Star: TObject): Boolean;
function ProtectorateFleetReputation(Attacker, Victim: TObject): Boolean;
function ProtectorateOwnsShip(Ship: TObject): Boolean;
function ProtectorateOwns(Star: TObject): Boolean;
function ProtectorateHas(Id: Integer): Boolean;
function ProtectorateMode: Integer;
function ProtectorateShot(out Position: TPointF): Boolean;
function ProtectorateText(const Key: WideString): WideString;
function ProtectorateBlockBubble(const Key: WideString): Boolean;
function ProtectorateHullSeries(Buyer, Location: TObject; HullType: THullType; out Series: Integer): Boolean;
function ProtectorateScoreName(Seed: Integer; Race: TOwnerId): WideString;
function ProtectorateKeepFlagship(Ship: TObject): Boolean;

function ProtectorateRelation(FromShip, ToShip: TObject; out Value: TPercent): Boolean;
function ProtectoratePlanetStanding(Planet, Ship: TObject; out Value: TPercent): Boolean;
function ProtectorateBlocksRaid(Star: TObject): Boolean;
function ProtectorateNeutralHQ(Station: TObject): Boolean;
function ProtectorateHQTarget(Player, Ship: TObject; out Allowed: Boolean): Boolean;
function ProtectorateProtectsStation(Station, Ranger: TObject): Boolean;
function ProtectorateBlocksCombatPenalty(Ranger, Target: TObject): Boolean;
function ProtectorateControlStanding(Ship: TObject; Standing: TShipStanding): TShipStanding;
procedure ProtectorateControlPresence(Star: TObject; var Coalition, Dominators, Pirates, Custom: Boolean);
function ProtectorateArmadaStar(Star: TObject): Boolean;
function ProtectorateWarriorAllowed(Ship: TObject): Boolean;
function ProtectorateX28Enabled: Boolean;
procedure RegisterProtectorate;
procedure ResetProtectorate;

function ProtectorateMapFaction(Star: TObject; const Faction: WideString): WideString;
function ProtectorateShipType(Ship: TObject; const TypeKey: WideString): WideString;
function ProtectorateFollowBlocked(Ship, Target: TObject; Mode: Integer): Boolean;
function ProtectorateKellerMortal: Boolean;
procedure ProtectorateDocked(Ship: TObject);
procedure ProtectorateHit(Ship: TObject);
{$ENDIF}

implementation

{$IFDEF NATIVE_PROTECTORATE}
uses
  SysUtils, Classes, Math, EC_Expression, EC_Str,
  NativeScriptLibrary, GameObjectRegistry, GR_Main,
  aConst, aGalaxy, aGroup, aItem, aPlanet, aPlayer, aRanger,
  aNormalShip, aScript, aShip, aTranclucator, aMyFunction, aWarrior,
  {$IFDEF NATIVE_PROTECTORATE_RANKS}
  ProtectorateRanks,
  {$ENDIF}
  ProtectorateItems, ProtectorateUI;

type
  TProtParams = array[0..21] of Integer;

const
  GroupMarker = 1347571540;
  DefaultParams: TProtParams =
      (20, 45, 25, 300, 5, 7, 35, 0, -1, 5, 5, 2, 9, 35, 4, 20, 3, 1, 3, 7, 1, 10);

type
  TPlan = record
    Star: TStar;
    Base, Wanted, Present, Distance: Integer;
  end;

  TPower = record
    Attack, Defense, WeightedRange, Speed: Double;
    Count: Integer;
  end;

  TProtState = record
    Territory: array[0..255] of Integer;
    Count, Mode: Integer;
    MapName: WideString;
    ScoresLoaded: Boolean;
    ScoreCount: Integer;
    ScoreSeeds: array[0..127] of Cardinal;
    TypeCount: Integer;
    Types: array[0..63] of record
      Id, Kind: Integer;
    end;
    Params: TProtParams;
    ParamsDone: array[0..1] of Boolean;
    Plans: array[0..255] of TPlan;
    PlanCount, GhostCount, FleetIndex: Integer;
    MercHooks: Boolean;
    Power: array[0..1] of TPower;
    Bonus: Integer;
    // The script passes the group back as a signed 32-bit integer.
    // Keep an opaque token instead of truncating an object pointer.
    Group: TGroup;
    GroupToken: Integer;
    FireOn, NoStations, CallBlock, AltOn, AltLoaded, AltInstalled, X28, MapOn, TypesOn, HullOn, RelationsOn, ClanPeace, Operatives, OpOn, FleetOn, Offensives: Boolean;
    MercRelation, HullKind, StationAttacks: Integer;
    SelfFollow, KellerMortal, HQCatch, MercKill: Boolean;
    FireCount: Integer;
    Fires: array[1..32] of Integer;
    LastFireGalaxy: TGalaxy;
    ShotInitialized, ShotArmed: Boolean;
    ShotX, ShotY, ShotCount: Integer;
    AltOwn, AltCount: Integer;
    AltKeys: array[0..511] of WideString;
    AltEnabled, AltConditional, AltOwned: array[0..511] of Boolean;
    Random: Cardinal;
    StationsOn: Boolean;
    StationRelationsOn, RelationsInitialized, RelationsDisabled: Boolean;
    KillContribution, ControlCount: Integer;
    KillRecorded: Boolean;
    RetreatCount: Integer;
    Retreats: array[0..3] of record
      Star: TStar;
      Turn: Integer;
    end;
    Battles: array[0..31] of record
      Star: TStar;
      Turn: Integer;
      Totals: array[TStarFaction, 2..4] of Word;
    end;
    LastControl: array[0..7] of record
      Star: TStar;
      Turn, ResultCode: Integer;
    end;
  end;

var
  State: TProtState;

procedure ResetProtectorate;
begin
  State := Default(TProtState);
  State.Params := DefaultParams;
  State.MercRelation := 50;
  ResetProtectorateUI;
end;

// The DLL seeds a private xorshift32 stream on its first draw.
function RandomBetween(Minimum, Maximum: Integer): Integer;
var
  X: Cardinal;
begin
  X := State.Random;
  if X = 0 then
    X := Cardinal(GetTickCount64) or 1;
  X := X xor (X shl 13);
  X := X xor (X shr 17);
  X := X xor (X shl 5);
  State.Random := X;
  if Minimum >= Maximum then
    Exit(Minimum);
  Result := Minimum + Int64(X) mod (Int64(Maximum) - Minimum + 1);
end;

function ShipArg(Cell: TVarEC): TShip;
begin
  Result := TShip(Cell.GetDword);
  if not IsLiveGameObject(Result) or not (Result is TShip) then
    Result := nil;
end;

function StarArg(Cell: TVarEC): TStar;
begin
  Result := TStar(Cell.GetDword);
  if (Galaxy = nil) or (Galaxy.Stars = nil) or (Galaxy.Stars.IndexOf(Result) < 0) then
    Result := nil;
end;

function StateText(Ship: TShip): WideString;
begin
  if (Ship <> nil) and (Ship.ScriptShip <> nil) then
    Result := TScriptShip(Ship.ScriptShip).StateText
  else
    Result := '';
end;

function IsOurs(Ship: TShip): Boolean;
var
  S: WideString;
begin
  if Ship = nil then
    Exit(False);
  S := StateText(Ship);
  if Ship.CurrentStanding = ssCustom then
    Result := S = 'Protectorate'
  else
    Result := Copy(S, 1, 22) = 'SubFactionProtectorate';
end;

function ProtectorateOwnsShip(Ship: TObject): Boolean;
begin
  Result := IsOurs(TShip(Ship));
end;

function Party(Ship: TShip): Boolean;
begin
  Result := (Ship <> nil) and ((Ship = GetPlayer) or IsOurs(Ship) or
      ((GetPlayer <> nil) and (Ship.PartnerShip = GetPlayer)));
end;

function HasTerritory(Id: Integer): Boolean;
var
  L, R, I: Integer;
begin
  L := 0;
  R := State.Count - 1;
  while L <= R do
  begin
    I := (L + R) div 2;
    if State.Territory[I] = Id then
      Exit(True);
    if State.Territory[I] < Id then
      L := I + 1
    else
      R := I - 1;
  end;
  Result := False;
end;

function Owned(Star: TStar): Boolean;
begin
  Result := (Star <> nil) and HasTerritory(Star.Id);
end;

function SetTerritory(const S: WideString): Integer;
var
  I, J, Id: Integer;
begin
  State.Count := 0;
  I := 1;
  while (I <= Length(S)) and (State.Count < Length(State.Territory)) do
  begin
    if not (S[I] in ['0'..'9']) then
    begin
      Inc(I);
      Continue;
    end;
    Id := 0;
    while (I <= Length(S)) and (S[I] in ['0'..'9']) do
    begin
      Id := Id * 10 + Ord(S[I]) - Ord('0');
      Inc(I);
    end;
    J := State.Count;
    while (J > 0) and (State.Territory[J - 1] > Id) do
    begin
      State.Territory[J] := State.Territory[J - 1];
      Dec(J);
    end;
    State.Territory[J] := Id;
    Inc(State.Count);
  end;
  Result := State.Count;
end;

function ProtectorateOwns(Star: TObject): Boolean;
begin
  Result := Owned(TStar(Star));
end;

function ProtectorateHas(Id: Integer): Boolean;
begin
  Result := HasTerritory(Id);
end;

function ProtectorateMode: Integer;
begin
  Result := State.Mode;
end;

function SetType(Id, Kind: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to State.TypeCount - 1 do
    if State.Types[I].Id = Id then
    begin
      if Kind > 0 then
        State.Types[I].Kind := Kind
      else
      begin
        Dec(State.TypeCount);
        State.Types[I] := State.Types[State.TypeCount];
      end;
      Exit(State.TypeCount);
    end;
  if (Kind > 0) and (State.TypeCount < Length(State.Types)) then
  begin
    State.Types[State.TypeCount].Id := Id;
    State.Types[State.TypeCount].Kind := Kind;
    Inc(State.TypeCount);
  end;
  Result := State.TypeCount;
end;

function ProtectorateMapFaction(Star: TObject; const Faction: WideString): WideString;
begin
  Result := Faction;
  if State.MapOn and (State.Mode = 1) and (Faction = '') and Owned(TStar(Star)) and
      (TStar(Star).Status.HostileFaction = '') and (TStar(Star).ControlFaction = sfCoalition) then
    Result := State.MapName;
end;

function ProtectorateFollowBlocked(Ship, Target: TObject; Mode: Integer): Boolean;
begin
  Result := State.SelfFollow and (Ship = Target) and (Mode = 1);
end;

function ProtectorateKellerMortal: Boolean;
begin
  Result := State.KellerMortal;
  State.KellerMortal := False;
end;

function Outside(Star, Other: TStar): Boolean;
begin
  Result := (Other <> nil) and (Other <> Star) and
      ((Other.Constellation = nil) or (Other.Constellation.Id <> 20)) and not Owned(Other);
end;

function ProtectorateBlocksStation(Star: TObject; StationType: TStationType): Boolean;
begin
  Result := State.StationsOn and Owned(TStar(Star))
      and (StationType in [rstRangerCenter..rstScienceBase, rstDominion])
      and ((StationType in [rstPirateBase, rstDominion]) or not State.NoStations or (Galaxy.CoalitionDefeatedTurn <> 0));
end;

function ProtectorateStationTarget(Source, Target: TObject): TObject;
var
  I: Integer;
  Star: TStar;
begin
  Result := Target;
  if not State.StationsOn or (State.StationAttacks < 2) or (State.Mode <> 2)
      or (Galaxy.CoalitionDefeatedTurn <> 0) or (Source = nil) then
    Exit;
  for I := 0 to High(TStar(Source).StarDistances) do
  begin
    Star := TStar(Source).StarDistances[I].Star;
    if Owned(Star) and ((Star.Constellation = nil) or (Star.Constellation.Id <> 20)) then
      Exit(Star);
  end;
end;

function ProtectorateStationNews(Target: TObject; const Original: WideString): WideString;
begin
  Result := Original;
  if not State.StationsOn then
    Exit;
  if Owned(TStar(Target)) then
  begin
    State.StationAttacks := 0;
    Result := 'GalaxyNews.WBGoToProt.Create';
  end
  else if State.StationAttacks < 2 then
    Inc(State.StationAttacks);
end;

function ProtectorateBlocksDispatch(Planet: TObject): Boolean;
begin
  Result := State.FleetOn and (Pos('Protectorate', TPlanet(Planet).CustomFaction) > 0);
end;

function ProtectorateGroupCount(Count: Integer): Integer;
var
  I: Integer;
begin
  Result := Count;
  if State.Offensives then
    for I := 0 to Count - 1 do
      if TGroup(Galaxy.LiberationGroups[I]).GenerationSeed = GroupMarker then
        Dec(Result);
end;

function ProtectorateGroupNews(Group: TObject): Boolean;
begin
  Result := not State.Offensives or (TGroup(Group).GenerationSeed <> GroupMarker);
end;

function FrontDistance(Star: TStar): Integer;
var
  I: Integer;
begin
  if Star <> nil then
    for I := 0 to High(Star.StarDistances) do
      if Outside(Star, Star.StarDistances[I].Star) then
        Exit(Star.StarDistances[I].Distance);
  Result := -1;
end;

function PlanBefore(const A, B: TPlan): Boolean;
var
  AEmpty, BEmpty: Boolean;
begin
  AEmpty := (A.Present = 0) and (A.Wanted > 0);
  BEmpty := (B.Present = 0) and (B.Wanted > 0);
  if AEmpty <> BEmpty then
    Exit(AEmpty);
  Result := Cardinal(A.Distance) < Cardinal(B.Distance);
end;

function ArmyPlan(PerPlanet, Mobilization, Front, Multiplier, Limit: Integer): Integer;
var
  I, J, N, Furthest, Scale, Span: Integer;
  Star: TStar;
  Planet: TPlanet;
  Entry: TPlan;
begin
  State.PlanCount := 0;
  if (Galaxy = nil) or (State.Count = 0) then
    Exit(0);
  Furthest := 0;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if not Owned(Star) then
      Continue;
    Entry := Default(TPlan);
    Entry.Star := Star;
    Entry.Distance := FrontDistance(Star);
    Furthest := Max(Furthest, Entry.Distance);
    for J := 0 to Star.Planets.Count - 1 do
    begin
      Planet := Star.Planets[J];
      if Planet.OwnerId > oiGaal then
        Continue;
      Scale := 1 + Ord(Planet.Radius > 60) + Ord(Planet.Radius > 80);
      N := Scale * PerPlanet;
      if (Mobilization = 0) and (N >= 2) then
        Dec(N)
      else if Mobilization = 2 then
        Inc(N);
      Inc(Entry.Base, N);
      if Planet.Warriors <> nil then
        Inc(Entry.Present, Planet.Warriors.Count);
    end;
    State.Plans[State.PlanCount] := Entry;
    Inc(State.PlanCount);
    if State.PlanCount = Length(State.Plans) then
      Break;
  end;
  Span := Furthest - Front;
  for I := 0 to State.PlanCount - 1 do
  begin
    Entry := State.Plans[I];
    N := Min(Entry.Base * Multiplier, Limit);
    if (N > 0) and (Entry.Base > 0) then
    begin
      if (Entry.Distance > Max(Front, -1)) and (Span > 0) then
        N := Max(1, N - ((Span div 2 + (N - 1) * (Entry.Distance - Front)) div Span));
      Entry.Wanted := N;
    end;
    J := I;
    while (J > 0) and PlanBefore(Entry, State.Plans[J - 1]) do
    begin
      State.Plans[J] := State.Plans[J - 1];
      Dec(J);
    end;
    State.Plans[J] := Entry;
  end;
  Result := State.PlanCount;
end;

function ValidPlan(I: Integer): Boolean;
begin
  Result := (I >= 0) and (I < State.PlanCount);
end;

function PlanDest(Index: Integer): Integer;
var
  I, Distance: Integer;
begin
  Result := -1;
  if not ValidPlan(Index) then
    Exit;
  Distance := State.Plans[Index].Distance;
  if Distance < 0 then
    Distance := MaxInt;
  for I := 0 to State.PlanCount - 1 do
    if (I <> Index) and (State.Plans[I].Wanted > State.Plans[I].Present) and
        ((State.Plans[I].Present = 0) or
        ((State.Plans[I].Distance >= 0) and (State.Plans[I].Distance < Distance))) then
      Exit(I);
end;

function PlanPlanet(Index: Integer): TPlanet;
var
  Star: TStar;
  Planet: TPlanet;
  I, N, Best: Integer;
begin
  Result := nil;
  if not ValidPlan(Index) then
    Exit;
  Star := State.Plans[Index].Star;
  Best := MaxInt;
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if Planet.OwnerId > oiGaal then
      Continue;
    N := 0;
    if Planet.Warriors <> nil then
      N := Planet.Warriors.Count;
    if N < Best then
    begin
      Result := Planet;
      Best := N;
    end;
  end;
end;

function ArmyFree(Ship: TShip): Boolean;
begin
  Result := (Ship <> nil) and (Ship.LiberationGroup = nil) and not Ship.InHyperspace;
end;

function ArmyLand(Ship: TShip): Boolean;
var
  P: TPlanet;
begin
  Result := False;
  if not ArmyFree(Ship) or (Ship.TypeId <> stWarrior) then
    Exit;
  P := Ship.HomePlanet;
  if (P = nil) or (P.CurrentStar = nil) or ((Ship.CurrentPlanet = P) and (Ship.CurrentStar = P.CurrentStar)) then
    Exit;
  if ((Ship.CurrentStar <> nil) and (Ship.CurrentStar.Ships.IndexOf(Ship) >= 0)) or
      ((Ship.CurrentPlanet <> nil) and (Ship.CurrentPlanet.CurrentStar <> nil) and
      (Ship.CurrentPlanet.CurrentStar.Ships.IndexOf(Ship) >= 0)) then
    Exit;
  Ship.CurrentPlanet := P;
  Ship.CurrentStar := P.CurrentStar;
  Ship.DockedTo := nil;
  Result := True;
end;

function ArmyStray(Index: Integer): TShip;
var
  I, J: Integer;
  P: TPlanet;
  S: TShip;
begin
  Result := nil;
  if (Galaxy = nil) or (Index < 0) then
    Exit;
  for I := 0 to Galaxy.Planets.Count - 1 do
  begin
    P := Galaxy.Planets[I];
    if (P.Warriors = nil) or (Pos('Protectorate', P.CustomFaction) > 0) then
      Continue;
    for J := 0 to P.Warriors.Count - 1 do
    begin
      S := P.Warriors[J];
      if IsOurs(S) then
      begin
        if Index = 0 then
          Exit(S);
        Dec(Index);
      end;
    end;
  end;
end;

function FixGhosts(Mode: Integer): Integer;
var
  I, J: Integer;
  P: TPlanet;
  S: TShip;
begin
  if (Mode = 1) and (Galaxy <> nil) then
  begin
    State.GhostCount := 0;
    for I := 0 to Galaxy.Planets.Count - 1 do
    begin
      P := Galaxy.Planets[I];
      if P.Warriors = nil then
        Continue;
      for J := 0 to P.Warriors.Count - 1 do
      begin
        S := P.Warriors[J];
        if (S.HomePlanet = P) and ArmyLand(S) then
          Inc(State.GhostCount);
      end;
    end;
  end;
  Result := State.GhostCount;
end;

function ProtectorateX28Enabled: Boolean;
begin
  Result := State.X28;
end;

function ProtectorateWarriorAllowed(Ship: TObject): Boolean;
var
  S: TShip;
begin
  S := TShip(Ship);
  if not State.X28 then
    Exit(S.ScriptShip = nil);
  if S.ScriptShip <> nil then
    Exit((StateText(S) = 'Protectorate') or (Copy(StateText(S), 1, 22) = 'SubFactionProtectorate'));
  if S.DestroyQueued then
    Exit(False);
  Result := True;
  if (S.TypeId = stWarrior) and ArmyFree(S) and (S.HomePlanet <> nil) and
      (S.CurrentPlanet = S.HomePlanet) and (S.HomePlanet.OwnerId <= oiGaal) and
      (Pos('Protectorate', S.HomePlanet.CustomFaction) > 0) and (Galaxy <> nil) and
      ((State.Mode = 2) or (Galaxy.CoalitionDefeatedTurn <> 0)) then
  begin
    if (S.CurrentStar <> nil) and (S.CurrentStar.Ships.IndexOf(S) < 0) then
      S.CurrentStar.Ships.Add(S);
    S.DestroyQueued := True;
    Result := False;
  end;
end;

function Civilian(S: TShip): Boolean;
begin
  Result := (S <> nil) and (S.TypeId = stTransport) and (S.ScriptShip = nil) and not S.DestroyQueued;
end;

function OurHome(S: TShip): Boolean;
begin
  Result := (S.HomePlanet <> nil) and (S.HomePlanet.OwnerId <= oiGaal) and Owned(S.HomePlanet.CurrentStar);
end;

function FindTransport(Index, Mode: Integer): TShip;
var
  I, J: Integer;
  Star: TStar;
  S: TShip;
begin
  Result := nil;
  if (Index < 0) or (Galaxy = nil) or (State.Count = 0) then
    Exit;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if (Mode <> 0) and not Owned(Star) then
      Continue;
    for J := 0 to Star.Ships.Count - 1 do
    begin
      S := Star.Ships[J];
      if not Civilian(S) then
        Continue;
      case Mode of
        0: if not OurHome(S) then Continue;
        1: if OurHome(S) or S.InHyperspace or (S.CurrentPlanet <> nil) or
               not (((S.EnemyShip <> nil) and ((S.EnemyShip = GetPlayer) or IsOurs(S.EnemyShip))) or
               ((S.Order = soLand) and (Star.Planets.IndexOf(S.OrderTarget) >= 0))) then Continue;
        2: if not OurHome(S) or (GetPlayer = S) or
               ((GetPlayer <> nil) and not GetPlayer.InHyperspace and (GetPlayer.CurrentStar = Star) and
               (S.CurrentPlanet = nil) and (S.DockedTo = nil) and not S.InHyperspace and (S.CurrentStar <> nil)) then Continue;
      end;
      if Index = 0 then
        Exit(S);
      Dec(Index);
    end;
  end;
end;

function CivClear(S: TShip): Boolean;
begin
  Result := Civilian(S);
  if Result and not S.InHyperspace then
    S.OrderNone(False);
end;

function CivAway(S: TShip): TPlanet;
var
  I, J: Integer;
  Star, Other: TStar;
  P: TPlanet;
begin
  Result := nil;
  if not Civilian(S) or (S.HomePlanet = nil) then
    Exit;
  Star := S.HomePlanet.CurrentStar;
  if Star = nil then
    Exit;
  for I := 0 to High(Star.StarDistances) do
  begin
    Other := Star.StarDistances[I].Star;
    if not Outside(Star, Other) or (Other.Status.HostileFaction <> '') then
      Continue;
    for J := 0 to Other.Planets.Count - 1 do
    begin
      P := Other.Planets[J];
      if (P.OwnerId <= oiGaal) and (Pos('Protectorate', P.CustomFaction) = 0) then
      begin
        Dec(S.HomePlanet.HomeTransportCount);
        Inc(P.HomeTransportCount);
        S.HomePlanet := P;
        CivClear(S);
        Exit(P);
      end;
    end;
  end;
end;

function CivKick(S: TShip): Boolean;
var
  I: Integer;
  Star, Other: TStar;
begin
  Result := False;
  if not Civilian(S) or S.InHyperspace or (S.CurrentPlanet <> nil) then
    Exit;
  if (S.EnemyShip = GetPlayer) or IsOurs(S.EnemyShip) then
    S.EnemyShip := nil;
  Star := S.CurrentStar;
  if Star <> nil then
    for I := 0 to High(Star.StarDistances) do
    begin
      Other := Star.StarDistances[I].Star;
      if Outside(Star, Other) then
      begin
        S.OrderJump(Other, False);
        Exit(True);
      end;
    end;
end;

function ProtectorateScienceStation(Ship: TObject): Boolean;
begin
  Result := State.MercHooks and (Ship <> nil) and (TShip(Ship).TypeNameOverrideKey = 'ProtScience');
end;

function ProtectorateRepairCost(Cost: Integer): Integer;
begin
  Result := Cost;
  if State.MercHooks and (Cost > 0) and (GetPlayer <> nil) and ProtectorateScienceStation(GetPlayer.DockedTo) then
    Result := (Cardinal(Cost) + 1) shr 1;
end;

// Artefacts are stored outside Inventory. Skip the held item during
// preview, payment and repair.
function ProtectorateRepairArtefacts(Ship, Excluded: TObject; Apply: Boolean): Integer;
var
  S: TShip;
  I: Integer;
  Item: TEquipment;
begin
  Result := 0;
  S := TShip(Ship);
  if not State.MercHooks or (S = nil) or (S.Artefacts = nil) or (GetPlayer = nil)
      or not GetPlayer.CanRepairArtefactsAtLocation then
    Exit;
  for I := 0 to S.Artefacts.Count - 1 do
  begin
    Item := S.Artefacts[I];
    if (Item = nil) or (Item = Excluded) or (Item.EquippedFlag = 0)
        or ((Item.ConditionPercent >= 90) and (Item.BrokenFlag = 0)) or not S.CanRepairEquipmentTech(Item) then
      Continue;
    if Apply then
      Item.Repair
    else
      Inc(Result, Item.CalculateRepairCost);
  end;
end;

function FleetShip(S: TShip): Boolean;
begin
  Result := (S <> nil) and (S.TypeId = stTransport) and (S.ScriptShip <> nil) and
      (Copy(S.TypeNameOverrideKey, 1, 9) = 'ProtFleet') and (Length(S.TypeNameOverrideKey) >= 10) and
      (S.TypeNameOverrideKey[10] in ['E', 'T', 'L']);
end;

function FleetPick(Restart, Count: Integer): TPlanet;
var
  I, N: Integer;
  P: TPlanet;
  Star: TStar;
begin
  Result := nil;
  if Restart <> 0 then
    State.FleetIndex := 0;
  if (Galaxy = nil) or (Count >= State.Count * State.Params[12]) then
    Exit;
  while State.FleetIndex < Galaxy.Planets.Count do
  begin
    P := Galaxy.Planets[State.FleetIndex];
    Inc(State.FleetIndex);
    Star := P.CurrentStar;
    if (P.OwnerId > oiGaal) or not Owned(Star) or
        ((Star.Constellation <> nil) and (Star.Constellation.Id = 20)) or
        (P.HomeTransportCount >= State.Params[11]) then
      Continue;
    N := 0;
    for I := 0 to Star.Ships.Count - 1 do
      if FleetShip(Star.Ships[I]) then
        Inc(N);
    if (N < State.Params[10]) and (RandomBetween(0, 99) < State.Params[9]) then
      Exit(P);
  end;
end;

function FleetShopDaily: Integer;
var
  I, J: Integer;
  P: TPlanet;
  Item: TItem;
begin
  Result := 0;
  if Galaxy = nil then
    Exit;
  for I := 0 to Galaxy.Planets.Count - 1 do
  begin
    P := Galaxy.Planets[I];
    if P.EquipmentShop = nil then
      Continue;
    for J := P.EquipmentShop.Count - 1 downto 0 do
    begin
      Item := P.EquipmentShop[J];
      if (Item.Position.X <= -1000000) and (-1000000 - Item.Position.X <= Galaxy.CurrentTurn) then
      begin
        P.EquipmentShop.Delete(J);
        Item.Free;
        Inc(Result);
      end;
    end;
  end;
end;

function IsOperative(S: TShip): Boolean;
begin
  Result := (S <> nil) and (S.TypeId = stRanger) and (S.TypeNameOverrideKey = 'ProtOperative');
end;

function ProtectorateOperatives: Boolean;
begin
  Result := State.Operatives;
end;

function ProtectorateRating(Ranger: TObject; Excluded: Boolean): Boolean;
begin
  if State.Operatives then
    Result := (Ranger = GetPlayer) or (not Excluded and IsOperative(TShip(Ranger)))
  else
    Result := not Excluded;
end;

function ProtectorateCanVisit(Ship, Star: TObject; Allowed: Boolean): Boolean;
var
  Target: TStar;
begin
  if (State.FleetOn and FleetShip(TShip(Ship))) or (State.OpOn and IsOperative(TShip(Ship))) then
  begin
    Target := TStar(Star);
    Result := Owned(Target) or ((State.Mode = 1) and (Target.ControlFaction = sfCoalition) and
        (Target.Status.HostileFaction = '') and ((Target.Constellation = nil) or (Target.Constellation.Id <> 20)));
  end
  else
    Result := Allowed;
end;

function ProtectorateFleetReputation(Attacker, Victim: TObject): Boolean;
begin
  Result := State.FleetOn and (Attacker <> nil) and (State.Mode = 1) and FleetShip(TShip(Victim)) and IsOurs(TShip(Victim)) and
      not Party(TShip(Attacker));
end;

function ProtectorateBlocksCombatPenalty(Ranger, Target: TObject): Boolean;
begin
  Result := State.FleetOn and (Ranger <> nil) and (Ranger = GetPlayer) and IsOurs(TShip(Target));
end;

procedure ExplorerReturn(P: TPlanet);
var
  Levels: array[TPlanetInvention] of Byte;
  Track: TPlanetInvention;
  I, J, Count: Integer;
  Kind: TItemType;
  Item, Best: TEquipment;
begin
  if (P.OwnerId > oiGaal) or not Owned(P.CurrentStar) then
    Exit;
  P.CurrentInventionPoints := P.CurrentInventionPoints + State.Params[16];
  if (P.EquipmentShop = nil) or (GetPlayer = nil) or (P.ShopUpdateMode in [1, 3]) then
    Exit;
  for Track := Low(TPlanetInvention) to High(TPlanetInvention) do
    Levels[Track] := P.InventionLevels[Track];
  try
    for Track := Low(TPlanetInvention) to High(TPlanetInvention) do
      if P.InventionLevels[Track] < 8 then
        Inc(P.InventionLevels[Track]);
    Count := RandomBetween(State.Params[17], Max(State.Params[17], State.Params[18]));
    for I := 1 to Count do
    begin
      Kind := TItemType(RandomBetween(43, 52));
      Best := nil;
      for J := 1 to 4 do
      begin
        Item := P.GenerateEquipmentOffer(GetPlayer, Kind);
        if Item = nil then
          Continue;
        if (Best = nil) or (Item.GetLevel > Best.GetLevel) then
        begin
          Best.Free;
          Best := Item;
        end
        else
          Item.Free;
      end;
      if Best <> nil then
      begin
        Best.Position.X := -1000000 - Galaxy.CurrentTurn - State.Params[19];
        P.EquipmentShop.Add(Best);
      end;
    end;
  finally
    for Track := Low(TPlanetInvention) to High(TPlanetInvention) do
      P.InventionLevels[Track] := Levels[Track];
  end;
end;

function ProtectorateFleetDay(Ship: TObject): Boolean;
var
  S: TShip;
  Binding: TScriptShip;
  P: TPlanet;
begin
  Result := False;
  S := TShip(Ship);
  if not State.FleetOn or not FleetShip(S) then
    Exit;
  if IsOurs(S.EnemyShip) and IsOurs(S) then
    S.EnemyShip := nil;
  P := S.CurrentPlanet;
  if (P = nil) or (Galaxy = nil) then
    Exit;
  Binding := TScriptShip(S.ScriptShip);
  if (S.TypeNameOverrideKey[10] = 'L') and (State.Params[20] > 0) and
      (P.OwnerId <= oiGaal) and Owned(P.CurrentStar) then
    Inc(P.Money, State.Params[20] * Galaxy.ComputeScaledMiniMoney(P.OwnerId));
  if S.TypeNameOverrideKey[10] <> 'E' then
  begin
    if (Binding.Data[2] <> 0) and (Binding.Data[2] <> P.Id) then
      Inc(Binding.Data[3], 4);
    Binding.Data[2] := P.Id;
    Exit;
  end;
  // Explorer phases: home, outbound, surveying, returning.
  case Binding.Data[0] of
    1:
      if P.Id = Binding.Data[1] then
      begin
        Binding.Data[0] := 2;
        Binding.Data[2] := Galaxy.CurrentTurn +
            RandomBetween(State.Params[14], Max(State.Params[14], State.Params[15]));
        Result := True;
      end;
    2:
      if Galaxy.CurrentTurn < Integer(Binding.Data[2]) then
        Result := True
      else
      begin
        Binding.Data[0] := 3;
        Binding.Data[1] := High(Dword);
      end;
    3:
      if P = S.HomePlanet then
      begin
        if Binding.Data[1] = High(Dword) then
        begin
          ExplorerReturn(P);
          Inc(Binding.Data[3], 6);
        end;
        Binding.Data[0] := 0;
        Binding.Data[1] := 0;
      end;
  end;
end;

function SurveyExplorer(S: TShip): Boolean;
begin
  Result := (S.TypeNameOverrideKey[10] = 'E') and (TScriptShip(S.ScriptShip).Data[3] and 1 = 0);
end;

function ProtectorateFleetTargets(Ship: TObject): Boolean;
begin
  Result := not State.FleetOn or not FleetShip(TShip(Ship)) or not SurveyExplorer(TShip(Ship));
end;

function ProtectorateFleetCombat(Ship: TObject): Boolean;
var
  S: TShip;
begin
  S := TShip(Ship);
  Result := State.FleetOn and FleetShip(S);
  if not Result then
    Exit;
  if TScriptShip(S.ScriptShip).Data[3] and 1 <> 0 then
  begin
    if S.EnemyShip <> nil then
      S.EngageEnemyShip;
    Exit;
  end;
  if (S.TypeNameOverrideKey[10] <> 'E') and (S.EnemyShip <> nil) and
      ((S.EnemyShip.OrderTarget = S) or (S.EnemyShip.EnemyShip = S)) then
    S.EngageEnemyShip
  else if S.Order = soFollowShip then
    S.OrderNone(False);
end;

// Traders, liners and armed explorers use the regular repair/trade queue
// first. If empty, choose among inhabited planets in the first reachable
// Protectorate system in distance order.
function ProtectorateFleetFallback(Ship: TObject): TObject;
var
  S: TShip;
  Star, Other: TStar;
  Planet: TPlanet;
  I, J, Count: Integer;
begin
  Result := nil;
  S := TShip(Ship);
  if not State.FleetOn or not FleetShip(S) or SurveyExplorer(S) then
    Exit;
  Star := S.CurrentStar;
  if Star = nil then
    Exit;
  for I := 0 to High(Star.StarDistances) do
  begin
    Other := Star.StarDistances[I].Star;
    if (Other = nil) or (Star.StarDistances[I].Distance > S.JumpRange) then
      Break;
    if not Owned(Other) then
      Continue;
    Count := 0;
    for J := 0 to Other.Planets.Count - 1 do
    begin
      Planet := Other.Planets[J];
      if (Planet = nil) or (Planet.OwnerId > oiGaal) then
        Continue;
      Inc(Count);
      if RandomBetween(1, Count) = 1 then
        Result := Planet;
    end;
    if Result <> nil then
      Exit;
  end;
end;

function ProtectorateFleetDestination(Ship: TObject; out Destination: TObject): Boolean;
var
  S: TShip;
  Binding: TScriptShip;
  Star, Other: TStar;
  Planet: TPlanet;
  I, J, Count, Range: Integer;
  Damaged: Boolean;

  function InRange(Target: TStar): Boolean;
  var
    Index: Integer;
  begin
    if Star = Target then
      Exit(True);
    for Index := 0 to High(Star.StarDistances) do
      if Star.StarDistances[Index].Star = Target then
        Exit(Star.StarDistances[Index].Distance <= S.JumpRange);
    Result := False;
  end;

begin
  S := TShip(Ship);
  Destination := nil;
  Result := False;
  if not State.FleetOn or not FleetShip(S) or not SurveyExplorer(S) or
      (S.CurrentStar = nil) or (S.HomePlanet = nil) then
    Exit;
  Binding := TScriptShip(S.ScriptShip);
  Star := S.CurrentStar;
  Damaged := (S.Hull <> nil) and (S.Hull.Weight > 0) and (S.Hull.HullPoints * 100 < S.Hull.Weight * 60);
  if not Damaged and (Binding.Data[0] = 0) and (Star = S.HomePlanet.CurrentStar) then
  begin
    Count := 0;
    Range := Min(S.JumpRange, State.Params[13]);
    for I := 0 to High(Star.StarDistances) do
    begin
      Other := Star.StarDistances[I].Star;
      if (Other <> nil) and (Other <> Star) and (Star.StarDistances[I].Distance > Range) then
        Break;
      if not Owned(Other) then
        Continue;
      for J := 0 to Other.Planets.Count - 1 do
      begin
        Planet := Other.Planets[J];
        if Planet.OwnerId <> oiUninhabited then
          Continue;
        Inc(Count);
        if RandomBetween(1, Count) = 1 then
          Destination := Planet;
      end;
    end;
    if Destination <> nil then
    begin
      Binding.Data[0] := 1;
      Binding.Data[1] := TPlanet(Destination).Id;
    end;
    Exit(True);
  end;
  if not Damaged and (Binding.Data[0] = 1) and (Galaxy <> nil) then
  begin
    Planet := TPlanet(Galaxy.IdToPlanet(Binding.Data[1], False));
    if (Planet <> nil) and (Planet.OwnerId = oiUninhabited) and Owned(Planet.CurrentStar)
        and InRange(Planet.CurrentStar) then
    begin
      Destination := Planet;
      Exit(True);
    end;
  end;
  Binding.Data[0] := 3;
  if InRange(S.HomePlanet.CurrentStar) then
  begin
    Destination := S.HomePlanet;
    Exit(True);
  end;
end;

function IsPirate(S: TShip): Boolean;
begin
  Result := ((S.TypeId = stPirate) or ((S.TypeId = stRanger) and (S.OwnerId = oiPirate))) and
      (StateText(S) <> 'ProtRebel');
end;

function IsGuard(S: TShip): Boolean;
begin
  Result := (S.TypeId = stWarrior) or ((S.TypeId = stRanger) and (S.TypeNameOverrideKey = 'FemRanger'));
end;

function MercGroup(S: TShip): Integer;
var
  F: WideString;
begin
  Result := 0;
  if (S.CurrentStanding <> ssNeutral) or (S.TypeId > stTranclucator) then
    Exit;
  F := StateText(S);
  if (Pos('SubFactionAtlant', F) = 1) or (Pos('SubFactionRedAxes', F) = 1) or
      (Pos('SubFactionFaeyangelion', F) = 1) then
    Result := 2
  else if Pos('SubFactionFreelancers', F) = 1 then
    Result := 3;
end;

function MercHQ(Ship: TShip): Boolean;
begin
  Result := (Ship <> nil) and (Copy(Ship.TypeNameOverrideKey, 1, 6) = 'MercHQ');
end;

function ProtectorateBlocksRaid(Star: TObject): Boolean;
begin
  Result := State.ClanPeace and Owned(TStar(Star));
end;

function ProtectorateNeutralHQ(Station: TObject): Boolean;
begin
  Result := State.RelationsOn and MercHQ(TShip(Station)) and (TShip(Station).CurrentStanding = ssNeutral);
end;

function ProtectorateHQTarget(Player, Ship: TObject; out Allowed: Boolean): Boolean;
begin
  Result := State.RelationsOn and MercHQ(TShip(Ship));
  if Result then
    Allowed := (TShip(Ship).TargetingRestriction <> 1) or (TShip(Ship).EnemyShip = Player) or (TShip(Player).EnemyShip = Ship);
end;

function ProtectoratePlanetStanding(Planet, Ship: TObject; out Value: TPercent): Boolean;
var
  P: TPlanet;
begin
  Result := False;
  if not State.RelationsOn or (Planet = nil) or (Ship = nil) then
    Exit;
  P := TPlanet(Planet);
  if State.ClanPeace and (P.OwnerId = oiPirate) and (Ship = GetPlayer)
      and (P.CurrentStar <> nil) and (P.CurrentStar.Status.HostileFaction = '')
      and (P.RangerRelations <> nil) and (P.RangerRelations.Count > 0) then
  begin
    Value := Byte(P.RangerRelations[0]);
    Exit(True);
  end;
  if (P.OwnerId <= oiGaal) and ((MercGroup(TShip(Ship)) >= 2) or MercHQ(TShip(Ship))) then
  begin
    Value := 50;
    Exit(True);
  end;
end;

function ProtectorateRelation(FromShip, ToShip: TObject; out Value: TPercent): Boolean;
var
  A, B, S, Other: TShip;
  Fighting: Boolean;
  Merc: Integer;
begin
  Result := False;
  if not State.RelationsOn or (FromShip = ToShip) or (FromShip = nil) or (ToShip = nil) then
    Exit;
  A := TShip(FromShip);
  B := TShip(ToShip);
  Value := 0;
  Fighting := (A.EnemyShip = B) or (B.EnemyShip = A);
  if (State.Mode = 2) and (B = GetPlayer) and (A.PartnerShip <> B) and (A.TypeId in [stRanger..stPirate]) and
      (A.OwnerId <= oiGaal) and (A.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive, ssPiratePassive..ssPirateMilitary]) and
      (StateText(A) = '') then
    Exit(True);
  if (State.Mode <> 0) and ((A.TypeId = rstPirateBase) xor (B.TypeId = rstPirateBase)) then
  begin
    S := A;
    Other := B;
    if A.TypeId = rstPirateBase then
    begin
      S := B;
      Other := A;
    end;
    if ((State.Mode = 2) and (Other.CurrentStar <> nil) and not Owned(Other.CurrentStar) and
        (Other.CurrentStar.ControlFaction = sfCoalition) or
        (not State.ClanPeace and (Owned(Other.CurrentStar) or (Other.CurrentStar = nil) or
        (Other.CurrentStar.ControlFaction <> sfCoalition)))) and
        ((S = GetPlayer) or ((S.TypeId <= stTranclucator) and IsOurs(S) and not FleetShip(S))) then
      Exit(True);
  end;
  if (StateText(A) = 'ProtRebel') xor (StateText(B) = 'ProtRebel') then
  begin
    S := A;
    if StateText(A) = 'ProtRebel' then
      S := B;
    if IsPirate(S) and (S.CurrentStanding <> ssCustom) then
    begin
      if not Fighting then
        Value := 100;
      Exit(True);
    end;
  end;
  if State.ClanPeace and (IsPirate(A) xor IsPirate(B)) and
      ((IsPirate(A) and Party(B)) or (IsPirate(B) and Party(A))) then
  begin
    if not Fighting then
      Value := 50;
    Exit(True);
  end;
  if IsGuard(A) xor IsGuard(B) then
  begin
    S := A;
    Other := B;
    if IsGuard(A) then
    begin
      S := B;
      Other := A;
    end;
    if MercHQ(S) or ((MercGroup(S) > 0) and not IsOurs(Other)) then
    begin
      if not Fighting then
        Value := 50;
      Exit(True);
    end;
  end;
  if ((A = GetPlayer) and IsOperative(B)) or ((B = GetPlayer) and IsOperative(A)) then
  begin
    if not Fighting then
      Value := 100;
    Exit(True);
  end;
  if IsOurs(A) and IsOurs(B) and (A <> GetPlayer) and (B <> GetPlayer) and (IsOperative(A) or IsOperative(B)) then
  begin
    Value := 100;
    Exit(True);
  end;
  S := A;
  Other := B;
  if IsOurs(A) then
  begin
    S := B;
    Other := A;
  end;
  Merc := MercGroup(S);
  if (Merc = 0) or not IsOurs(Other) then
    Exit;
  if Fighting then
    Exit(True);
  if Merc = 3 then
    Value := State.MercRelation
  else if (GetPlayer <> nil) and (A <> GetPlayer) and (B <> GetPlayer) then
  begin
    Value := S.RelationBeforeProtectorate(GetPlayer);
    if Value >= 10 then
      Value := 100;
  end
  else
    Exit;
  if FleetShip(Other) then
    Value := 100;
  Result := True;
end;

function GroupTarget(G: TGroup): TStar;
begin
  Result := G.TargetStar;
  if (Length(G.Route) > 0) and (G.Route[High(G.Route)].Kind = soJump) and
      (G.Route[High(G.Route)].Target <> nil) then
    Result := TStar(G.Route[High(G.Route)].Target);
end;

function TruceSweep(Mode: Integer): Integer;
var
  I, J: Integer;
  G: TGroup;
  Star: TStar;
  S, Enemy: TShip;

  function TruceTarget(X: TShip): Boolean;
  begin
    if Mode = 1 then
      Result := X.TypeId = stPirate
    else
      Result := (X.OwnerId <= oiGaal) and not (X.CurrentStanding in [ssPiratePassive..ssPirateMilitary]);
  end;

begin
  if Galaxy = nil then
    Exit(-1);
  Result := 0;
  for I := Galaxy.LiberationGroups.Count - 1 downto 0 do
  begin
    G := Galaxy.LiberationGroups[I];
    Star := GroupTarget(G);
    if Star = nil then
      Continue;
    if G.GenerationSeed = GroupMarker then
    begin
      if Owned(Star) or (Ord(Star.ControlFaction) <> 2 * Ord(Mode = 1)) then
        Continue;
    end
    else if (Mode <> 0) or not Owned(Star) then
      Continue;
    G.Disband;
    Inc(Result, 1000);
  end;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    for J := 0 to Star.Ships.Count - 1 do
    begin
      S := Star.Ships[J];
      Enemy := S.EnemyShip;
      if (Enemy <> nil) and (Party(S) xor Party(Enemy)) and
          ((Party(S) and TruceTarget(Enemy)) or (Party(Enemy) and TruceTarget(S))) then
      begin
        S.EnemyShip := nil;
        Inc(Result);
      end;
    end;
  end;
end;

function GroupInfo(Index, Field: Integer): Integer;
var
  I, J, Count, UntilTurn: Integer;
  G: TGroup;
  First, Last: TStar;
begin
  Result := 0;
  if Galaxy = nil then
    Exit;
  Count := 0;
  for I := 0 to Galaxy.LiberationGroups.Count - 1 do
  begin
    G := Galaxy.LiberationGroups[I];
    if G.GenerationSeed = GroupMarker then
      Continue;
    if (Field <> 0) and (Count = Index) then
    begin
      First := nil;
      Last := nil;
      UntilTurn := 0;
      for J := 0 to High(G.Route) do
      begin
        if (G.Route[J].Kind = soJump) and (G.Route[J].Target <> nil) then
        begin
          Last := TStar(G.Route[J].Target);
          if First = nil then
            First := Last;
        end;
        if G.Route[J].WaitMode = GroupWaitUntilTurn then
          UntilTurn := Max(UntilTurn, G.Route[J].WaitUntilTurn);
      end;
      if First = Last then
        First := G.AssemblyStar;
      if Last = nil then
        Last := G.TargetStar;
      case Field of
        1: if Last <> nil then Result := Last.Id;
        2: if First <> nil then Result := First.Id;
        3: Result := UntilTurn;
        4: Result := G.Ships.Count;
        5: Result := G.CreatedTurn;
      end;
      Exit;
    end;
    Inc(Count);
  end;
  if Field = 0 then
    Result := Count;
end;

function OffNew(Target, Assembly: TStar): Integer;
var
  G: TGroup;
begin
  if (Galaxy = nil) or (Target = nil) or (Assembly = nil) or (Target = Assembly) then
    Exit(0);
  G := TGroup.Create;
  G.GenerationSeed := GroupMarker;
  G.TargetStar := Target;
  G.AssemblyStar := Assembly;
  Galaxy.LiberationGroups.Add(G);
  State.Group := G;
  Inc(State.GroupToken);
  Result := State.GroupToken;
end;

function PendingGroup(Token: Integer): TGroup;
begin
  Result := State.Group;
  if (Galaxy = nil) or (Result = nil) or (State.GroupToken <> Token) or
      (Galaxy.LiberationGroups.IndexOf(Result) < 0) or (Result.GenerationSeed <> GroupMarker) then
    Result := nil;
end;

function OffAdd(Token: Integer; S: TShip): Boolean;
var
  G: TGroup;
begin
  G := PendingGroup(Token);
  if (G = nil) or not ArmyFree(S) or (S.TypeId <> stWarrior) or (S.CurrentStar = nil) or (S.DockedTo <> nil) then
    Exit(False);
  if (S.CurrentPlanet <> nil) and (S.CurrentStar.Ships.IndexOf(S) < 0) then
    S.CurrentStar.Ships.Add(S);
  G.AddShip(S);
  Result := True;
end;

function OffStart(Token, Wait: Integer): Boolean;
var
  I: Integer;
  G: TGroup;
begin
  G := PendingGroup(Token);
  if G = nil then
    Exit(False);
  State.Group := nil;
  if G.Ships.Count = 0 then
  begin
    G.Disband;
    Exit(False);
  end;
  if not G.BuildLiberationOrders or (Galaxy.LiberationGroups.IndexOf(G) < 0) then
    Exit(False);
  if Length(G.Route) >= 4 then
    if Wait < 0 then
      for I := 0 to 3 do
      begin
        G.Route[I].Kind := soJump;
        G.Route[I].Target := G.TargetStar;
        G.Route[I].WaitMode := GroupWaitArrival;
        G.Route[I].WaitUntilTurn := 0;
      end
    else
    begin
      G.Route[1] := G.Route[0];
      G.Route[2].WaitUntilTurn := Galaxy.CurrentTurn + Max(1, Wait);
      if G.Route[2].Kind = soMove then
        G.Route[2].WaitMode := GroupWaitAssembly;
    end;
  Result := True;
end;

function OffShips(Id: Integer): Integer;
var
  I: Integer;
  G: TGroup;
  Star: TStar;
begin
  Result := -Ord(Id >= 0);
  if Galaxy = nil then
    Exit;
  for I := Galaxy.LiberationGroups.Count - 1 downto 0 do
  begin
    G := Galaxy.LiberationGroups[I];
    if G.GenerationSeed <> GroupMarker then
      Continue;
    Star := GroupTarget(G);
    if (Star = nil) or (Star.Id <> Abs(Id)) then
      Continue;
    if Id < 0 then
    begin
      G.Disband;
      Inc(Result);
    end
    else if Length(G.Route) > 0 then
      Result := Max(0, Result) + G.Ships.Count;
  end;
end;

function ShipStrength(S: TShip): Integer;
var
  V: Double;
begin
  if S = nil then
    Exit(0);
  if (S.Strength <= 0) and (S.Hull <> nil) and (S.DefenseDamageFactor > 0) then
    S.CalculateStrength;
  V := S.Strength;
  if (Galaxy <> nil) and (Galaxy.AverageRangerStrength > 0) then
    V := V * 100 / Galaxy.AverageRangerStrength
  else
    V := V / 1000000;
  Result := Trunc(EnsureRange(V, 0.0, 300000.0) + 0.5);
end;

function ShipPower(S: TShip; out Attack, Defense: Double): Boolean;
var
  Repair: Double;
begin
  if (S = nil) or (S.Hull = nil) or (S.DefenseDamageFactor <= 0) then
    Exit(False);
  Attack := S.CalculateAttackStrength;
  Defense := S.CalculateDefenseStrength;
  Repair := S.GetRepairStrengthFactor;
  if (Repair > 5) and (Repair < 100) then
    Defense := Defense * (1 + (Repair - 5) / 10);
  Attack := Min(Attack, 1.0e12);
  Defense := Min(Defense, 1.0e12);
  Result := (Attack > 0) and (Defense > 0);
end;

procedure AddPower(var P: TPower; S: TShip);
var
  Attack, Defense, R: Double;
  I, N: Integer;
begin
  if (S = nil) or (S.WeaponCount = 0) or not ShipPower(S, Attack, Defense) then
    Exit;
  Inc(P.Count);
  P.Attack := P.Attack + Attack;
  P.Defense := P.Defense + Defense;
  N := 0;
  R := 0;
  for I := 1 to S.WeaponCount do
    if (S.Weapons[I] <> nil) and (S.Weapons[I].Range > 0) and (S.Weapons[I].Range < 100000) then
    begin
      Inc(N);
      R := R + S.Weapons[I].Range;
    end;
  if N > 0 then
    P.WeightedRange := P.WeightedRange + R * Attack / N;
  if (S.Speed > 0) and (S.Speed < 100000) then
    P.Speed := P.Speed + S.Speed;
end;

function PwRatio(A, B: TShip): Integer;
var
  AttackA, DefenseA, AttackB, DefenseB: Double;
begin
  if (A = nil) or (B = nil) or (A.WeaponCount = 0) or not ShipPower(A, AttackA, DefenseA) then
    Exit(0);
  if not ShipPower(B, AttackB, DefenseB) then
    Exit(5000);
  if B.WeaponCount = 0 then
    AttackB := AttackA;
  Result := Trunc(Min(5000.0, AttackA * DefenseA / (AttackB * DefenseB) * 100) + 0.5);
end;

function PwUnits(const P: TPower): Integer;
var
  V: Double;
begin
  V := Sqrt(P.Attack * P.Defense) * 100;
  if (Galaxy <> nil) and (Galaxy.AverageRangerStrength > 0) then
    V := V / Sqrt(Galaxy.AverageRangerStrength / 6);
  Result := Trunc(Min(1.0e9, V) + 0.5);
end;

function Delta(A, B: Double): Double;
begin
  if (A > 0) and (B > 0) then
    Result := (A - B) / Max(A, B)
  else
    Result := 0;
end;

function PwChance: Integer;
var
  A, B: TPower;
  Attack, Defense, Coef: Double;
begin
  A := State.Power[0];
  B := State.Power[1];
  Attack := A.Attack * A.Defense;
  Defense := B.Attack * B.Defense * (State.Bonus + 100) / 100;
  if Attack <= 0 then
    Exit(0);
  if Defense <= 0 then
    Exit(1000);
  Coef := 1 + 0.5 * Delta(A.WeightedRange / A.Attack, B.WeightedRange / B.Attack)
      + 0.25 * Delta(A.Speed / A.Count, B.Speed / B.Count);
  Attack := Attack * EnsureRange(Coef, 0.75, 1.33);
  Result := Min(999, Integer(Trunc(Attack / (Attack + Defense) * 1000 + 0.5)));
end;

function StarPower(Star: TStar; Mask: Integer; var P: TPower; StrengthOnly: Boolean): Integer;
var
  I, J, Total: Integer;
  Planet: TPlanet;
  Ship: TShip;

  procedure Collect(S: TShip);
  var
    F: Integer;
  begin
    if IsOurs(S) then
      Exit;
    case S.CurrentStanding of
      ssCoalitionMilitary..ssCoalitionPassive: F := 1;
      ssDominator: F := 2;
      ssPiratePassive..ssPirateMilitary: F := 4;
      ssCustom: F := 8;
    else
      Exit;
    end;
    if Mask and F <> 0 then
      if StrengthOnly then
        Total := Min(1000000000, Total + ShipStrength(S))
      else
        AddPower(P, S);
  end;

begin
  Total := 0;
  if Star = nil then
    Exit(0);
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship.CurrentPlanet = nil) and (Ship.DockedTo = nil) and not Ship.InHyperspace and (Ship.CurrentStar <> nil) then
      Collect(Ship);
  end;
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if (Planet.OwnerId = oiUninhabited) or (Pos('Protectorate', Planet.CustomFaction) > 0) or (Planet.Warriors = nil) then
      Continue;
    for J := 0 to Planet.Warriors.Count - 1 do
    begin
      Ship := Planet.Warriors[J];
      if (Ship.CurrentPlanet <> nil) and (Ship.CurrentStar = Star) and not Ship.InHyperspace then
        Collect(Ship);
    end;
  end;
  Result := Total;
end;

procedure ClearPower(Bonus: Integer);
begin
  State.Bonus := EnsureRange(Bonus, 0, 400);
  State.Power[0] := Default(TPower);
  State.Power[1] := Default(TPower);
end;

function ProtectorateShipType(Ship: TObject; const TypeKey: WideString): WideString;
const
  Keys: array[1..3] of WideString = ('ProtKC', 'ProtHead', 'ProtWar');
var
  I: Integer;
begin
  Result := TypeKey;
  if not State.TypesOn or (Ship = nil) then
    Exit;
  for I := 0 to State.TypeCount - 1 do
    if (State.Types[I].Id = Integer(TShip(Ship).Id)) and (State.Types[I].Kind in [1..3]) then
      Exit(Keys[State.Types[I].Kind]);
end;

procedure ProtectorateDocked(Ship: TObject);
var
  S: TShip;
begin
  if not State.HQCatch then
    Exit;
  S := TShip(Ship);
  if (S <> GetPlayer) and (S.ConsecutiveDockedDays = 1) and (S.DockedTo <> nil) and
      (Copy(S.DockedTo.TypeNameOverrideKey, 1, 12) = 'PlayerMercHQ') then
    S.DockedTo.ScriptItemsAct(satOnPlayerUseMM, S, nil, 0);
end;

procedure ProtectorateHit(Ship: TObject);
var
  S: TShip;
  I: Integer;
begin
  if not State.FireOn then
    Exit;
  S := TShip(Ship);
  if (StateText(S) <> 'Protectorate') and (Copy(StateText(S), 1, 22) <> 'SubFactionProtectorate') then
    Exit;
  if Copy(S.TypeNameOverrideKey, 1, 10) = 'PlayerMerc' then
    TScriptShip(S.ScriptShip).Hit := False;
  for I := 1 to State.FireCount do
    if State.Fires[I] = Integer(S.Id) then
      Exit;
  if State.FireCount < Length(State.Fires) then
  begin
    Inc(State.FireCount);
    State.Fires[State.FireCount] := S.Id;
  end;
end;

function Fire(Index: Integer): Integer;
begin
  Result := 0;
  case Index of
    -2: State.FireCount := 0;
    -1:
    begin
      State.FireOn := True;
      Result := 2;
    end;
    0:
      if State.LastFireGalaxy = Galaxy then
        Result := State.FireCount
      else
      begin
        State.FireCount := 0;
        State.LastFireGalaxy := Galaxy;
        Result := -1;
      end;
    1..32: if Index <= State.FireCount then Result := State.Fires[Index];
  end;
end;

function ProtectorateShot(out Position: TPointF): Boolean;
begin
  Result := State.ShotArmed;
  if Result then
  begin
    Position.X := State.ShotX;
    Position.Y := State.ShotY;
    State.ShotArmed := False;
    Inc(State.ShotCount);
  end;
end;

function ProtectorateBlockBubble(const Key: WideString): Boolean;
begin
  Result := State.CallBlock and ((Key = 'BABB37FE-1007-4A51-A103-DB9EBEAA4C10') or
      (Key = 'F58A7397-0157-4296-B8D8-6CC70DA1B37C'));
end;

function SetAltKeys(const Keys: WideString; Conditional, Enabled: Boolean): Integer;
var
  I, J: Integer;
  Key: WideString;
  Own: Boolean;
begin
  for I := 0 to CountDelimitedPartsW(Keys, ',') - 1 do
  begin
    Key := Trim(ExtractDelimitedPartW(Keys, I, ','));
    Own := Conditional and (Copy(Key, 1, 1) = '~');
    if Own then
      Delete(Key, 1, 1);
    if (Length(Key) < 4) or (Length(Key) > 120) then
      Continue;
    J := 0;
    while (J < State.AltCount) and (State.AltKeys[J] <> Key) do
      Inc(J);
    if J = State.AltCount then
    begin
      if Own or (Conditional and not Enabled) or (J >= Length(State.AltKeys)) then
        Continue;
      State.AltKeys[J] := Key;
      State.AltConditional[J] := Conditional;
      Inc(State.AltCount);
    end;
    // A tilde switches an existing regular key to its ProtAltOwn variant.
    // Regular keys retain their original category when conditions change.
    if Own and not State.AltConditional[J] then
      State.AltOwned[J] := Enabled
    else if Conditional and not Own and State.AltConditional[J] then
      State.AltEnabled[J] := Enabled;
  end;
  if not Conditional then
    Exit(State.AltCount);
  Result := 0;
  for I := 0 to State.AltCount - 1 do
    if State.AltEnabled[I] then
      Inc(Result);
  if Result > 0 then
    State.AltInstalled := True;
end;

function ProtectorateText(const Key: WideString): WideString;
var
  I: Integer;
begin
  Result := Key;
  if not State.AltInstalled or (Length(Key) < 4) or (Length(Key) > 120) then
    Exit;
  if (State.AltOwn > 0) and (Length(Key) >= 19) and (Copy(Key, 1, 13) = 'GovGreetings.') and
      (Copy(Key, Length(Key) - 4, 5) = '.Text') then
    Exit('ProtAlt.OwnGov.' + IntToStr(State.AltOwn) + '.Text');
  for I := 0 to State.AltCount - 1 do
    if State.AltKeys[I] = Key then
    begin
      if State.AltOn and State.AltOwned[I] then
        Exit('ProtAltOwn.' + Key);
      if State.AltEnabled[I] or (not State.AltConditional[I] and State.AltOn) then
        Exit('ProtAlt.' + Key);
      Exit;
    end;
end;

function AltOn(Mode: Integer): Integer;
begin
  if Mode = -1 then
  begin
    Result := Ord(State.AltLoaded);
    State.AltLoaded := True;
  end
  else
  begin
    State.AltOn := (Mode > 0) and (State.AltCount > 0);
    State.AltInstalled := State.AltInstalled or State.AltOn;
    Result := 3 * Ord(State.AltInstalled);
  end;
end;

function Holder(S: TShip): Integer;
begin
  Result := 0;
  if IsOurs(S) then
    Exit;
  case S.CurrentStanding of
    ssDominator: Result := 4;
    ssCoalitionMilitary, ssCoalitionActive:
      if S.TypeId <> rstBusinessCenter then Result := 2;
    ssPirateActive, ssPirateMilitary: Result := 8;
    ssCustom: Result := 16;
  end;
end;

function StarHolders(Star: TStar): Integer;
var
  I, J: Integer;
  S: TShip;
  P: TPlanet;
  K: WideString;
  OutsideTerritory: Boolean;
begin
  Result := 0;
  if Star = nil then
    Exit;
  OutsideTerritory := (State.Mode <> 0) and not Owned(Star) and (Star.ControlFaction <> sfDominators);
  for I := 0 to Star.Ships.Count - 1 do
  begin
    S := Star.Ships[I];
    if (S = GetPlayer) or S.InHyperspace or (S.DockedTo <> nil) or
        ((S is TTranclucator) and (GetPlayer <> nil) and (TTranclucator(S).OwnerShip = GetPlayer)) or
        ((S.CurrentPlanet <> nil) and (S.CurrentPlanet.OwnerId = oiUninhabited)) then
      Continue;
    if OutsideTerritory and (S.TypeId in [rstRangerCenter..rstScienceBase, rstDominion]) then
    begin
      K := S.TypeNameOverrideKey;
      if ((K = '') or (Copy(K, Length(K) - 8, 9) = '_licensed')) and
          ((S.TypeId in [rstPirateBase, rstDominion]) or ((not State.NoStations or (Galaxy.CoalitionDefeatedTurn <> 0))
          and (S.CurrentStanding in [ssCoalitionMilitary, ssCoalitionActive]))) then
        Result := Result or 32;
    end;
    if S.TypeId <> rstPirateBase then
      Result := Result or Holder(S)
    else if OutsideTerritory then
      if Star.ControlFaction = sfCoalition then
        Result := Result or 2
      else
        Result := Result or 8;
  end;
  for I := 0 to Star.Planets.Count - 1 do
  begin
    P := Star.Planets[I];
    if (P.OwnerId > oiGaal) or (P.Warriors = nil) or (Pos('Protectorate', P.CustomFaction) > 0) then
      Continue;
    for J := 0 to P.Warriors.Count - 1 do
    begin
      S := P.Warriors[J];
      if (S <> GetPlayer) and (S.CurrentStar = Star) and not S.InHyperspace then
        Result := Result or Holder(S);
    end;
  end;
end;

function MercPick(FromShip: TShip; Star: TStar; Flags, Revolt: Integer): TShip;
var
  I, Priority, Best, F: Integer;
  S: TShip;
  Distance, Nearest: Single;
begin
  Result := nil;
  if (FromShip = nil) or (Star = nil) then
    Exit;
  Best := 99;
  Nearest := 1e30;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    S := Star.Ships[I];
    if (S = FromShip) or (S = GetPlayer) or (S.CurrentPlanet <> nil) or (S.DockedTo <> nil) or
        S.InHyperspace or (S.CurrentStar = nil) or IsOurs(S) then
      Continue;
    if (StateText(S) = 'Klissan') or (Pos('SubFactionKlissan', StateText(S)) = 1) then
      Priority := 0
    else if (Revolt >= 0) and (FromShip.ScriptShip <> nil) and (S.ScriptShip <> nil) and
        (TScriptShip(S.ScriptShip).Script = TScriptShip(FromShip.ScriptShip).Script) and
        (TScriptShip(S.ScriptShip).GroupIndex = Revolt) then
      Priority := 1
    else
    begin
      F := Holder(S);
      if S.TypeId = rstPirateBase then
        if Owned(Star) or (Star.ControlFaction <> sfCoalition) then
          F := 8
        else
          F := 2;
      if not ((F = 4) or ((F = 2) and (Flags and 1 <> 0)) or ((F = 8) and (Flags and 2 <> 0))) then
        Continue;
      Priority := 2 + Ord(S.TypeId = stRanger);
      if S.TypeId >= rstRangerCenter then
        Priority := 4;
    end;
    Distance := Sqr(S.Position.X - FromShip.Position.X) + Sqr(S.Position.Y - FromShip.Position.Y);
    if (Priority < Best) or ((Priority = Best) and (Distance < Nearest)) then
    begin
      Result := S;
      Best := Priority;
      Nearest := Distance;
    end;
  end;
end;

function ProtectorateAgent(Ship: TObject): Boolean;
begin
  Result := State.OpOn and IsOperative(TShip(Ship));
end;

function AgentStar(S: TShip): TStar;
begin
  if S.CurrentPlanet <> nil then
    Exit(S.CurrentPlanet.CurrentStar);
  if S.DockedTo <> nil then
    Exit(S.DockedTo.CurrentStar);
  Result := S.CurrentStar;
end;

function AgentDestination(Id: Integer): TStar;
var
  I: Integer;
begin
  if Id = 0 then
    Exit(nil);
  for I := 0 to Galaxy.Stars.Count - 1 do
    if TStar(Galaxy.Stars[I]).Id = Id then
      Exit(TStar(Galaxy.Stars[I]));
  Result := nil;
end;

// Escorts end when the ship leaves the system lists, including when a
// warrior returns to a planet's garrison. IdToShip also searches garrisons.
function AgentEscortTarget(Id: Integer): TShip;
var
  I, J: Integer;
  Star: TStar;
begin
  if Id = 0 then
    Exit(nil);
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    for J := 0 to Star.Ships.Count - 1 do
      if TShip(Star.Ships[J]).Id = Id then
        Exit(TShip(Star.Ships[J]));
  end;
  Result := nil;
end;

procedure AgentMission(B: TScriptShip; Task, Id, Duration: Integer);
begin
  B.Data[0] := Task;
  B.Data[1] := Id;
  B.Data[2] := Galaxy.CurrentTurn + Duration;
end;

procedure AgentRest(B: TScriptShip);
begin
  AgentMission(B, 0, 0, RandomBetween(State.Params[0], State.Params[1]));
end;

procedure AgentReward(R: TRanger);
var
  XP: Integer;
begin
  R.SetMoney(Min(50000000, R.Money + R.Money div 10 + 500 * Galaxy.TechLevel));
  XP := State.Params[3] * Galaxy.TechLevel;
  Inc(R.TotalExperience, XP);
  Inc(R.FreeExperience, XP);
  R.RankPoints := EnsureRange(R.RankPoints + State.Params[4], 0, 65535);
end;

function NearestOwned(Star: TStar): TStar;
var
  I: Integer;
begin
  for I := 0 to High(Star.StarDistances) do
    if Owned(Star.StarDistances[I].Star) then
      Exit(Star.StarDistances[I].Star);
  Result := nil;
end;

function AgentDamaged(S: TShip; Limit: Integer): Boolean;
begin
  Result := (S.Hull <> nil) and (S.Hull.Weight > 0) and
      (100 - (100 * S.Hull.HullPoints div S.Hull.Weight) > Limit);
end;

// Operatives weight Klissans as four times closer and only pirate
// operatives fall back to attacking civilian ships in wartime.
function AgentRaidEnemy(R: TRanger; Star: TStar): TShip;
var
  I: Integer;
  S, Fallback: TShip;
  B: TScriptShip;
  Klissan, Rebel: Boolean;
  D, Nearest, NearestFallback: Single;
begin
  Result := nil;
  Fallback := nil;
  Nearest := 1e18;
  NearestFallback := 1e18;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    S := Star.Ships[I];
    if (S = R) or (S = GetPlayer) or not S.InNormalSpace or IsOurs(S) then
      Continue;
    B := TScriptShip(S.ScriptShip);
    Rebel := (B <> nil) and (B.Script = TScriptShip(R.ScriptShip).Script) and (B.GroupIndex = State.Params[8]);
    Klissan := not Rebel and (S.TypeId <> stKling) and (B <> nil) and (B.StateText = 'Klissan');
    D := Sqr(S.Position.X - R.Position.X) + Sqr(S.Position.Y - R.Position.Y);
    if Rebel or Klissan or (S.TypeId = stKling) or ((S.TypeId = stPirate) and (State.Params[7] <> 0))
        or ((State.Mode = 2) and (S.TypeId = stWarrior)) then
    begin
      if Klissan then
        D := D * 0.0625;
      if D < Nearest then
      begin
        Nearest := D;
        Result := S;
      end;
    end
    else if (State.Mode = 2) and (R.PreferredCareer = rcPirate) and (S.TypeId in [stRanger, stTransport])
        and (D < NearestFallback) then
    begin
      NearestFallback := D;
      Fallback := S;
    end;
  end;
  if Result = nil then
    Result := Fallback;
end;

// Data[0..3] are persisted by the script engine: task, target, deadline,
// and combined delivery/raid score used by ProtOpTitlePick.
procedure ProtectorateAgentDay(Ship: TObject);
var
  R: TRanger;
  B: TScriptShip;
  Star, Target: TStar;
  P: TPlanet;
  S: TShip;
  I, Index, Id, UntilTurn: Integer;
begin
  if not ProtectorateAgent(Ship) then
    Exit;
  R := TRanger(Ship);
  if (R.CurrentPlanet = nil) and (R.PrisonTermRemaining > 0) then
  begin
    R.PrisonTermRemaining := 0;
    R.RefreshCurrentStanding;
  end;
  S := R.EnemyShip;
  if (S <> nil) and (((S <> GetPlayer) and IsOurs(S)) or
      ((S = GetPlayer) and (R.RangerRelations <> nil) and (R.RangerRelations.Count > 0)
      and (Byte(PtrUInt(R.RangerRelations[0])) >= 10))) then
  begin
    R.EnemyShip := nil;
    if (R.Order = soFollowShip) and (R.OrderTarget = S) then
      R.OrderNone(False);
  end;
  if State.Mode = 1 then
  begin
    Index := Galaxy.Rangers.IndexOf(R);
    if Index >= 0 then
      for I := 0 to Galaxy.Planets.Count - 1 do
      begin
        P := Galaxy.Planets[I];
        if (P.OwnerId <= oiGaal) and Owned(P.CurrentStar) and (P.RangerRelations <> nil)
            and (Index < P.RangerRelations.Count) and (PtrInt(P.RangerRelations[Index]) < 50) then
          P.RangerRelations[Index] := Pointer(50);
      end;
  end;
  Star := AgentStar(R);
  if R.InHyperspace or (Star = nil) or (R.ScriptShip = nil) then
    Exit;
  B := TScriptShip(R.ScriptShip);
  Id := B.Data[1];
  UntilTurn := B.Data[2];
  case B.Data[0] div 10 of
    1:
      if (Star.Id = Id) or (Galaxy.CurrentTurn > UntilTurn) or (AgentDestination(Id) = nil) then
        AgentRest(B);
    2:
      begin
        P := TPlanet(Galaxy.IdToPlanet(Id, False));
        if (P = nil) or not Owned(P.CurrentStar) or (Galaxy.CurrentTurn > UntilTurn) then
          AgentRest(B)
        else if R.CurrentPlanet = P then
        begin
          AgentReward(R);
          Inc(B.Data[3]);
          AgentRest(B);
        end;
      end;
    3:
      begin
        S := AgentEscortTarget(Id);
        if S = nil then
          AgentRest(B)
        else if Galaxy.CurrentTurn >= UntilTurn then
        begin
          AgentReward(R);
          AgentRest(B);
        end
        else if R.InNormalSpace and S.InNormalSpace and (S.CurrentStar = Star)
            and (S.EnemyShip <> nil) and (S.EnemyShip <> R) and (S.EnemyShip <> GetPlayer)
            and S.EnemyShip.InNormalSpace and (S.EnemyShip.CurrentStar = Star) then
          R.EnemyShip := S.EnemyShip;
      end;
    4:
      begin
        Target := AgentDestination(Id);
        if (Target = nil) or (Galaxy.CurrentTurn > UntilTurn) or AgentDamaged(R, State.Params[6])
            or ((B.Data[0] = 40) and Owned(Target)) then
        begin
          if B.Data[0] = 41 then
          begin
            AgentReward(R);
            Inc(B.Data[3], 1000);
          end;
          Target := NearestOwned(Star);
          if Target <> nil then
            AgentMission(B, 10, Target.Id, 60)
          else
            AgentRest(B);
          R.EnemyShip := nil;
          if R.Order = soFollowShip then
            R.OrderNone(False);
        end
        else if (Star = Target) and R.InNormalSpace then
        begin
          if B.Data[0] = 40 then
            AgentMission(B, 41, Id, State.Params[5]);
          S := AgentRaidEnemy(R, Star);
          if S <> nil then
            R.EnemyShip := S;
        end;
      end;
    0: Exit;
  else
    AgentRest(B);
  end;
end;

function AgentThreat(Star: TStar): Boolean;
begin
  if State.Mode = 2 then
    Result := StarHolders(Star) and (22 + 8 * Ord(not State.ClanPeace)) <> 0
  else
    Result := Star.Battle <> 0;
end;

function AgentFriendlyDestination(Star: TStar): TStar;
var
  I, Count: Integer;
  Target: TStar;
begin
  Result := nil;
  Count := 0;
  for I := 1 to Min(8, High(Star.StarDistances)) do
  begin
    Target := Star.StarDistances[I].Star;
    if not Owned(Target) then
      Continue;
    Inc(Count);
    if RandomBetween(1, Count) = 1 then
      Result := Target;
  end;
end;

function AgentDeliveryPlanet(Star: TStar): TPlanet;
var
  I, Count: Integer;
  P: TPlanet;
begin
  Result := nil;
  Count := 0;
  for I := 0 to Star.Planets.Count - 1 do
  begin
    P := Star.Planets[I];
    if P.OwnerId > oiGaal then
      Continue;
    Inc(Count);
    if RandomBetween(1, Count) = 1 then
      Result := P;
  end;
end;

function AgentChooseEscort(R: TRanger; Star: TStar): TShip;
var
  I: Integer;
  Target: TStar;

  function Pick(System: TStar; Local: Boolean): TShip;
  var
    J, Fleets, Warriors: Integer;
    S, Warrior: TShip;
  begin
    Result := nil;
    Warrior := nil;
    Fleets := 0;
    Warriors := 0;
    for J := 0 to System.Ships.Count - 1 do
    begin
      S := System.Ships[J];
      if (S = R) or (S = GetPlayer) or not S.InNormalSpace or not IsOurs(S) then
        Continue;
      if FleetShip(S) then
      begin
        Inc(Fleets);
        if RandomBetween(1, Fleets) = 1 then
          Result := S;
      end
      else if Local and (S.TypeId = stWarrior) then
      begin
        Inc(Warriors);
        if RandomBetween(1, Warriors) = 1 then
          Warrior := S;
      end;
    end;
    if Result = nil then
      Result := Warrior;
  end;

begin
  Result := Pick(Star, True);
  if Result <> nil then
    Exit;
  for I := 1 to Min(8, High(Star.StarDistances)) do
  begin
    Target := Star.StarDistances[I].Star;
    if Owned(Target) then
    begin
      Result := Pick(Target, False);
      if Result <> nil then
        Exit;
    end;
  end;
end;

// Reinforce an ongoing battle first. Otherwise take the closest favorable
// fight, falling back to the weakest opposing force in the search radius.
function AgentRaidDestination(R: TRanger; Star: TStar): TStar;
var
  I, J: Integer;
  Target, Weakest: TStar;
  S: TShip;
  Friends, Enemies: TPower;
  Present: Boolean;
  Strength, Lowest: Double;
begin
  Result := nil;
  Weakest := nil;
  Lowest := 0;
  for I := 1 to Min(8, High(Star.StarDistances)) do
  begin
    Target := Star.StarDistances[I].Star;
    if not Outside(Star, Target) or (Target.Status.HostileFaction <> '') or
        ((Target.ControlFaction = sfPirates) and (State.Params[7] = 0)) or
        ((Target.ControlFaction = sfCoalition) and (State.Mode <> 2)) then
      Continue;
    Friends := Default(TPower);
    Enemies := Default(TPower);
    Present := False;
    for J := 0 to Target.Ships.Count - 1 do
    begin
      S := Target.Ships[J];
      if (S.CurrentPlanet <> nil) or (S.DockedTo <> nil) or S.InHyperspace or (S.CurrentStar = nil) then
        Continue;
      if (S = GetPlayer) or IsOurs(S) or
          ((GetPlayer <> nil) and (S.TypeId in [stRanger..stWarrior]) and (S.PartnerShip = GetPlayer)) then
      begin
        Present := True;
        AddPower(Friends, S);
      end
      else
        case S.CurrentStanding of
          ssDominator, ssCustom: AddPower(Enemies, S);
          ssPiratePassive..ssPirateMilitary:
            if State.Params[7] <> 0 then
              AddPower(Enemies, S);
          ssCoalitionMilitary..ssCoalitionPassive:
            if State.Mode = 2 then
              AddPower(Enemies, S)
            else if S.CurrentStanding <> ssCoalitionPassive then
              AddPower(Friends, S);
        end;
    end;
    if Present and (Enemies.Count > 0) then
      Exit(Target);
    AddPower(Friends, R);
    Strength := Enemies.Attack * Enemies.Defense;
    if (Result = nil) and (Friends.Attack * Friends.Defense > Strength) then
      Result := Target;
    if (Weakest = nil) or (Strength < Lowest) then
    begin
      Weakest := Target;
      Lowest := Strength;
    end;
  end;
  if Result = nil then
    Result := Weakest;
end;

procedure AgentNewOrder(R: TRanger; B: TScriptShip; Star: TStar);
var
  I, Roll: Integer;
  Target: TStar;
  Planet: TPlanet;
  Escort: TShip;
begin
  if not Owned(Star) then
  begin
    Target := NearestOwned(Star);
    if Target = nil then
      Exit;
  end
  else
  begin
    if (Galaxy.CurrentTurn < Integer(B.Data[2])) or AgentThreat(Star)
        or AgentDamaged(R, 20) or (R.Engine = nil) or (R.Engine.BrokenFlag <> 0)
        or (RandomBetween(0, 99) >= State.Params[2]) then
      Exit;
    for I := 1 to Min(6, High(Star.StarDistances)) do
    begin
      Target := Star.StarDistances[I].Star;
      if Owned(Target) and AgentThreat(Target) then
      begin
        AgentMission(B, 10, Target.Id, 60);
        R.OrderJump(Target, False);
        Exit;
      end;
    end;

    Roll := RandomBetween(1, 100);
    if ((R.PreferredCareer = rcTrader) and (Roll <= 55)) or
        ((R.PreferredCareer = rcWarrior) and (Roll in [51..65])) then
    begin
      Target := AgentFriendlyDestination(Star);
      if Target <> nil then
      begin
        Planet := AgentDeliveryPlanet(Target);
        if Planet <> nil then
        begin
          AgentMission(B, 20, Planet.Id, 60);
          R.OrderJump(Target, False);
          Exit;
        end;
      end;
    end
    else if ((R.PreferredCareer = rcPirate) and (Roll <= 45)) or
        ((R.PreferredCareer = rcWarrior) and (Roll <= 25)) then
    begin
      if R.UsableWeaponCount > 0 then
      begin
        Target := AgentRaidDestination(R, Star);
        if Target <> nil then
        begin
          AgentMission(B, 40, Target.Id, 60);
          R.OrderJump(Target, False);
          Exit;
        end;
      end;
    end
    else if ((R.PreferredCareer = rcTrader) and (Roll <= 75)) or
        ((R.PreferredCareer = rcPirate) and (Roll <= 65)) or
        ((R.PreferredCareer = rcWarrior) and (Roll <= 50)) then
    begin
      Escort := AgentChooseEscort(R, Star);
      if Escort <> nil then
      begin
        AgentMission(B, 30, Escort.Id, RandomBetween(30, 45));
        Exit;
      end;
    end;
    Target := AgentFriendlyDestination(Star);
    if Target = nil then
    begin
      B.Data[2] := Galaxy.CurrentTurn + RandomBetween(State.Params[0], State.Params[1]);
      Exit;
    end;
  end;
  AgentMission(B, 10, Target.Id, 60);
  R.OrderJump(Target, False);
end;

procedure ProtectorateAgentOrder(Ship: TObject);
var
  R: TRanger;
  B: TScriptShip;
  Star, Target: TStar;
  P: TPlanet;
  S: TShip;
  Point: TPointF;
begin
  R := TRanger(Ship);
  Star := AgentStar(R);
  if (Star = nil) or (R.ScriptShip = nil) then
    Exit;
  B := TScriptShip(R.ScriptShip);
  case B.Data[0] div 10 of
    0: AgentNewOrder(R, B, Star);
    1, 4:
      begin
        Target := AgentDestination(B.Data[1]);
        if (Target <> nil) and (Target <> Star) then
          R.OrderJump(Target, False)
        else if (Target = Star) and (B.Data[0] div 10 = 4) then
        begin
          Point.X := RandomBetween(-2000, 2000);
          Point.Y := RandomBetween(-2000, 2000);
          R.OrderMove(Point, False);
        end;
      end;
    2:
      begin
        P := TPlanet(Galaxy.IdToPlanet(B.Data[1], False));
        if P <> nil then
          if P.CurrentStar = Star then
            R.OrderLanding(P, False)
          else
            R.OrderJump(P.CurrentStar, False);
      end;
    3:
      begin
        S := AgentEscortTarget(B.Data[1]);
        if S = nil then
          Exit;
        if not IsOurs(S) then
          AgentRest(B)
        else if not S.InHyperspace then
        begin
          Target := AgentStar(S);
          if Target <> Star then
          begin
            if (Target <> nil) and ProtectorateCanVisit(R, Target, False) then
              R.OrderJump(Target, False)
            else
              AgentRest(B);
          end
          else if S.CurrentPlanet <> nil then
            R.OrderLanding(S.CurrentPlanet, False)
          else if S.DockedTo = nil then
            R.OrderFollowShip(S, fmFollowNear, False);
        end;
      end;
  end;
end;

function OpParam(Index, Value: Integer): Integer;
begin
  if Index in [0..21] then
  begin
    State.Params[Index] := Value;
    Exit(1);
  end;
  Result := 0;
  if (Index = -1) or (Index = -2) then
  begin
    Result := Ord(State.ParamsDone[-Index - 1]);
    State.ParamsDone[-Index - 1] := True;
  end;
end;

function OpMode(Mode: Integer): Integer;
var
  Career: TRangerCareer;
begin
  State.Operatives := Mode <> 0;
  if State.Operatives and (Galaxy <> nil) then
    for Career := Low(TRangerCareer) to High(TRangerCareer) do
      if not IsOperative(TShip(Galaxy.EminentCareerShips[Career])) then
        Galaxy.EminentCareerShips[Career] := nil;
  if State.OpOn then
    Result := 29
  else
    Result := -1;
end;

function OpEminent(Index: Integer; S: TShip): Boolean;
begin
  Result := (Galaxy <> nil) and (Index in [0..2]) and ((S = nil) or IsOperative(S));
  if Result then
    Galaxy.EminentCareerShips[TRangerCareer(Index)] := S;
end;

function OpTitlePick(Index, Minimum, Margin: Integer): TShip;
var
  I, Score, Best, Current: Integer;
  S, Old: TShip;
  Found: Boolean;
begin
  Result := nil;
  if (Galaxy = nil) or not (Index in [0, 1]) then
    Exit;
  Old := TShip(Galaxy.EminentCareerShips[TRangerCareer(Index)]);
  Current := 0;
  Best := 0;
  Found := False;
  for I := 0 to Galaxy.Rangers.Count - 1 do
  begin
    S := Galaxy.Rangers[I];
    if not IsOperative(S) or (S.ScriptShip = nil) then
      Continue;
    Score := Integer(TScriptShip(S.ScriptShip).Data[3]);
    if Index = 0 then
      Score := Score mod 1000
    else
      Score := Score div 1000;
    if S = Old then
    begin
      Current := Score;
      Found := True;
    end;
    if Score > Best then
    begin
      Best := Score;
      Result := S;
    end;
  end;
  if (Result = Old) or (not Found and (Best < Minimum)) or (Found and (Best < Current + Margin)) then
    Result := nil;
end;

function OpRanks: Integer;
var
  I: Integer;
  R: TRanger;
begin
  Result := 0;
  if Galaxy = nil then
    Exit;
  for I := 0 to Galaxy.Rangers.Count - 1 do
  begin
    R := Galaxy.Rangers[I];
    if not IsOperative(R) then
      Continue;
    if R.Rank < 7 then
      R.TryPromoteRank;
    {$IFDEF NATIVE_PROTECTORATE_RANKS}
    ProtRanksSet(R.Id, R.Rank);
    {$ENDIF}
    Inc(Result);
  end;
end;

function HullKind(Index: Integer): Integer;
var
  I: Integer;
  Tag: WideString;
begin
  if Index in [101..107] then
  begin
    Tag := 'ProtHull' + IntToStr(8900 + Index);
    for I := 0 to High(HullSeriesDefinitions) do
      if HullSeriesDefinitions[I].SystemName = Tag then
        Exit(I);
    Exit(-1);
  end;
  if not (Index in [1..7]) then
    Index := 0;
  State.HullKind := Index;
  Result := Index;
end;

function ProtectorateKeepFlagship(Ship: TObject): Boolean;
begin
  Result := State.FleetOn and IsOurs(TShip(Ship));
end;

function ProtectorateHullSeries(Buyer, Location: TObject; HullType: THullType; out Series: Integer): Boolean;
var
  Kind, Roll: Integer;
  S: TShip;
  Key: WideString;
begin
  Result := False;
  if not State.HullOn then
    Exit;
  Kind := State.HullKind;
  S := TShip(Buyer);
  if (Kind = 0) and (Location <> nil) and (S <> nil) then
  begin
    Key := S.TypeNameOverrideKey;
    if Key = 'ProtWarrior' then Kind := 1
    else if Key = 'ProtOPGarrison' then Kind := 2
    else if Key = 'ProtISRaider' then Kind := 3
    else if Key = 'ProtFleetT' then Kind := 5
    else if Key = 'ProtFleetL' then Kind := 6
    else if Key = 'ProtFleetE' then Kind := 7
    else if Key = 'ProtOperative' then Kind := -1;
    if (Kind > 0) and (S.Hull <> nil) and (S.Hull.SpecialModuleIndex <> 0) then
      Kind := -1;
    if Kind < 0 then
    begin
      if Location is TPlanet then
        Exit;
      Series := -1;
      Exit(True);
    end;
    if (Kind = 0) and (S = GetPlayer) and
        (((Location is TPlanet) and (TPlanet(Location).OwnerId <= oiGaal) and Owned(TPlanet(Location).CurrentStar)) or
        ((Location is TShip) and Owned(TShip(Location).CurrentStar))) then
      case HullType of
        htRanger:
          if (Location is TPlanet) and (State.Params[21] > 0) and
              (RandomBetween(1, 100) <= State.Params[21]) then
            Kind := 4;
        htWarrior:
        begin
          Roll := RandomBetween(0, 99);
          Kind := 1 + Ord(Roll >= 50) + Ord(Roll >= 80);
        end;
        htTransport..htDiplomat: Kind := Ord(HullType) + 2;
      end;
  end;
  if Kind > 0 then
  begin
    Series := HullKind(100 + Kind);
    Result := True;
  end;
end;

function Camo(Ship: TShip; Mode: Integer): Integer;
begin
  if Ship = nil then
    Exit(1);
  if Mode < 0 then
  begin
    if Ship.ChameleonActive then
      Exit(Ord(Ship.ChameleonSeries) + 1);
    Exit(0);
  end;
  if (Mode > 3) or ((Mode > 0) and (Ship = GetPlayer)) then
    Exit(-1);
  Ship.ChameleonActive := Mode > 0;
  if Mode > 0 then
    Ship.ChameleonSeries := TDominatorSeries(Mode - 1);
  Result := Mode;
end;

function QuestFail: Integer;
var
  I: Integer;
  Q: PQuest;
begin
  if (Galaxy = nil) or (GetPlayer = nil) then
    Exit(-1);
  Result := 0;
  if GetPlayer.Quests = nil then
    Exit;
  for I := 0 to GetPlayer.Quests.Count - 1 do
  begin
    Q := GetPlayer.Quests[I];
    if Q.Planet = nil then
      Continue;
    if Q.QuestType >= qtDefendSystem then
      Q.QuestType := qtPlanetQuest;
    Q.DeadlineTurn := Galaxy.CurrentTurn;
    Q.Successful := False;
    Inc(Result);
  end;
  if Result > 0 then
    GetPlayer.ProcessQuestTimersAndOutcomes;
end;

function AwardMedal: Integer;
var
  N: Integer;
begin
  if GetPlayer = nil then
    Exit(-1);
  N := 0;
  if GetPlayer.AwardIds <> nil then
    N := GetPlayer.AwardIds.Count;
  GetPlayer.AwardRandomMedal;
  if (GetPlayer.AwardIds <> nil) and (GetPlayer.AwardIds.Count > N) then
    Exit(PtrInt(GetPlayer.AwardIds.Last));
  Result := -2;
end;

function ClanLeave: Integer;
begin
  if GetPlayer = nil then
    Exit(-1);
  Result := Ord(GetPlayer.PirateClanReal);
  GetPlayer.PirateClanReal := False;
end;

function InvestOff(Mask: Integer): Integer;
var
  Project: TCoalitionProject;
begin
  if (GetPlayer = nil) or (Galaxy = nil) then
    Exit(-1);
  Result := 0;
  for Project := Low(TCoalitionProject) to High(TCoalitionProject) do
    if (Mask and (1 shl Ord(Project)) <> 0) and (GetPlayer.StationServiceLastUseTurns[Project] < Galaxy.CurrentTurn) then
    begin
      GetPlayer.StationServiceLastUseTurns[Project] := Galaxy.CurrentTurn;
      Inc(Result);
    end;
end;

function ProgOff: Integer;
var
  ProgramId: TProgramIndex;
begin
  if (GetPlayer = nil) or (Galaxy = nil) then
    Exit(-1);
  Result := 0;
  for ProgramId := Low(TProgramIndex) to High(TProgramIndex) do
  begin
    Inc(Result, Max(0, GetPlayer.ProgramRewardStocks[ProgramId]));
    GetPlayer.ProgramRewardStocks[ProgramId] := 0;
  end;
  GetPlayer.LastDominatorProgramRewardTurn := Galaxy.CurrentTurn;
  GetPlayer.DestroyedDominatorHullMass := 0;
end;

function TerronLock(Mode: Integer): Integer;
begin
  if Galaxy = nil then
    Exit(-2);
  if (Mode > 0) and (Galaxy.TerronWeaponLockTurn = 0) then
    Galaxy.TerronWeaponLockTurn := -1
  else if (Mode <= 0) and (Galaxy.TerronWeaponLockTurn = -1) then
    Galaxy.TerronWeaponLockTurn := 0;
  Result := Galaxy.TerronWeaponLockTurn;
end;

function FriendlyStation(S: TShip): Boolean;
var
  Key: WideString;
begin
  if (S = nil) or not (S.TypeId in [rstRangerCenter..rstCustomStation]) then
    Exit(False);
  Key := StateText(S);
  if Key <> '' then
    Exit((Key = 'Protectorate') or (Pos('SubFactionProtectorate', Key) = 1) or (Pos('SubFactionProtCiv', Key) = 1));
  Result := ((S.TypeId in [rstBusinessCenter, rstMedicalBase]) or
      (S.TypeNameOverrideKey = 'TC') or (S.TypeNameOverrideKey = 'TC_licensed')) and
      not MercHQ(S) and (Pos('MB', S.TypeNameOverrideKey) <> 1) and Owned(S.CurrentStar);
end;

function ProtectorateProtectsStation(Station, Ranger: TObject): Boolean;
begin
  Result := State.StationRelationsOn and (Ranger <> nil) and (Ranger = GetPlayer) and FriendlyStation(TShip(Station));
end;

function StationRelations: Integer;
var
  I, J, Index: Integer;
  Star: TStar;
  S: TShip;
  Base: Byte;
begin
  Result := 0;
  State.StationRelationsOn := True;
  if (Galaxy = nil) or (GetPlayer = nil) or (GetPlayer.PilotRace > oiGaal) then
    Exit;
  Index := Galaxy.Rangers.IndexOf(GetPlayer);
  if Index < 0 then
    Exit;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if not Owned(Star) then
      Continue;
    for J := 0 to Star.Ships.Count - 1 do
    begin
      S := Star.Ships[J];
      if not FriendlyStation(S) or (S.PilotRace > oiGaal) or (S.EnemyShip = GetPlayer) or
          (S.RangerRelations = nil) or (S.RangerRelations.Count <= Index) then
        Continue;
      Base := OwnerRelations[S.PilotRace, GetPlayer.PilotRace];
      if PtrUInt(S.RangerRelations[Index]) < Base then
      begin
        S.RangerRelations[Index] := Pointer(PtrUInt(Base));
        Inc(Result);
      end;
    end;
  end;
end;

function ProtectorateMercenary(Victim: TObject): Boolean;
begin
  Result := State.MercKill and (Victim <> nil) and (MercGroup(TShip(Victim)) >= 2);
end;

function ProtectorateMercHooks: Boolean;
begin
  Result := State.MercHooks;
end;

threadvar
  RunningTruceTurn: Boolean;

procedure ProtectorateTruceTurn(Ship: TObject);
begin
  if not State.MercHooks then
    TShip(Ship).NextDay
  else if not RunningTruceTurn then
  begin
    RunningTruceTurn := True;
    try
      TShip(Ship).NextDay;
    finally
      RunningTruceTurn := False;
    end;
  end;
end;

// Pirate capture discards the garrison. Defenders still listed in a star
// remain live, but scripts must release any others and their carried items.
procedure ProtectorateUnbindDefenders(Planet: TObject);
var
  I: Integer;
  S: TShip;

  procedure ReleaseItems(Items: TObjectList);
  var
    J: Integer;
    Item: TItem;
    Binding: TScriptItem;
  begin
    if Items = nil then
      Exit;
    for J := 0 to Items.Count - 1 do
    begin
      Item := Items[J];
      if (Item = nil) or (Item.ScriptItem = nil) then
        Continue;
      Binding := TScriptItem(Item.ScriptItem);
      if Binding.Item = Item then
        Binding.Item := nil;
      Item.ScriptItem := nil;
    end;
  end;

begin
  if not State.MercHooks then
    Exit;
  for I := 0 to TPlanet(Planet).Warriors.Count - 1 do
  begin
    S := TPlanet(Planet).Warriors[I];
    if not IsLiveGameObject(S) or
        ((S.CurrentStar <> nil) and (S.CurrentStar.Ships.IndexOf(S) >= 0)) or
        ((S.CurrentPlanet <> nil) and (S.CurrentPlanet.CurrentStar <> nil) and
        (S.CurrentPlanet.CurrentStar.Ships.IndexOf(S) >= 0)) then
      Continue;
    ReleaseItems(S.Inventory);
    ReleaseItems(S.Artefacts);
    ReleaseItems(S.GuaranteedDeathDropItems);
    if (S.ScriptShip <> nil) and (TScriptShip(S.ScriptShip).Script <> nil) then
      TScriptShip(S.ScriptShip).Script.UnbindShip(S);
  end;
end;

function KillTeam(S: TShip): Integer;
begin
  if Party(S) then
    Exit(2);
  case S.CurrentStanding of
    ssCoalitionMilitary..ssCoalitionPassive: Result := 3;
    ssPiratePassive..ssPirateMilitary: Result := 4;
  else
    Result := 0;
  end;
end;

function HasProtectoratePlanet(Star: TStar): Boolean;
var
  I: Integer;
  Planet: TPlanet;
begin
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if (Planet.OwnerId <= oiGaal) and (Pos('Protectorate', Planet.CustomFaction) > 0) then
      Exit(True);
  end;
  Result := False;
end;

function ProtectorateArmadaStar(Star: TObject): Boolean;
begin
  Result := ProtectorateNewsReady and (CurrentScript <> nil) and
      (Pos('Mod_EvoArmada', CurrentScript.ScriptFileName) > 0) and
      (Owned(TStar(Star)) or HasProtectoratePlanet(TStar(Star)));
end;

function ProtectorateControlStanding(Ship: TObject; Standing: TShipStanding): TShipStanding;
begin
  if State.Offensives and (Standing = ssNeutral) and (MercGroup(TShip(Ship)) >= 2) then
    Result := ssUnaligned
  else
    Result := Standing;
end;

procedure RememberRetreat(Star: TStar);
var
  I, Index: Integer;
begin
  Index := State.RetreatCount;
  for I := 0 to State.RetreatCount - 1 do
    if State.Retreats[I].Star = Star then
    begin
      Index := I;
      Break;
    end;
  if Index = Length(State.Retreats) then
  begin
    for I := 1 to High(State.Retreats) do
      State.Retreats[I - 1] := State.Retreats[I];
    Dec(Index);
  end
  else if Index = State.RetreatCount then
    Inc(State.RetreatCount);
  State.Retreats[Index].Star := Star;
  State.Retreats[Index].Turn := Galaxy.CurrentTurn;
end;

function RecentRetreat(Star: TStar): Boolean;
var
  I: Integer;
begin
  for I := 0 to State.RetreatCount - 1 do
    if State.Retreats[I].Star = Star then
      Exit((Galaxy.CurrentTurn >= State.Retreats[I].Turn) and (Galaxy.CurrentTurn - State.Retreats[I].Turn <= 1));
  Result := False;
end;

// ProtOffInit wraps GetControlPresence. Its final adjustments also apply to
// the script query in Ranks.dll, after the engine has resolved ties.
procedure ProtectorateControlPresence(Star: TObject; var Coalition, Dominators, Pirates, Custom: Boolean);
var
  Target: TStar;
  Ship: TShip;
  I, Holders: Integer;
  HasBase, HasMember: Boolean;
begin
  if not State.Offensives then
    Exit;
  Target := TStar(Star);
  if (Target.Status.HostileFaction = 'Protectorate') and (Coalition or Pirates) then
  begin
    Holders := StarHolders(Target);
    Coalition := Coalition and (Holders and 2 <> 0);
    Pirates := Pirates and (Holders and 8 <> 0);
  end;
  if Custom and Pirates and not Dominators and not Coalition and RecentRetreat(Target)
      and (StarHolders(Target) and $1E = 8) then
    Custom := False;
  if Pirates and ProtectorateBlocksRaid(Target) then
    Pirates := False;
  if (State.Mode = 1) and (Target.Status.HostileFaction = '') then
  begin
    if Pirates and not Dominators and (Target.ControlFaction = sfDominators)
        and (Galaxy.CoalitionDefeatedTurn <> 0) and (StarHolders(Target) and 8 = 0) then
      for I := 0 to Target.Ships.Count - 1 do
      begin
        Ship := Target.Ships[I];
        if not Ship.InHyperspace and ((Ship = GetPlayer) or IsOurs(Ship)) then
        begin
          Pirates := False;
          Break;
        end;
      end;
    if not Pirates and (Target.ControlFaction = sfPirates) and not Owned(Target) then
    begin
      HasBase := False;
      HasMember := False;
      for I := 0 to Target.Ships.Count - 1 do
      begin
        Ship := Target.Ships[I];
        if Ship.InHyperspace then
          Continue;
        if Ship.TypeId = rstPirateBase then
          HasBase := True
        else if (Ship = GetPlayer) or (IsOurs(Ship) and (Ship.CurrentPlanet = nil) and (Ship.DockedTo = nil)) then
          HasMember := True;
        if HasBase and HasMember then
        begin
          Pirates := True;
          Break;
        end;
      end;
    end;
  end;
  if Custom and (Target.Status.HostileFaction <> 'Protectorate') and not HasProtectoratePlanet(Target) then
  begin
    HasMember := False;
    for I := 0 to Target.Ships.Count - 1 do
    begin
      Ship := Target.Ships[I];
      if Ship.InHyperspace or not IsOurs(Ship) then
        Continue;
      if Ship.TypeId = stWarrior then
        Exit;
      HasMember := True;
    end;
    if HasMember then
      Custom := False;
  end;
end;

function BattleIndex(Star: TStar): Integer;
var
  I: Integer;
begin
  for I := 0 to High(State.Battles) do
    if State.Battles[I].Star = Star then
      Exit(I);
  Result := -1;
end;

procedure ProtectorateRecordKill(Killer, Victim: TObject);
var
  S, V: TShip;
  Star: TStar;
  I, J, Team: Integer;
  Field: TStarFaction;
begin
  if (Killer = Victim) or (Killer = nil) or (Victim = nil) then
    Exit;
  S := TShip(Killer);
  V := TShip(Victim);
  Star := V.CurrentStar;
  if (Star = nil) or not (S.TypeId in [stRanger..stWarrior])
      or (V.CurrentStanding = ssCustom) or (V.TypeId > stWarrior) then
    Exit;
  if V.TypeId = stKling then
    Field := sfDominators
  else if (V.OwnerId = oiPirate) and (V.TypeId <> stTransport) then
    Field := sfPirates
  else if V.OwnerId <= oiGaal then
    Field := sfCoalition
  else
    Exit;
  Team := KillTeam(S);
  if Team = 0 then
    Exit;
  State.KillRecorded := True;
  I := BattleIndex(Star);
  if I < 0 then
  begin
    I := 0;
    for J := 0 to High(State.Battles) do
      if State.Battles[J].Star = nil then
      begin
        I := J;
        Break;
      end
      else if State.Battles[J].Turn < State.Battles[I].Turn then
        I := J;
  end;
  with State.Battles[I] do
  begin
    if (State.Battles[I].Star <> V.CurrentStar) or (Galaxy.CurrentTurn - Turn > 40) then
      FillChar(Totals, SizeOf(Totals), 0);
    State.Battles[I].Star := V.CurrentStar;
    Turn := Galaxy.CurrentTurn;
    if Totals[Field, Team] < High(Word) then
      Inc(Totals[Field, Team]);
  end;
end;

function Kill(Mode: Integer; Star: TStar; Field: Integer; Ceremony: Boolean = False): Integer;
var
  I, Team, Index: Integer;
  S: TNormalShip;
begin
  Result := 0;
  if Mode = 0 then
  begin
    State.KillContribution := 0;
    State.ControlCount := 0;
    State.RetreatCount := 0;
    FillChar(State.LastControl, SizeOf(State.LastControl), 0);
    FillChar(State.Battles, SizeOf(State.Battles), 0);
    Exit(1);
  end;
  if Mode = 5 then
  begin
    State.KillContribution := Field;
    Exit(Field);
  end;
  if Mode = 1 then
  begin
    if (Star <> nil) and (Galaxy <> nil) then
      for I := 0 to State.ControlCount - 1 do
        if (State.LastControl[I].Star = Star) and (Galaxy.CurrentTurn >= State.LastControl[I].Turn) and
            (Galaxy.CurrentTurn - State.LastControl[I].Turn <= 1) then
          Exit(State.LastControl[I].ResultCode);
    Exit(-1);
  end;
  if (Star = nil) or not (Mode in [2, 3, 4, 6]) or ((Mode <> 6) and not (Field in [0..2])) then
    Exit;
  if Mode = 6 then
    RememberRetreat(Star);
  Index := BattleIndex(Star);
  if Index >= 0 then
    with State.Battles[Index] do
      if Mode = 6 then
        State.Battles[Index].Star := nil
      else if (Galaxy.CurrentTurn - Turn <= 40) and ((Totals[TStarFaction(Field), 2] <> 0) or
          (Totals[TStarFaction(Field), 3] <> 0) or (Totals[TStarFaction(Field), 4] <> 0)) then
        Exit(Totals[TStarFaction(Field), Mode]);
  // Existing saves can reach a liberation before the first recorded kill.
  for I := 0 to Star.Ships.Count - 1 do
  begin
    if not (TObject(Star.Ships[I]) is TNormalShip) then
      Continue;
    S := TNormalShip(Star.Ships[I]);
    if not (S.TypeId in [stRanger..stWarrior]) then
      Continue;
    Team := KillTeam(S);
    if (Mode = 6) and (Team = 2) then
    begin
      S.CurrentSystemKills := Default(TSystemKillCounts);
      if S <> GetPlayer then
        S.DaysSincePlayerSeen := 0;
    end
    else if (Mode = Team) and not S.InHyperspace then
    begin
      Inc(Result, S.CurrentSystemKills.ByFaction[TStarFaction(Field)]);
      if Ceremony and (S.PendingLiberationCeremonyPlanet <> nil)
          and (S.PendingLiberationCeremonyPlanet.CurrentStar = Star) then
        Inc(Result, Max(0, S.PendingLiberationContribution));
    end;
  end;
  if Mode = 6 then
    Result := 1;
end;

function ProtectorateLiberated(Star: TObject; Previous: TStarFaction): Boolean;
var
  Target: TStar;
  I, Index, Sector: Integer;
begin
  Result := False;
  if (Star = nil) or (State.Mode <> 1) then
    Exit;
  Target := TStar(Star);
  Index := State.ControlCount;
  for I := 0 to State.ControlCount - 1 do
    if State.LastControl[I].Star = Target then
    begin
      if State.KillRecorded and (State.LastControl[I].Turn = Galaxy.CurrentTurn) then
        Exit(State.LastControl[I].ResultCode <> 0);
      Index := I;
      Break;
    end;
  Sector := 0;
  if Target.Constellation <> nil then
    Sector := Target.Constellation.Id;
  Result := (Target.Status.HostileFaction = '') and (Sector <> 20)
      and ((State.KillContribution = 0) or (State.KillContribution = Sector))
      and (Kill(2, Target, Ord(Previous), True) > Kill(3, Target, Ord(Previous), True))
      and (StarHolders(Target) < 32);
  I := BattleIndex(Target);
  if I >= 0 then
    State.Battles[I].Star := nil;
  if Index = Length(State.LastControl) then
  begin
    for I := 1 to High(State.LastControl) do
      State.LastControl[I - 1] := State.LastControl[I];
    Dec(Index);
  end
  else if Index = State.ControlCount then
    Inc(State.ControlCount);
  State.LastControl[Index].Star := Target;
  State.LastControl[Index].Turn := Galaxy.CurrentTurn;
  State.LastControl[Index].ResultCode := Ord(Result);
end;

procedure ProtDom(av: array of TVarEC; Code: TCodeEC);
var
  I, Mode: Integer;
  S: TShip;
  Star, Destination: TStar;
begin
  Mode := av[1].GetInt;
  if Mode = 0 then
  begin
    Star := StarArg(av[2]);
    av[0].SetInt(Ord((Star <> nil) and (Star.Dominion <> nil)));
    Exit;
  end;
  S := ShipArg(av[2]);
  Star := nil;
  if (S <> nil) and (S.TypeId = rstDominion) and (Galaxy <> nil) then
    for I := 0 to Galaxy.Stars.Count - 1 do
      if TStar(Galaxy.Stars[I]).Dominion = S then
      begin
        Star := Galaxy.Stars[I];
        Break;
      end;
  // The original int result also carries a star pointer in lookup mode.
  if Mode = 2 then
  begin
    av[0].SetDword(PtrUInt(Star));
    Exit;
  end;
  Destination := StarArg(av[3]);
  if (Mode <> 1) or (S = nil) or (S.TypeId <> rstDominion) or (Destination = nil) then
    av[0].SetInt(-1)
  else if Star = nil then
    av[0].SetInt(0)
  else if Star = Destination then
    av[0].SetInt(1)
  else if not Owned(Star) then
    av[0].SetInt(2)
  else if Destination.Dominion <> nil then
    av[0].SetInt(3)
  else
  begin
    Star.Dominion := nil;
    Destination.Dominion := S;
    av[0].SetInt(4);
  end;
end;

function TerritoryMode(Value: Integer): Integer;
begin
  Result := Value;
  if Value < 0 then
  begin
    Result := Ord(ProtectorateSaveEmblem) + Ord(State.Count <> 0) * 2
        + Ord(ResetProtectorateNewsMute) * 4 + Ord(State.Operatives) * 8;
    State.Count := 0;
    State.TypeCount := 0;
    State.Mode := 0;
    State.Operatives := False;
    State.ClanPeace := False;
    State.StationRelationsOn := False;
    State.AltOwn := 0;
    State.StationAttacks := 0;
    State.NoStations := False;
    ProtectorateSaveEmblem := False;
    Kill(0, nil, 0);
  end
  else
    State.Mode := Value;
end;

procedure ProtAwardMedal(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(AwardMedal);
end;

procedure ProtGroupInfo(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(GroupInfo(av[1].GetInt, av[2].GetInt));
end;

procedure ProtMapInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.MapOn := True;
  av[0].SetInt(7);
end;

procedure ProtMapVersion(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(25);
end;

procedure ProtOffAdd(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(OffAdd(av[1].GetInt, ShipArg(av[2]))));
end;

procedure ProtOffInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.Offensives := True;
  av[0].SetInt(63);
end;

procedure ProtOffNew(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(OffNew(StarArg(av[1]), StarArg(av[2])));
end;

procedure ProtOffShips(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(OffShips(av[1].GetInt));
end;

procedure ProtOffStart(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(OffStart(av[1].GetInt, av[2].GetInt)));
end;

procedure ProtQuestsFail(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(QuestFail);
end;

procedure ProtRelInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.RelationsInitialized := True;
  State.RelationsOn := not State.RelationsDisabled;
  av[0].SetInt(2);
end;

procedure ProtRelSet(av: array of TVarEC; Code: TCodeEC);
begin
  State.RelationsDisabled := av[1].GetInt = 0;
  State.RelationsOn := State.RelationsInitialized and not State.RelationsDisabled;
  if av[2].GetInt in [0..100] then
    State.MercRelation := av[2].GetInt;
  if State.RelationsInitialized then
    av[0].SetInt(2)
  else
    av[0].SetInt(-1);
end;

procedure ProtClanPeace(av: array of TVarEC; Code: TCodeEC);
begin
  State.ClanPeace := av[1].GetInt <> 0;
  av[0].SetInt(2);
end;

procedure ProtTruceSweep(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(TruceSweep(av[1].GetInt));
end;

procedure ProtShipStrength(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ShipStrength(ShipArg(av[1])));
end;

procedure ProtShotArm(av: array of TVarEC; Code: TCodeEC);
begin
  State.ShotArmed := State.ShotInitialized and (av[1].GetInt <> 0);
  State.ShotX := av[2].GetInt;
  State.ShotY := av[3].GetInt;
  av[0].SetInt(State.ShotCount);
end;

procedure ProtShotInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.ShotInitialized := True;
  av[0].SetInt(3);
end;

procedure ProtStarStrength(av: array of TVarEC; Code: TCodeEC);
var
  P: TPower;
begin
  if av[2].GetInt in [0..3] then
    av[0].SetInt(StarPower(StarArg(av[1]), 1 shl av[2].GetInt, P, True))
  else
    av[0].SetInt(0);
end;

procedure ProtPwBegin(av: array of TVarEC; Code: TCodeEC);
begin
  ClearPower(av[3].GetInt);
  StarPower(StarArg(av[1]), av[2].GetInt, State.Power[1], False);
  av[0].SetInt(State.Power[1].Count);
end;

procedure ProtPwAdd(av: array of TVarEC; Code: TCodeEC);
begin
  AddPower(State.Power[0], ShipArg(av[1]));
  av[0].SetInt(PwChance);
end;

procedure ProtPwStar(av: array of TVarEC; Code: TCodeEC);
var
  P: TPower;
begin
  P := Default(TPower);
  StarPower(StarArg(av[1]), av[2].GetInt, P, False);
  av[0].SetInt(PwUnits(P));
end;

procedure ProtPwClear(av: array of TVarEC; Code: TCodeEC);
begin
  ClearPower(av[1].GetInt);
  av[0].SetInt(1);
end;

procedure ProtPwAddTo(av: array of TVarEC; Code: TCodeEC);
begin
  AddPower(State.Power[Ord(av[2].GetInt <> 0)], ShipArg(av[1]));
  av[0].SetInt(PwChance);
end;

procedure ProtPwUnits(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(PwUnits(State.Power[Ord(av[1].GetInt <> 0)]));
end;

procedure ProtPwRatio(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(PwRatio(ShipArg(av[1]), ShipArg(av[2])));
end;

procedure ProtPwChance(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(PwChance);
end;

procedure ProtTerrHasDll(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(HasTerritory(av[1].GetInt)));
end;

procedure ProtTerrMode(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(TerritoryMode(av[1].GetInt));
end;

procedure ProtTerrName(av: array of TVarEC; Code: TCodeEC);
begin
  State.MapName := Copy(av[1].GetString, 1, 63);
  av[0].SetInt(Length(State.MapName));
end;

procedure ProtTerrSet(av: array of TVarEC; Code: TCodeEC);
begin
  EnableProtectorateItemFilter;
  av[0].SetInt(SetTerritory(av[1].GetString));
end;

procedure ProtTypeClear(av: array of TVarEC; Code: TCodeEC);
begin
  State.TypeCount := 0;
  av[0].SetInt(0);
end;

procedure ProtX28(av: array of TVarEC; Code: TCodeEC);
begin
  State.X28 := True;
  av[0].SetInt(56);
end;

procedure ProtTypeInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.TypesOn := True;
  av[0].SetInt(11);
end;

procedure ProtTypeSet(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(SetType(av[1].GetInt, av[2].GetInt));
end;

procedure ProtOpInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.OpOn := True;
  av[0].SetInt(29);
end;

procedure ProtOpMode(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(OpMode(av[1].GetInt));
end;

procedure ProtOpEminent(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(OpEminent(av[1].GetInt, ShipArg(av[2]))));
end;

procedure ProtOpParam(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(OpParam(av[1].GetInt, av[2].GetInt));
end;

procedure ProtOpTitlePick(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(OpTitlePick(av[1].GetInt, av[2].GetInt, av[3].GetInt)));
end;

procedure ProtOpRanks(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(OpRanks);
end;

function ProtectorateFlagshipExcluded(Star: TObject): Boolean;
var
  I: Integer;
  P: TPlanet;
begin
  Result := False;
  if not State.FleetOn then
    Exit;
  for I := 0 to TStar(Star).Planets.Count - 1 do
  begin
    P := TStar(Star).Planets[I];
    if (P.OwnerId <= oiGaal) and ProtectorateBlocksDispatch(P) then
      Exit(True);
  end;
end;

procedure RehomeFlagships;
var
  I, J, Count: Integer;
  P: TPlanet;
  Warrior: TWarrior;
  Roster: array[0..63] of TWarrior;
begin
  if Galaxy.Planets = nil then
    Exit;
  for I := 0 to Galaxy.Planets.Count - 1 do
  begin
    P := Galaxy.Planets[I];
    if (P.OwnerId > oiGaal) or (P.Warriors = nil) or not ProtectorateBlocksDispatch(P) then
      Continue;
    // Reassignment moves ships between rosters as we iterate.
    Count := Min(P.Warriors.Count, Length(Roster));
    for J := 0 to Count - 1 do
      Roster[J] := P.Warriors[J];
    for J := 0 to Count - 1 do
    begin
      Warrior := Roster[J];
      if (Warrior is TWarrior) and (Warrior.TypeId = stWarrior) and (Warrior.WarriorType = wtFlagship)
          and (Warrior.ScriptShip = nil) and (Warrior.HomePlanet <> nil) then
      begin
        Warrior.ReassignFlagshipHomePlanet;
        ArmyLand(Warrior);
      end;
    end;
  end;
end;

procedure ProtFleetInit(av: array of TVarEC; Code: TCodeEC);
var
  I, J: Integer;
  Star: TStar;
  S: TShip;
begin
  av[0].SetInt(10);
  if State.FleetOn then
    Exit;
  State.FleetOn := True;
  State.X28 := True;
  if (Galaxy <> nil) and (Galaxy.Stars <> nil) then
  begin
    RehomeFlagships;
    for I := 0 to Galaxy.Stars.Count - 1 do
    begin
      Star := Galaxy.Stars[I];
      for J := 0 to Star.Ships.Count - 1 do
      begin
        S := Star.Ships[J];
        if IsOurs(S.EnemyShip) and IsOurs(S) then
          S.EnemyShip := nil;
      end;
    end;
  end;
end;

procedure ProtFleetPick(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(FleetPick(av[1].GetInt, av[2].GetInt)));
end;

procedure ProtFleetAdopt(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(FindTransport(0, 2)));
end;

procedure ProtArmyPlan(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ArmyPlan(av[1].GetInt, av[2].GetInt, av[3].GetInt, av[4].GetInt, av[5].GetInt));
end;

procedure ProtArmyPlanStar(av: array of TVarEC; Code: TCodeEC);
begin
  if ValidPlan(av[1].GetInt) then
    av[0].SetDword(PtrUInt(State.Plans[av[1].GetInt].Star))
  else
    av[0].SetDword(0);
end;

procedure ProtArmyPlanNeed(av: array of TVarEC; Code: TCodeEC);
begin
  if ValidPlan(av[1].GetInt) then
    av[0].SetInt(State.Plans[av[1].GetInt].Wanted - State.Plans[av[1].GetInt].Present)
  else
    av[0].SetInt(0);
end;

procedure ProtArmyPlanAdj(av: array of TVarEC; Code: TCodeEC);
begin
  if ValidPlan(av[1].GetInt) then
  begin
    Inc(State.Plans[av[1].GetInt].Present, av[2].GetInt);
    av[0].SetInt(State.Plans[av[1].GetInt].Present);
  end
  else
    av[0].SetInt(0);
end;

procedure ProtArmyPlanDest(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(PlanDest(av[1].GetInt));
end;

procedure ProtArmyPlanPlanet(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(PlanPlanet(av[1].GetInt)));
end;

procedure ProtArmyFree(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(ArmyFree(ShipArg(av[1]))));
end;

procedure ProtArmyStray(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(ArmyStray(av[1].GetInt)));
end;

procedure ProtArmyLand(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(ArmyLand(ShipArg(av[1]))));
end;

procedure ProtGhostFix(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(FixGhosts(av[1].GetInt));
end;

procedure ProtRenKit(av: array of TVarEC; Code: TCodeEC);
begin
  // The shipped export is retained for compatibility and returns zero.
  av[0].SetInt(0);
end;

procedure ProtFrontDist(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(FrontDistance(StarArg(av[1])));
end;

procedure ProtCivStray(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(FindTransport(av[1].GetInt, 0)));
end;

procedure ProtCivGuest(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(FindTransport(av[1].GetInt, 1)));
end;

procedure ProtCivAway(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(CivAway(ShipArg(av[1]))));
end;

procedure ProtCivClear(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(CivClear(ShipArg(av[1]))));
end;

procedure ProtCivKick(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Ord(CivKick(ShipArg(av[1]))));
end;

procedure ProtFleetShopDaily(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(FleetShopDaily);
end;

procedure ProtHullInit(av: array of TVarEC; Code: TCodeEC);
begin
  State.HullOn := True;
  av[0].SetInt(5);
end;

procedure ProtHullKind(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(HullKind(av[1].GetInt));
end;

procedure ProtAltAdd(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(SetAltKeys(av[1].GetString, False, True));
end;

procedure ProtAltOn(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(AltOn(av[1].GetInt));
end;

procedure ProtAltOwn(av: array of TVarEC; Code: TCodeEC);
begin
  State.AltOwn := 0;
  if av[1].GetInt in [1..9] then
    State.AltOwn := av[1].GetInt;
  if State.AltOwn <> 0 then
    State.AltInstalled := True;
  av[0].SetInt(State.AltOwn);
end;

procedure ProtProgOff(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ProgOff);
end;

procedure ProtInvestOff(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(InvestOff(av[1].GetInt));
end;

procedure ProtClanLeave(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(ClanLeave);
end;

procedure ProtTerronLock(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(TerronLock(av[1].GetInt));
end;

procedure ProtKellerMortal(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].GetInt >= 0 then
    State.KellerMortal := av[1].GetInt <> 0;
  av[0].SetInt(1);
end;

procedure ProtHQCatch(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].GetInt >= 0 then
    State.HQCatch := av[1].GetInt <> 0;
  av[0].SetInt(1);
end;

procedure ProtCamo(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Camo(ShipArg(av[1]), av[2].GetInt));
end;

procedure ProtMercKill(av: array of TVarEC; Code: TCodeEC);
begin
  // The DLL installs the auxiliary hooks on the first call, even for mode 0.
  State.MercHooks := True;
  if av[1].GetInt >= 0 then
    State.MercKill := av[1].GetInt <> 0;
  av[0].SetInt(3);
end;

procedure ProtStRelFix(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(StationRelations);
end;

procedure ProtWbAtk(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].GetInt >= 0 then
    State.StationAttacks := Min(2, av[1].GetInt);
  State.StationsOn := True;
  av[0].SetInt(State.StationAttacks);
end;

procedure ProtNstMode(av: array of TVarEC; Code: TCodeEC);
begin
  State.StationsOn := True;
  State.NoStations := av[1].GetInt > 0;
  av[0].SetInt(7);
end;

procedure ProtSelfFollow(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].GetInt >= 0 then
    State.SelfFollow := av[1].GetInt <> 0;
  av[0].SetInt(1);
end;

procedure ProtBigOwn(av: array of TVarEC; Code: TCodeEC);
begin
  // Only the DLL's diagnostic ProtBigTest installs the purchase redirect.
  // Normal HQ scripts leave BuyBigWarrior at the requested planet.
  av[0].SetInt(0);
end;

procedure ProtExeOk(av: array of TVarEC; Code: TCodeEC);
begin
  // All calls resolve to native code without an executable build dependency.
  av[0].SetInt(1);
end;

procedure ProtAltCond(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(SetAltKeys(av[1].GetString, True, av[2].GetInt > 0));
end;

procedure ProtCallBlock(av: array of TVarEC; Code: TCodeEC);
begin
  State.CallBlock := av[1].GetInt > 0;
  av[0].SetInt(1);
end;

procedure ProtStarHolders(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(StarHolders(StarArg(av[1])));
end;

procedure ProtMercPick(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetDword(PtrUInt(MercPick(ShipArg(av[1]), StarArg(av[2]), av[3].GetInt, av[4].GetInt)));
end;

procedure ProtKill(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Kill(av[1].GetInt, StarArg(av[2]), av[3].GetInt));
end;

// The DLL shares ProtScore.txt with the score screen across campaigns.
function ScorePath: string;
begin
  Result := UTF8Encode(GetGameUserDirectory + 'ProtScore.txt');
end;

function HasScoreSeed(Seed: Cardinal): Boolean;
var
  I: Integer;
begin
  for I := 0 to State.ScoreCount - 1 do
    if State.ScoreSeeds[I] = Seed then
      Exit(True);
  Result := False;
end;

function AddScoreSeed(Seed: Cardinal): Boolean;
begin
  Result := (Seed <> 0) and (State.ScoreCount < Length(State.ScoreSeeds)) and not HasScoreSeed(Seed);
  if Result then
  begin
    State.ScoreSeeds[State.ScoreCount] := Seed;
    Inc(State.ScoreCount);
  end;
end;

procedure LoadScoreSeeds;
var
  F: THandle;
  Buf: array[0..2048] of AnsiChar;
  I, N: Integer;
  Seed: Cardinal;
begin
  if State.ScoresLoaded then
    Exit;
  State.ScoresLoaded := True;
  F := FileOpen(ScorePath, fmOpenRead or fmShareDenyNone);
  if F = THandle(-1) then
    Exit;
  try
    N := FileRead(F, Buf, High(Buf));
  finally
    FileClose(F);
  end;
  if N <= 0 then
    Exit;
  Buf[N] := #0;
  Seed := 0;
  for I := 0 to N do
    if Buf[I] in ['0'..'9'] then
      Seed := Cardinal(QWord(Seed) * 10 + Ord(Buf[I]) - Ord('0'))
    else
    begin
      AddScoreSeed(Seed);
      Seed := 0;
    end;
end;

function ProtectorateScoreName(Seed: Integer; Race: TOwnerId): WideString;
begin
  if (Seed <> 0) and (LoadNativeScriptLibrary('ShuMercsHQ_Prot') <> 0) then
  begin
    LoadScoreSeeds;
    if HasScoreSeed(Cardinal(Seed)) then
      Exit('Protectorate');
  end;
  Result := OwnerInfo[RaceToOwner(Race)].InternalName;
end;

procedure ProtScoreMark(av: array of TVarEC; Code: TCodeEC);
var
  F: THandle;
  Line: AnsiString;
  Path: string;
begin
  av[0].SetInt(4);
  if (av[1].GetInt <= 0) or (Galaxy = nil) then
    Exit;
  LoadScoreSeeds;
  if not AddScoreSeed(Galaxy.GenerationSeed) then
    Exit;
  Line := UIntToStr(Galaxy.GenerationSeed) + #13#10;
  Path := ScorePath;
  if FileExists(Path) then
    F := FileOpen(Path, fmOpenWrite or fmShareDenyWrite)
  else
    F := FileCreate(Path);
  if F = THandle(-1) then
    Exit;
  try
    if FileSeek(F, Int64(0), fsFromEnd) >= 0 then
      FileWrite(F, Line[1], Length(Line));
  finally
    FileClose(F);
  end;
end;

procedure ProtFire(av: array of TVarEC; Code: TCodeEC);
begin
  av[0].SetInt(Fire(av[1].GetInt));
end;

procedure RegisterProtectorate;
begin
  State.Params := DefaultParams;
  State.MercRelation := 50;
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtAwardMedal', @ProtAwardMedal);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtGroupInfo,int,int', @ProtGroupInfo);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtMapInit', @ProtMapInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtMapVersion', @ProtMapVersion);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOffAdd,int,dword', @ProtOffAdd);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOffInit', @ProtOffInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOffNew,dword,dword', @ProtOffNew);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOffShips,int', @ProtOffShips);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOffStart,int,int', @ProtOffStart);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtQuestsFail', @ProtQuestsFail);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtRelInit', @ProtRelInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtRelSet,int,int', @ProtRelSet);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtClanPeace,int', @ProtClanPeace);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTruceSweep,int', @ProtTruceSweep);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtShipStrength,dword', @ProtShipStrength);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtShotArm,int,int,int', @ProtShotArm);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtShotInit', @ProtShotInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtStarStrength,dword,int', @ProtStarStrength);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwBegin,dword,int,int', @ProtPwBegin);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwAdd,dword', @ProtPwAdd);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwStar,dword,int', @ProtPwStar);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwClear,int', @ProtPwClear);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwAddTo,dword,int', @ProtPwAddTo);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwUnits,int', @ProtPwUnits);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwRatio,dword,dword', @ProtPwRatio);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtPwChance', @ProtPwChance);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTerrHasDll,int', @ProtTerrHasDll);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTerrMode,int', @ProtTerrMode);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTerrName,str', @ProtTerrName);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTerrSet,str', @ProtTerrSet);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTypeClear', @ProtTypeClear);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtX28', @ProtX28);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTypeInit', @ProtTypeInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTypeSet,int,int', @ProtTypeSet);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOpInit', @ProtOpInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOpMode,int', @ProtOpMode);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOpEminent,int,dword', @ProtOpEminent);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOpParam,int,int', @ProtOpParam);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtOpTitlePick,int,int,int', @ProtOpTitlePick);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtOpRanks', @ProtOpRanks);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtFleetInit', @ProtFleetInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtFleetPick,int,int', @ProtFleetPick);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtFleetAdopt', @ProtFleetAdopt);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyPlan,int,int,int,int,int', @ProtArmyPlan);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtArmyPlanStar,int', @ProtArmyPlanStar);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyPlanNeed,int', @ProtArmyPlanNeed);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyPlanAdj,int,int', @ProtArmyPlanAdj);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyPlanDest,int', @ProtArmyPlanDest);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtArmyPlanPlanet,int', @ProtArmyPlanPlanet);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyFree,dword', @ProtArmyFree);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtArmyStray,int', @ProtArmyStray);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtArmyLand,dword', @ProtArmyLand);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtGhostFix,int', @ProtGhostFix);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtRenKit,str,str,str', @ProtRenKit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtFrontDist,dword', @ProtFrontDist);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtCivStray,int', @ProtCivStray);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtCivGuest,int', @ProtCivGuest);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'dword,ProtCivAway,dword', @ProtCivAway);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtCivClear,dword', @ProtCivClear);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtCivKick,dword', @ProtCivKick);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtFleetShopDaily', @ProtFleetShopDaily);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtHullInit', @ProtHullInit);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtHullKind,int', @ProtHullKind);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtAltAdd,str', @ProtAltAdd);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtAltOn,int', @ProtAltOn);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtAltOwn,int', @ProtAltOwn);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtProgOff', @ProtProgOff);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtInvestOff,int', @ProtInvestOff);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtClanLeave', @ProtClanLeave);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtTerronLock,int', @ProtTerronLock);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtKellerMortal,int', @ProtKellerMortal);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtHQCatch,int', @ProtHQCatch);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtCamo,dword,int', @ProtCamo);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtMercKill,int', @ProtMercKill);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtStRelFix', @ProtStRelFix);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtDom,int,dword,dword', @ProtDom);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtWbAtk,int', @ProtWbAtk);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtNstMode,int', @ProtNstMode);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtSelfFollow,int', @ProtSelfFollow);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtBigOwn,int', @ProtBigOwn);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtExeOk', @ProtExeOk);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtAltCond,str,int', @ProtAltCond);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtCallBlock,int', @ProtCallBlock);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtStarHolders,dword', @ProtStarHolders);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtMercPick,dword,dword,int,int', @ProtMercPick);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtKill,int,dword,int', @ProtKill);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtScoreMark,int', @ProtScoreMark);
  RegisterNativeScriptFunction('ShuMercsHQ_Prot', 'int,ProtFire,int', @ProtFire);
  RegisterProtectorateUI;
end;
{$ENDIF}

end.
