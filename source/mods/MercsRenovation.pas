unit MercsRenovation;

{$I GameOptions.inc}
{$LEGACYPC24 OFF}
{$EXCESSPRECISION OFF}
{$DELPHIORDER OFF}

// ShuMercs_Renovation.dll. The original installs hooks on demand. Here the
// game calls these helpers directly, with per-game state armed by the script.
interface

{$IFDEF NATIVE_MERCS_RENOVATION}
procedure RegisterMercsRenovation;
procedure ResetMercsRenovation;

function MercImprovementCost(Cost: Integer): Integer;
function MercDocumentsCost(Cost: Integer): Integer;
function MercTreatmentCost(Cost: Integer): Integer;
function MercStimulantDiscount: Boolean;
function MercRaceLocked: Boolean;
function MercDocumentsDialog: Boolean;
function MercDocumentsFree: Boolean;
procedure MercCheckBail;
function MercMayStore(Flag: Byte): Boolean;
procedure MercAddOwnership(Flag: Byte; var Text: WideString);
procedure MercShipKilled(Killer, Victim: TObject);
procedure MercPlayerDay;
procedure MercMovementStep(Ship: TObject);
function MercRelocating(Ship: TObject): Boolean;
function MercRelay(Ship: TObject): Boolean;
function MercSabotaged(Station: TObject): Boolean;
procedure MercAppendSabotage(Station: TObject; var Text: WideString);
function MercDocking(Station, Visitor: TObject; CanLand: Boolean): Boolean;
function MercHQName(const Name: WideString): WideString;
function MercHQMusic(const Category: WideString; out HQ: WideString): Boolean;
procedure MercHQBackground(var Path: WideString; Secondary: Boolean);
procedure MercLimitCargo(Ship: TObject; var Space: Integer);
procedure MercFaction(Ship: TObject; var Key: WideString);
function MercPlayerType(Ship: TObject): WideString;
function MercPlayerCharacter(Ship: TObject): WideString;
function MercRelationFloor(Source, Target: TObject): Boolean;
function MercSquadEnemy(Source, Target: TObject): Boolean;
function MercSquadMember(Ship: TObject): Boolean;
procedure MercSquadDeath(Ship: TObject; var Key: WideString);
function MercCompanionLabel(Ship: TObject; const Fallback: WideString): WideString;
function MercEmployer(Ship: TObject): Boolean;
function MercEmployerLeaving(Ship: TObject): Boolean;
procedure MercEscortOdds(Source, Target: TObject; var Odds: Double);
procedure MercCheckPickup(Ship, Item: TObject);
{$ENDIF}

implementation

{$IFDEF NATIVE_MERCS_RENOVATION}
uses
  Classes, Math, SysUtils, EC_Expression, GameObjectRegistry, NativeScriptLibrary,
  aConst, aGalaxy, aGalaxyStruct, aShip, aWarrior, aRuins, aRanger, aItem,
  aPlanet, aGroup, aPlayer, aScript, Globals, GlobalsV, GR_Main, fSelectFace, ParameterClass, TextQuestInterface;

const
  RenovationLibrary = 'ShuMercs_Renovation';
  // Saved in the native group seed, just as in the two DLLs.
  RenovationSeed = $52454E48;
  ProtectorateSeed = $50524F54;
  Organization: array[1..3] of WideString = ('RedAxes', 'Atlant', 'Faeyangelion');

type
  TShipRef = record
    Ship: TShip;
    Id: Cardinal;
  end;

  TDropRequest = record
    VictimId, ItemId: Cardinal;
    MinType, MaxType, Level: Integer;
  end;

  TSabotage = record
    StationId: Cardinal;
    EndTurn: Integer;
    Caption: WideString;
  end;

  TForce = record
    Attack, Defense, WeightedRange, Speed: Double;
    Count: Integer;
  end;

  TRelationFloor = record
    Planet: TPlanet;
    Member: TShipRef;
  end;

  TRenovationState = record
    Improvement, Documents, Treatment: Integer;
    DocumentsDialog, FreeDocuments: Boolean;
    BailDay, Releases: Integer;
    BailText, PlayerType: WideString;
    Drop: array[0..7] of TDropRequest;
    DropCount, Watch, LastDay: Integer;
    PreviousStar: TStar;
    Sabotage: array[0..31] of TSabotage;
    SabotageCount: Integer;
    OpenStation, RelayId, MovingHQ: Cardinal;
    Squad: array[0..15] of TShipRef;
    SquadCount, Thefts: Integer;
    Employer, Spy: TShipRef;
    SpyLost: Boolean;
    FloorPlanet: TPlanet;
    Floors: array[0..15] of TRelationFloor;
    FloorCount: Integer;
  end;

  // RenLoadReset clears live missions and discounts. Installed hooks and
  // captions survive until a full campaign reset, as does the RenOp tally.
  TRenovationLibraryState = record
    HQGuard, KitEnabled: Boolean;
    Ownership: array[41..43] of WideString;
    CharacterText, SabotageCaption, SquadCaption, EmployerCaption: WideString;
    Forces: array[Boolean] of TForce;
  end;

var
  State: TRenovationState;
  Installed: TRenovationLibraryState;
  Hooks, TypeHooks: Integer;

procedure ResetMercsRenovation;
begin
  Hooks := 0;
  TypeHooks := 0;
  Installed := Default(TRenovationLibraryState);
  State := Default(TRenovationState);
  State.LastDay := -1;
end;

function ScriptShip(Value: PtrUInt): TShip;
begin
  if IsLiveGameObject(Pointer(Value)) and (TObject(Value) is TShip) then
    Result := TShip(Value)
  else
    Result := nil;
end;

function ScriptPlanet(Value: PtrUInt): TPlanet;
begin
  if IsLiveGameObject(Pointer(Value)) and (TObject(Value) is TPlanet) then
    Result := TPlanet(Value)
  else
    Result := nil;
end;

function ScriptStar(Value: PtrUInt): TStar;
begin
  if (Value <> 0) and (Galaxy <> nil) and (Galaxy.Stars <> nil) and (Galaxy.Stars.IndexOf(Pointer(Value)) >= 0) then
    Result := TStar(Value)
  else
    Result := nil;
end;

function ShipRef(Value: PtrUInt): TShipRef;
begin
  Result.Ship := ScriptShip(Value);
  if Result.Ship <> nil then
    Result.Id := Result.Ship.Id
  else
    Result.Id := 0;
end;

function Matches(const Ref: TShipRef; Ship: TObject): Boolean; inline;
begin
  Result := (Ref.Ship <> nil) and (Ref.Ship = Ship) and (Ref.Ship.Id = Ref.Id);
end;

function PlayerOrganization: Integer;
var
  I: Integer;
  Info: PCustomShipInfo;
  Player: TPlayer;
begin
  Result := 0;
  Player := GetPlayer;
  if (Player = nil) or (Player.CustomShipInfos = nil) then
    Exit;
  for I := 0 to Player.CustomShipInfos.Count - 1 do
  begin
    Info := Player.CustomShipInfos[I];
    if not Info.DeleteQueued and (Length(Info.TypeName) = 17)
        and (Copy(Info.TypeName, 1, 15) = 'ShuMercsRenRank')
        and (Info.TypeName[16] >= '1') and (Info.TypeName[16] <= '3')
        and (Info.TypeName[17] >= '1') and (Info.TypeName[17] <= '4') then
      Exit(Ord(Info.TypeName[16]) - Ord('0'));
  end;
end;

function ShipOrganization(Ship: TShip): Integer;
var
  I: Integer;
begin
  if Ship.ScriptShip <> nil then
    for I := 1 to 3 do
      if TScriptShip(Ship.ScriptShip).StateText = 'SubFaction' + Organization[I] + 'FixedStanding' then
        Exit(I);
  Result := 0;
end;

procedure SF_RenLoadReset(av: array of TVarEC; Code: TCodeEC);
begin
  State := Default(TRenovationState);
  State.LastDay := -1;
  av[0].SetInt(1);
end;

procedure SF_RenDllOn(av: array of TVarEC; Code: TCodeEC);
begin
  State.Improvement := av[1].GetInt;
  State.Documents := av[2].GetInt;
  State.Treatment := av[3].GetInt;
  if not (State.Improvement in [1..90]) then
    State.Improvement := 0;
  if not (State.Documents in [1..90]) then
    State.Documents := 0;
  if not (State.Treatment in [1..100]) then
    State.Treatment := 0;
  Hooks := Hooks or $5000F;
  av[0].SetInt(Hooks);
end;

function Discount(Cost, Percent: Integer): Integer;
begin
  Result := (Int64(Cost) * (100 - Percent)) div 100;
end;

function MercImprovementCost(Cost: Integer): Integer;
begin
  Result := Cost;
  if (State.Improvement > 0) and (Cost > 0) and (PlayerOrganization = 3) then
    Result := Max(Min(10, Cost), Discount(Cost, State.Improvement) div 10 * 10);
end;

function MercDocumentsCost(Cost: Integer): Integer;
begin
  Result := Cost;
  if (State.Documents > 0) and (Cost > 0) and (PlayerOrganization = 1) then
    Result := Discount(Cost, State.Documents);
end;

function MercTreatmentCost(Cost: Integer): Integer;
begin
  Result := Cost;
  if (State.Treatment > 0) and (Cost > 0) and (PlayerOrganization = 2) then
    Result := Discount(Cost, State.Treatment);
end;

function MercStimulantDiscount: Boolean;
begin
  Result := (State.Treatment > 0) and (PlayerOrganization = 2);
end;

function MercRaceLocked: Boolean;
begin
  Result := State.DocumentsDialog or (((State.Improvement > 0) or (State.Documents > 0)) and (PlayerOrganization > 0));
end;

function MercDocumentsDialog: Boolean;
begin
  Result := State.DocumentsDialog;
end;

function MercDocumentsFree: Boolean;
begin
  Result := State.FreeDocuments;
end;

procedure SF_RenDocsWindow(av: array of TVarEC; Code: TCodeEC);
var
  Race: TOwnerId;
  Cost: Integer;
begin
  av[0].SetInt(-2);
  if ((State.Improvement = 0) and (State.Documents = 0)) or (SelectFaceScreen = nil)
      or (GetPlayer = nil) or (RegisteredScreens[CurrentScreenId] = nil) then
    Exit;
  Cost := Max(0, av[1].GetInt);
  SelectFaceScreen.PlayerRace := GetPlayer.PilotRace;
  SelectFaceScreen.CaptainPortraitIndex := GetPlayer.PortraitFaceId;
  SelectFaceScreen.PlayerName := GetPlayer.Name;
  for Race := oiMaloc to oiGaal do
    SelectFaceScreen.NationalityCosts[Race] := Cost;
  SelectFaceScreen.AvailableMoney := GetPlayer.Money;
  SelectFaceScreen.AcceptedCost := 0;
  State.DocumentsDialog := True;
  State.FreeDocuments := Cost = 0;
  try
    if not RunSelectFaceDialog(GetInnermostScreenLoop) then
    begin
      av[0].SetInt(-1);
      Exit;
    end;
    GetPlayer.PortraitFaceId := SelectFaceScreen.CaptainPortraitIndex;
    GetPlayer.Name := SelectFaceScreen.PlayerName;
    LastLoadedPlayerName := GetPlayer.Name;
    av[0].SetInt(Max(0, SelectFaceScreen.AcceptedCost));
  finally
    State.DocumentsDialog := False;
    State.FreeDocuments := False;
  end;
end;

procedure SF_RenBail(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $10;
  av[0].SetInt(State.Releases);
  State.Releases := 0;
  State.BailDay := av[1].GetInt;
  if (State.BailDay < 1) or (State.BailDay > 365) then
    State.BailDay := 0;
  State.BailText := Copy(av[2].GetString, 1, 2045);
end;

procedure MercCheckBail;
var
  I: Integer;
  P: TParameter;
begin
  if (State.BailDay = 0) or (GetPlayer = nil) or not GetPlayer.InPrison
      or (PlanetQuestScreen.DaysElapsed < State.BailDay) or (PlayerOrganization = 0) then
    Exit;
  for I := 1 to PlanetQuestScreen.Quest.GetParameterCount do
  begin
    P := PlanetQuestScreen.Quest.GetParameter(I);
    if P.Enabled and P.CriticalAtMinimum and (P.CriticalOutcome = qoSuccess) and (P.Value > P.MinValue) then
    begin
      if State.BailText <> '' then
        P.CriticalEvent.Text.Text := State.BailText;
      P.CriticalEventOverride := nil;
      P.Value := P.MinValue;
      Inc(State.Releases);
      State.BailDay := 0;
      Exit;
    end;
  end;
end;

procedure SF_RenKit(av: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  Hooks := Hooks or $60;
  for I := 41 to 43 do
    Installed.Ownership[I] := Copy(av[I - 40].GetString, 1, 383);
  Installed.KitEnabled := True;
  av[0].SetInt($60);
end;

function MercMayStore(Flag: Byte): Boolean;
const
  Owner: array[41..43] of TOwnerId = (oiMaloc, oiHuman, oiFeyan);
begin
  Result := Installed.KitEnabled and (Flag in [41..43]) and (GetPlayer <> nil) and (GetPlayer.CurrentPlanet = nil)
      and (GetPlayer.DockedTo <> nil) and (Copy(GetPlayer.DockedTo.TypeNameOverrideKey, 1, 6) = 'MercHQ')
      and (GetPlayer.DockedTo.OwnerId = Owner[Flag]);
end;

procedure MercAddOwnership(Flag: Byte; var Text: WideString);
begin
  if Installed.KitEnabled and (Flag in [41..43]) then
    Text := Installed.Ownership[Flag] + Text;
end;

procedure SF_RenStarDays(av: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
begin
  Star := ScriptStar(av[1].GetDword);
  if Star <> nil then
    av[0].SetInt(Star.DaysSincePlayerVisit)
  else
    av[0].SetInt(-1);
end;

procedure DeathDrop(av: array of TVarEC; Take: Boolean);
var
  Ship: TShip;
  Item: Pointer;
  Index: Integer;
begin
  av[0].SetInt(0);
  Ship := ScriptShip(av[1].GetDword);
  Item := Pointer(av[2].GetDword);
  if (Ship = nil) or (Item = nil) then
    Exit;
  Index := Ship.GuaranteedDeathDropItems.IndexOf(Item);
  if Index < 0 then
    Exit;
  if Take then
    Ship.GuaranteedDeathDropItems.Delete(Index);
  av[0].SetInt(1);
end;

procedure SF_RenDropHas(av: array of TVarEC; Code: TCodeEC);
begin
  DeathDrop(av, False);
end;

procedure SF_RenDropTake(av: array of TVarEC; Code: TCodeEC);
begin
  DeathDrop(av, True);
end;

procedure SF_RenBuyDrop(av: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  Hooks := Hooks or $80;
  if av[1].GetInt = 0 then
    State.DropCount := 0
  else
  begin
    I := 0;
    while (I < State.DropCount) and (State.Drop[I].VictimId <> Cardinal(av[1].GetInt)) do
      Inc(I);
    if I <= High(State.Drop) then
    begin
      if I = State.DropCount then
        Inc(State.DropCount);
      with State.Drop[I] do
      begin
        VictimId := av[1].GetInt;
        ItemId := av[2].GetInt;
        MinType := av[3].GetInt;
        MaxType := av[4].GetInt;
        Level := av[5].GetInt;
      end;
    end;
  end;
  av[0].SetInt(State.DropCount);
end;

procedure MercShipKilled(Killer, Victim: TObject);
var
  I, J: Integer;
  Ship: TShip;
  Item, Candidate: TItem;
  Request: TDropRequest;
begin
  if (State.DropCount = 0) or (Killer <> GetPlayer) or (Victim = nil) then
    Exit;
  Ship := TShip(Victim);
  for I := 0 to State.DropCount - 1 do
    if Ship.Id = State.Drop[I].VictimId then
    begin
      Request := State.Drop[I];
      Dec(State.DropCount);
      State.Drop[I] := State.Drop[State.DropCount];
      Candidate := nil;
      for J := 0 to Ship.Inventory.Count - 1 do
      begin
        Item := Ship.Inventory[J];
        if (Request.ItemId <> 0) and (Item.Id = Request.ItemId) then
        begin
          Candidate := Item;
          Break;
        end;
        if (Candidate = nil) and (Ord(Item.ItemType) >= Request.MinType) and (Ord(Item.ItemType) <= Request.MaxType)
            and (Item is TEquipment) and (TEquipment(Item).GetLevel >= Request.Level)
            and (Item.ScriptItem = nil) and (Item.NoDropFlag = 0) then
          Candidate := Item;
      end;
      if Candidate <> nil then
        Ship.DropItemIntoStar(Candidate);
      Exit;
    end;
end;

procedure SF_RenWatch(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $100;
  State.Watch := av[1].GetInt and 3;
  if av[2].GetDword <> 0 then
    State.PreviousStar := ScriptStar(av[2].GetDword);
  av[0].SetInt(1);
end;

procedure MercPlayerDay;
var
  Player: TPlayer;
begin
  if (State.Watch = 0) or (State.LastDay = Galaxy.CurrentTurn) then
    Exit;
  Player := GetPlayer;
  State.LastDay := Galaxy.CurrentTurn;
  // The rank's custom ship info also handles event slots 54 and 55.
  if ((State.Watch and 1) <> 0) and (Player.CurrentStar <> nil)
      and not Player.InHyperspace and (State.PreviousStar <> Player.CurrentStar) then
  begin
    State.PreviousStar := Player.CurrentStar;
    Player.ScriptItemsAct(satOnCustomTargettingCheck, Player.CurrentStar, nil, 0);
  end;
  if (State.Watch and 2) <> 0 then
    Player.ScriptItemsAct(satOnStartAB, nil, nil, 0);
end;

function SabotageIndex(Id: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to State.SabotageCount - 1 do
    if State.Sabotage[I].StationId = Id then
      Exit(I);
  Result := -1;
end;

procedure RemoveSabotage(Index: Integer);
begin
  Dec(State.SabotageCount);
  State.Sabotage[Index] := State.Sabotage[State.SabotageCount];
  State.Sabotage[State.SabotageCount] := Default(TSabotage);
end;

procedure SF_RenSab(av: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
  Id: Cardinal;
  Text: WideString;
begin
  Hooks := Hooks or $600;
  // $200 = station behavior, $400 = status in ship info.
  av[0].SetInt($600);
  Id := av[1].GetInt;
  Text := av[3].GetString;
  if Id = 0 then
  begin
    State.SabotageCount := 0;
    if Text <> '' then
      Installed.SabotageCaption := Copy(Text, 1, 255);
    Exit;
  end;
  I := SabotageIndex(Id);
  if av[2].GetInt <= 0 then
  begin
    if I >= 0 then
      RemoveSabotage(I);
    Exit;
  end;
  if I < 0 then
  begin
    I := State.SabotageCount;
    if I > High(State.Sabotage) then
      Exit;
    Inc(State.SabotageCount);
    State.Sabotage[I].Caption := '';
  end;
  State.Sabotage[I].StationId := Id;
  State.Sabotage[I].EndTurn := av[2].GetInt;
  if Text <> '' then
    State.Sabotage[I].Caption := Copy(Text, 1, 63);
end;

procedure SF_RenSabOpen(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $600;
  State.OpenStation := av[1].GetInt;
  av[0].SetInt($600);
end;

function MercSabotaged(Station: TObject): Boolean;
var
  I: Integer;
begin
  I := SabotageIndex(TRuins(Station).Id);
  Result := I >= 0;
  if Result and (Galaxy.CurrentTurn >= State.Sabotage[I].EndTurn) then
  begin
    TRuins(Station).NoLanding := False;
    RemoveSabotage(I);
    Result := False;
  end;
end;

procedure MercAppendSabotage(Station: TObject; var Text: WideString);
var
  I: Integer;
  Caption: WideString;
begin
  if (State.SabotageCount = 0) or not (Station is TRuins) then
    Exit;
  I := SabotageIndex(TRuins(Station).Id);
  if (I < 0) or (Galaxy.CurrentTurn >= State.Sabotage[I].EndTurn) then
    Exit;
  Caption := State.Sabotage[I].Caption;
  if Caption = '' then
    Caption := Installed.SabotageCaption;
  if Caption <> '' then
    Text := Text + '</color>' + #13#10 + Caption;
end;

procedure SF_RenHQGuard(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $380600;
  Installed.HQGuard := True;
  av[0].SetInt(31);
end;

function MercDocking(Station, Visitor: TObject; CanLand: Boolean): Boolean;
var
  Base: TRuins;
  Ship: TShip;
  Org: Integer;
begin
  Result := CanLand;
  if not Installed.HQGuard and (State.OpenStation = 0) then
    Exit;
  Base := TRuins(Station);
  Ship := TShip(Visitor);
  if Ship = GetPlayer then
  begin
    if (State.OpenStation <> 0) and (Base.Id = State.OpenStation) and not Base.NoLanding and Base.InNormalSpace then
      Result := True;
    Exit;
  end;
  if not Installed.HQGuard then
    Exit;
  Org := ShipOrganization(Base);
  if Org = 0 then
    Exit;
  if ShipOrganization(Ship) <> Org then
    Exit(False);
  if Base.NoLanding and Base.InNormalSpace and (Ship.EnemyShip <> Base)
      and (Base.GetRelationLevelToShip(Ship) > rlHostile)
      and (not (Base.CurrentStanding in [ssPirateActive..ssPirateMilitary])
          or (Ship.CurrentStanding in [ssPiratePassive..ssPirateMilitary])) then
    Result := True;
end;

function MercHQName(const Name: WideString): WideString;
var
  Station: TShip;
  Org: Integer;
begin
  Result := Name;
  if not Installed.HQGuard or ((Name <> 'MercHQ') and (Name <> 'MercHQ_licensed')) or (GetPlayer = nil) then
    Exit;
  Station := GetPlayer.DockedTo;
  if Station = nil then
    Exit;
  Org := ShipOrganization(Station);
  if Org = 0 then
    case Station.OwnerId of
      oiMaloc: Org := 1;
      oiHuman: Org := 2;
      oiFeyan: Org := 3;
    else
      Exit;
    end;
  if Org > 0 then
    Result := Organization[Org] + 'HQ';
end;

function MercHQMusic(const Category: WideString; out HQ: WideString): Boolean;
var
  Name: WideString;
begin
  Result := False;
  if not Installed.HQGuard or (GetPlayer = nil) or (GetPlayer.DockedTo = nil) then
    Exit;
  Name := GetPlayer.DockedTo.TypeNameOverrideKey;
  HQ := MercHQName(Name);
  Result := (HQ <> Name) and ((Category = HQ) or (Category = Name) or (Category = 'Destroyer')
      or ((Length(Category) > 7) and (Copy(Category, 1, 7) = 'Nation.')));
end;

procedure MercHQBackground(var Path: WideString; Secondary: Boolean);
var
  Name: WideString;
begin
  if not Installed.HQGuard or (GetPlayer = nil) or (GetPlayer.DockedTo = nil) then
    Exit;
  Name := MercHQName(GetPlayer.DockedTo.TypeNameOverrideKey);
  if Name <> GetPlayer.DockedTo.TypeNameOverrideKey then
  begin
    Path := 'Bm.FormRuins.' + GiResourceSuffix + Name + 'bg';
    if Secondary then
      Path := Path + '2';
  end;
end;

procedure MercLimitCargo(Ship: TObject; var Space: Integer);
var
  HasKit: Boolean;
  Weight: Integer;
  Ranger: TRanger;

  procedure CountLocked(Items: TList; First: Integer);
  var
    I: Integer;
    Item: TItem;
  begin
    for I := First to Items.Count - 1 do
    begin
      Item := Items[I];
      if Item.NoDropFlag in [41..43] then
        HasKit := True;
      if (Item.NoDropFlag <> 0) or (Item.ScriptItem <> nil) or ((Item is TEquipment) and (TEquipment(Item).EquippedFlag <> 0)) then
        Inc(Weight, Item.Weight);
    end;
  end;

begin
  if not Installed.HQGuard or (Space <= 0) or (Ship = GetPlayer) then
    Exit;
  Ranger := TRanger(Ship);
  if Ranger.Hull = nil then
    Exit;
  HasKit := False;
  Weight := 0;
  CountLocked(Ranger.Inventory, 1);
  CountLocked(Ranger.Artefacts, 0);
  if HasKit then
    Space := Max(0, Min(Space, Ranger.Hull.Weight - Weight));
end;

procedure SF_RenSpy(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $4000;
  if av[1].GetInt = 1 then
  begin
    // The DLL declares int but callers supply a native ship handle.
    State.Spy := ShipRef(av[2].GetDword);
    State.SpyLost := False;
  end;
  av[0].SetInt(Ord(not State.SpyLost));
  if av[1].GetInt = 2 then
    State.SpyLost := False;
end;

procedure MercMovementStep(Ship: TObject);
var
  Player, Target: TShip;
begin
  if not Matches(State.Spy, Ship) then
    Exit;
  Player := GetPlayer;
  Target := TShip(Ship);
  if (Player = nil) or (Player.CurrentStar <> Target.CurrentStar) or Player.InHyperspace or Target.InHyperspace
      or (Sqr(Player.Position.X - Target.Position.X) + Sqr(Player.Position.Y - Target.Position.Y) > 40000) then
    State.SpyLost := True;
end;

function MercRelocating(Ship: TObject): Boolean;
begin
  Result := (State.MovingHQ <> 0) and (Ship <> nil) and (TShip(Ship).Id = State.MovingHQ);
end;

procedure SF_RenReloc(av: array of TVarEC; Code: TCodeEC);
begin
  Hooks := Hooks or $8000;
  av[0].SetInt(0);
  case av[1].GetInt of
    1:
    begin
      State.MovingHQ := av[2].GetInt;
      av[0].SetInt(1);
    end;
    2:
      if (RuinsTalkScreen <> nil) and (GetPlayer <> nil) and MercRelocating(GetPlayer.DockedTo) then
      begin
        RuinsTalkScreen.DepartWithStation(2);
        av[0].SetInt(1);
      end;
  end;
end;

function MercRelay(Ship: TObject): Boolean;
begin
  Result := (State.RelayId <> 0) and (Ship <> nil) and (TShip(Ship).Id = State.RelayId);
end;

procedure SF_RenTypeShow(av: array of TVarEC; Code: TCodeEC);
begin
  State.PlayerType := '';
  if av[1].GetInt > 0 then
  begin
    State.PlayerType := av[2].GetString;
    if State.PlayerType <> '' then
    begin
      TypeHooks := 7;
      if av[3].GetString <> '' then
        Installed.CharacterText := av[3].GetString;
    end;
  end;
  av[0].SetInt(TypeHooks);
end;

function MercPlayerType(Ship: TObject): WideString;
begin
  if Ship = GetPlayer then
    Result := State.PlayerType
  else
    Result := '';
end;

function MercPlayerCharacter(Ship: TObject): WideString;
begin
  if (Ship = GetPlayer) and (State.PlayerType <> '') then
    Result := Installed.CharacterText
  else
    Result := '';
end;

procedure MercFaction(Ship: TObject; var Key: WideString);
var
  Org: Integer;
begin
  if (Ship <> GetPlayer) or ((Hooks and $40000) = 0)
      or (Key <> OwnerInfo[TShip(Ship).OwnerId].InternalName) then
    Exit;
  Org := PlayerOrganization;
  if Org > 0 then
    Key := 'SubFaction' + Organization[Org] + 'FixedStanding';
end;

procedure SF_RenEmployer(av: array of TVarEC; Code: TCodeEC);
begin
  State.Employer := ShipRef(av[1].GetDword);
  if av[2].GetString <> '' then
    Installed.EmployerCaption := Copy(av[2].GetString, 1, 383);
  if State.Employer.Ship = nil then
    State.Thefts := 0
  else
    Hooks := Hooks or $70800000;
  av[0].SetInt(Ord((Hooks and $30800000) = $30800000));
end;

function MercEmployer(Ship: TObject): Boolean;
begin
  Result := Matches(State.Employer, Ship);
end;

function MercEmployerLeaving(Ship: TObject): Boolean;
begin
  Result := MercEmployer(Ship) and TShip(Ship).InNormalSpace and (TShip(Ship).EnemyShip = nil)
      and (TShip(Ship).Order = soJump) and (TShip(Ship).OrderTarget <> nil)
      and (TShip(Ship).OrderTarget <> TShip(Ship).CurrentStar);
end;

procedure MercEscortOdds(Source, Target: TObject; var Odds: Double);
var
  Employer, Player: TShip;
  EscortOdds: Double;
begin
  if (Source = Target) or ((Source <> State.Employer.Ship) and (Target <> State.Employer.Ship)) then
    Exit;
  Player := GetPlayer;
  Employer := State.Employer.Ship;
  if (Player = nil) or (Source = Player) or (Target = Player) or not MercEmployer(Employer)
      or not Player.InNormalSpace or not Employer.InNormalSpace or (Player.CurrentStar <> Employer.CurrentStar)
      or (Sqr(Player.Position.X - Employer.Position.X) + Sqr(Player.Position.Y - Employer.Position.Y) > 160000) then
    Exit;
  if Source = Employer then
    Odds := Odds + Player.ChanceToWin(TShip(Target))
  else
  begin
    EscortOdds := TShip(Source).ChanceToWin(Player);
    if (Odds > 0) and (EscortOdds > 0) then
      Odds := 1 / (1 / Odds + 1 / EscortOdds)
    else
      Odds := 0;
  end;
end;

procedure MercCheckPickup(Ship, Item: TObject);
var
  Employer: TShip;
begin
  Employer := State.Employer.Ship;
  if (Employer = nil) or (Ship <> GetPlayer) or (Ship = Employer) or (Item = nil)
      or not IsLiveGameObject(Employer) or not MercEmployer(Employer) or (TShip(Ship).CurrentStar <> Employer.CurrentStar) then
    Exit;
  if (Employer.PickupTargets.IndexOf(Item) >= 0)
      or ((Employer.Order = soMove) and (Sqr(Employer.OrderDestination.X - TItem(Item).Position.X)
          + Sqr(Employer.OrderDestination.Y - TItem(Item).Position.Y) <= 22500)) then
    Inc(State.Thefts);
end;

function SquadSlot(Address: PtrUInt): Integer;
var
  I: Integer;
begin
  for I := 0 to State.SquadCount - 1 do
    if PtrUInt(State.Squad[I].Ship) = Address then
      Exit(I);
  Result := -1;
end;

function SquadIndex(Ship: TObject): Integer;
begin
  Result := SquadSlot(PtrUInt(Ship));
  if (Result >= 0) and not Matches(State.Squad[Result], Ship) then
    Result := -1;
end;

procedure RemoveSquad(Index: Integer);
begin
  Dec(State.SquadCount);
  State.Squad[Index] := State.Squad[State.SquadCount];
end;

procedure SF_RenSquad(av: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
  Ref: TShipRef;
begin
  if av[3].GetString <> '' then
    Installed.SquadCaption := Copy(av[3].GetString, 1, 383);
  if av[1].GetInt = 0 then
    State.SquadCount := 0
  else if av[1].GetInt = 2 then
  begin
    I := SquadSlot(av[2].GetDword);
    if I >= 0 then
      RemoveSquad(I);
  end
  else if av[1].GetInt = 1 then
  begin
    Ref := ShipRef(av[2].GetDword);
    if Ref.Ship <> nil then
    begin
      Hooks := Hooks or $F800000;
      // Re-registering a reused address refreshes its ID in place.
      I := SquadSlot(PtrUInt(Ref.Ship));
      if I >= 0 then
        State.Squad[I] := Ref
      else if State.SquadCount <= High(State.Squad) then
      begin
        State.Squad[State.SquadCount] := Ref;
        Inc(State.SquadCount);
      end;
    end;
  end;
  av[0].SetInt(Ord((Hooks and $F800000) = $F800000));
end;

function MercSquadMember(Ship: TObject): Boolean;
begin
  Result := (State.SquadCount > 0) and (SquadIndex(Ship) >= 0) and (TShip(Ship).PartnerShip = GetPlayer);
end;

procedure MercSquadDeath(Ship: TObject; var Key: WideString);
var
  I, Org: Integer;
begin
  I := SquadIndex(Ship);
  if I < 0 then
    Exit;
  RemoveSquad(I);
  Org := PlayerOrganization;
  if Org > 0 then
    Key := 'Script.Mod_ShuMercs.Renovation.SquadDead' + Organization[Org];
end;

function MercCompanionLabel(Ship: TObject; const Fallback: WideString): WideString;
begin
  if MercEmployer(Ship) and (Installed.EmployerCaption <> '') then
    Result := Installed.EmployerCaption
  else if (SquadIndex(Ship) >= 0) and (Installed.SquadCaption <> '') then
    Result := Installed.SquadCaption
  else
    Result := Fallback;
end;

function MercSquadEnemy(Source, Target: TObject): Boolean;
var
  Enemy: TShip;
  Org: Integer;
  Member: TShip;
begin
  Result := False;
  if (State.SquadCount = 0) or (Source = nil) or (Target = nil) or (GetPlayer = nil)
      or (Source = Target) or (Target = GetPlayer) or (Source = GetPlayer) then
    Exit;
  if SquadIndex(Source) >= 0 then
  begin
    Member := TShip(Source);
    Enemy := TShip(Target);
  end
  else if SquadIndex(Target) >= 0 then
  begin
    Member := TShip(Target);
    Enemy := TShip(Source);
  end
  else
    Exit;
  if (Enemy.TypeId > stTranclucator) or (SquadIndex(Enemy) >= 0)
      or ((Enemy.EnemyShip <> GetPlayer) and (GetPlayer.EnemyShip <> Enemy)) then
    Exit;
  Org := ShipOrganization(Enemy);
  Result := (Org = 0) or (Org <> ShipOrganization(Member));
end;

function MercRelationFloor(Source, Target: TObject): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Source = nil) or (Target = nil) or (Target <> GetPlayer) or (Source = Target) then
    Exit;
  if (Source = State.FloorPlanet) and (State.FloorPlanet <> nil) then
    Exit(True);
  for I := 0 to State.FloorCount - 1 do
    if (Source = State.Floors[I].Planet) or (Matches(State.Floors[I].Member, Source)
        and (TShip(Source).EnemyShip <> Target) and (TShip(Target).EnemyShip <> Source)) then
      Exit(True);
end;

procedure SF_RenPlanetFloor(av: array of TVarEC; Code: TCodeEC);
begin
  State.FloorPlanet := ScriptPlanet(av[1].GetDword);
  if State.FloorPlanet <> nil then
    Hooks := Hooks or $400000;
  av[0].SetInt(Ord((Hooks and $400000) <> 0));
end;

function AddFloor(Value: PtrUInt; IsShip: Boolean): Integer;
var
  I: Integer;
  Ref: TShipRef;
  Planet: TPlanet;
begin
  Planet := nil;
  Ref := Default(TShipRef);
  if IsShip then
    Ref := ShipRef(Value)
  else
    Planet := ScriptPlanet(Value);
  if (Ref.Ship = nil) and (Planet = nil) then
    Exit(0);
  for I := 0 to State.FloorCount - 1 do
    if (State.Floors[I].Planet = Planet) and (State.Floors[I].Member.Ship = Ref.Ship)
        and (State.Floors[I].Member.Id = Ref.Id) then
      Exit(1);
  if State.FloorCount > High(State.Floors) then
    Exit(0);
  if IsShip then
    Hooks := Hooks or $8000000
  else
    Hooks := Hooks or $400000;
  State.Floors[State.FloorCount].Planet := Planet;
  State.Floors[State.FloorCount].Member := Ref;
  Inc(State.FloorCount);
  Result := 1;
end;

procedure AddStrength(Ship: TShip; Enemy: Boolean);
var
  I, N, Range: Integer;
  Offense, Protection, Repair, TotalRange: Double;
begin
  if (Ship = nil) or (Ship.WeaponCount = 0) then
    Exit;
  Offense := Ship.CalculateAttackStrength;
  Protection := Ship.CalculateDefenseStrength;
  Repair := Ship.GetRepairStrengthFactor;
  if (Repair > 5) and (Repair < 100) then
    Protection := Protection * (1 + (Repair - 5) / 10);
  if (Offense <= 0) or (Protection <= 0) then
    Exit;
  Offense := Min(Offense, 1.0e12);
  Protection := Min(Protection, 1.0e12);
  TotalRange := 0;
  N := 0;
  for I := 1 to Ship.WeaponCount do
    if Ship.Weapons[I] <> nil then
    begin
      Range := Ship.Weapons[I].Range;
      if (Range > 0) and (Range < 100000) then
      begin
        TotalRange := TotalRange + Range;
        Inc(N);
      end;
    end;
  with Installed.Forces[Enemy] do
  begin
    Attack := Attack + Offense;
    Defense := Defense + Protection;
    Inc(Count);
    if N > 0 then
      WeightedRange := WeightedRange + Offense * TotalRange / N;
    if (Ship.Speed > 0) and (Ship.Speed < 100000) then
      Speed := Speed + Ship.Speed;
  end;
end;

function ForceOdds: Integer;
var
  Own, Enemy: TForce;
  A, B, Adjustment: Double;

  function Relative(Left, Right: Double): Double;
  begin
    if (Left > 0) and (Right > 0) then
      Result := (Left - Right) / Max(Left, Right)
    else
      Result := 0;
  end;

begin
  Own := Installed.Forces[False];
  Enemy := Installed.Forces[True];
  A := Own.Attack * Own.Defense;
  B := Enemy.Attack * Enemy.Defense;
  if A <= 0 then
    Exit(0);
  if B <= 0 then
    Exit(1000);
  Adjustment := 1 + Relative(Own.WeightedRange / Own.Attack, Enemy.WeightedRange / Enemy.Attack) * 0.5
      + Relative(Own.Speed / Own.Count, Enemy.Speed / Enemy.Count) * 0.25;
  A := A * EnsureRange(Adjustment, 0.75, 1.33);
  Result := EnsureRange(Trunc(A / (A + B) * 1000 + 0.5), 0, 999);
end;

function GroupDestination(Group: TGroup): TStar;
begin
  Result := Group.TargetStar;
  if (Length(Group.Route) > 0) and (Group.Route[High(Group.Route)].Kind = soJump)
      and (Group.Route[High(Group.Route)].Target <> nil) then
    Result := TStar(Group.Route[High(Group.Route)].Target);
end;

function RecruitTarget(Ship: TShip): TStar;
var
  Group: TGroup;
begin
  Result := nil;
  if not (Ship is TWarrior) or (TWarrior(Ship).WarriorType = wtFlagship)
      or (Ship.ScriptShip <> nil) or Ship.InHyperspace or (Ship.LiberationGroup = nil)
      or (Galaxy.LiberationGroups.IndexOf(Ship.LiberationGroup) < 0) then
    Exit;
  Group := TGroup(Ship.LiberationGroup);
  if (Group.GenerationSeed = ProtectorateSeed) or (Group.GenerationSeed = RenovationSeed)
      or (Group.Ships.Count < 2) or (Group.Ships.IndexOf(Ship) < 0)
      or (Length(Group.Route) <> 4) or (Group.Route[3].Kind <> soJump)
      or (Group.Route[3].Target <> Group.TargetStar) or (Cardinal(Ship.LiberationGroupRouteIndex) > 2)
      or (Ship.CurrentStar = Group.TargetStar) then
    Exit;
  Result := Group.TargetStar;
end;

function StarWarriors(Star: TStar): Integer;
var
  I, J: Integer;
  Group: TGroup;
  Ship: TShip;
begin
  Result := 0;
  if Star = nil then
    Exit;
  for I := 0 to Galaxy.LiberationGroups.Count - 1 do
  begin
    Group := Galaxy.LiberationGroups[I];
    // RenOp(9) tests the planned fourth leg even when the group has
    // further orders. Other operations track the final jump instead.
    if Length(Group.Route) >= 4 then
    begin
      if Group.Route[3].Target <> Star then
        Continue;
    end
    else if GroupDestination(Group) <> Star then
      Continue;
    Result := 1;
    for J := 0 to Group.Ships.Count - 1 do
    begin
      Ship := Group.Ships[J];
      if (Ship.CurrentStar = Star) and not Ship.InHyperspace then
        Exit(2);
    end;
  end;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship.CurrentStar = Star) and not Ship.InHyperspace and (Ship.TypeId = stWarrior) and (Ship.ScriptShip = nil) then
      Exit(2);
  end;
end;

function EditGroup(Op: Integer; Handle, Value: PtrUInt; WaitTurn: Integer): Integer;
var
  Group: TGroup;
  Ship: TShip;
  Planet: TPlanet;
begin
  Result := 0;
  if Galaxy.LiberationGroups.IndexOf(Pointer(Handle)) < 0 then
    Exit;
  Group := TGroup(Handle);
  if Group.GenerationSeed <> RenovationSeed then
    Exit;
  if Op = 2 then
  begin
    Ship := ScriptShip(Value);
    if (Ship = nil) or (Ship.TypeId <> stWarrior) or (Ship.ScriptShip <> nil)
        or (Ship.LiberationGroup <> nil) or Ship.InHyperspace or (Ship.DockedTo <> nil) or (Ship.CurrentStar = nil) then
      Exit;
    if (Ship.CurrentPlanet <> nil) and (Ship.CurrentStar.Ships.IndexOf(Ship) < 0) then
      Ship.CurrentStar.Ships.Add(Ship);
    Group.AddShip(Ship);
  end
  else
  begin
    Planet := ScriptPlanet(Value);
    if (Planet = nil) or (Group.Ships.Count = 0) or (Group.AssemblyStar = nil) or (Group.TargetStar = nil) then
    begin
      Group.Disband;
      Exit;
    end;
    // The usual liberation route, with the mission's planet and departure
    // date. Do not generate vanilla news or consume a random date.
    Group.Route := nil;
    SetLength(Group.Route, 4);
    Group.Route[0].Kind := soJump;
    Group.Route[0].Target := Group.AssemblyStar;
    Group.Route[1].Kind := soLand;
    Group.Route[1].Target := Planet;
    Group.Route[2].Kind := soMove;
    Group.Route[2].Destination := Group.AssemblyStar.GetBoundaryPointTowardStar(Group.TargetStar);
    Group.Route[2].WaitMode := GroupWaitUntilTurn;
    Group.Route[2].WaitUntilTurn := WaitTurn;
    Group.Route[3].Kind := soJump;
    Group.Route[3].Target := Group.TargetStar;
  end;
  Result := 1;
end;

function GroupsAtStar(Op: Integer; Star: TStar; WaitTurn: Integer): Integer;
var
  I, J, PreviousCount: Integer;
  Found: Boolean;
  Group: TGroup;
begin
  Result := 0;
  Found := False;
  if Star = nil then
    Exit;
  for I := Galaxy.LiberationGroups.Count - 1 downto 0 do
  begin
    Group := Galaxy.LiberationGroups[I];
    if GroupDestination(Group) <> Star then
      Continue;
    if Op = 5 then
      Exit(1);
    if Group.GenerationSeed <> RenovationSeed then
      Continue;
    Found := True;
    if Op = 16 then
    begin
      PreviousCount := Installed.Forces[False].Count;
      if Group.Ships.Count <= 200 then
        for J := 0 to Group.Ships.Count - 1 do
          AddStrength(Group.Ships[J], False);
      Inc(Result, Installed.Forces[False].Count - PreviousCount);
    end
    else if WaitTurn <= 0 then
    begin
      Group.Disband;
      Inc(Result);
    end
    else
    begin
      if (Length(Group.Route) = 4) and (Group.Route[2].WaitMode = GroupWaitUntilTurn) then
        Group.Route[2].WaitUntilTurn := WaitTurn;
      Inc(Result, Group.Ships.Count);
    end;
  end;
  if not Found and (Op = 4) and (WaitTurn > 0) then
    Result := -1;
end;

procedure SF_RenOp(av: array of TVarEC; Code: TCodeEC);
var
  Op, Param, Value: Integer;
  A, B: PtrUInt;
  Group: TGroup;
  Ship: TShip;
  AssemblyStar, Target: TStar;
begin
  Op := av[1].GetInt;
  A := av[2].GetDword;
  B := av[3].GetDword;
  Param := av[4].GetInt;
  Value := 0;
  if Op in [1..5, 16] then
    Hooks := Hooks or $1000
  else if Op in [7..9] then
    Hooks := Hooks or $20000;
  case Op of
    1:
    begin
      Target := ScriptStar(A);
      AssemblyStar := ScriptStar(B);
      if (Target <> nil) and (AssemblyStar <> nil) and (Target <> AssemblyStar) then
      begin
        Group := TGroup.Create;
        Group.GenerationSeed := RenovationSeed;
        Group.TargetStar := Target;
        Group.AssemblyStar := AssemblyStar;
        Galaxy.LiberationGroups.Add(Group);
        av[0].SetDword(PtrUInt(Group));
        Exit;
      end;
    end;
    2, 3: Value := EditGroup(Op, A, B, Param);
    4, 5, 16: Value := GroupsAtStar(Op, ScriptStar(A), Param);
    6:
    begin
      Hooks := Hooks or $2800;
      State.RelayId := Param;
      Value := 1;
    end;
    7:
    begin
      av[0].SetDword(PtrUInt(RecruitTarget(ScriptShip(A))));
      Exit;
    end;
    8:
    begin
      Ship := ScriptShip(A);
      if RecruitTarget(Ship) <> nil then
      begin
        Ship.LeaveLiberationGroup;
        Value := 1;
      end;
    end;
    9: Value := StarWarriors(ScriptStar(A));
    10:
    begin
      Value := State.Thefts;
      State.Thefts := 0;
    end;
    11:
    begin
      State.FloorCount := 0;
      Value := 1;
    end;
    12: Value := AddFloor(A, B <> 0);
    13:
    begin
      Installed.Forces[False] := Default(TForce);
      Installed.Forces[True] := Default(TForce);
      Value := 1;
    end;
    14:
    begin
      AddStrength(ScriptShip(A), B <> 0);
      Value := ForceOdds;
    end;
    15: Value := ForceOdds;
    17: Value := Installed.Forces[A <> 0].Count;
  end;
  av[0].SetInt(Value);
end;

procedure RegisterMercsRenovation;
begin
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDllOn,int,int,int', @SF_RenDllOn);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDocsWindow,int', @SF_RenDocsWindow);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenBail,int,str', @SF_RenBail);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenKit,str,str,str', @SF_RenKit);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenStarDays,dword', @SF_RenStarDays);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDropTake,dword,dword', @SF_RenDropTake);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDropHas,dword,dword', @SF_RenDropHas);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenPlanetFloor,dword', @SF_RenPlanetFloor);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSquad,int,dword,str', @SF_RenSquad);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenEmployer,dword,str', @SF_RenEmployer);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenBuyDrop,int,int,int,int,int', @SF_RenBuyDrop);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenWatch,int,dword', @SF_RenWatch);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSab,int,int,str', @SF_RenSab);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSabOpen,int', @SF_RenSabOpen);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenOp,int,dword,dword,int', @SF_RenOp);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSpy,int,int', @SF_RenSpy);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenReloc,int,int', @SF_RenReloc);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenLoadReset,int', @SF_RenLoadReset);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenHQGuard,int', @SF_RenHQGuard);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenTypeShow,int,str,str', @SF_RenTypeShow);
end;
{$ENDIF}

end.
