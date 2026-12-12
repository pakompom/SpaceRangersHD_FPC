unit aKling;

{$I GameOptions.inc}

interface

uses
  aConst,
  EC_Buf,
  aItem,
  aGalaxy,
  aGalaxyStruct,
  aPlanet,
  aShip;

type

  TKling = class;

  TKling = class(TShip)
    KlingType: TKlingType;
    DominatorSeries: TDominatorSeries;
    ActiveProgramAppliedTurn: Integer;
    ActiveProgramId: TProgramIndex;
    AuraEffectShownThisTurn: Boolean;
    procedure SaveToBuffer(Buffer: TBufEC); override;
    procedure LoadFromBuffer(Buffer: TBufEC; Galaxy: TGalaxy); override;
    procedure ResolveLoadedReferences(Galaxy: TGalaxy); override;
    procedure NextDay; override;
    procedure NextDayLogic; override;
    procedure AssignWeaponTargetsInStar; override;
    function GetName: WideString; override;
    function GetFullName(const Separator: WideString): WideString; override;
    function GetGreetingShipCategory: TGreetingShipCategory; override;
    function GetHomeStar: TStar; override;
    function GetDominantCareer: TRangerCareer; override;
    function GetStrengthScaledPirateStatus: TPercent; override;
    function GetDesiredCargoFreeSpace: Integer; override;
    procedure RefuelAtLocation; override;
    function CalculateSpeed: Integer; override;
    procedure RepairBrokenEquipmentAtLocation; override;
    procedure BuildReachablePlanetQueue; override;
    function CanQueueReachablePlanet(Planet: TPlanet): Boolean; override;
    procedure SelectEnemyShipInStar; override;
    procedure EngageEnemyShip; override;
    function RelationToRanger(Ranger: Pointer): Byte; override;
    procedure ChangeRelationToRanger(Ranger: Pointer; Amount: Integer); override;
    procedure ReactToAttack(Attacker: TShip); override;
    function RelationToNonRanger(Ship: TShip): Byte; override;
    function RecomputeFearState: Boolean; override;
    function AcceptsRansomDemandFrom(Ship: TShip): Boolean; override;
    function TrustsAttackRequester(Ship: TShip): Boolean; override;
    function AcceptsAppealFrom(Ship: TShip): Boolean; override;
    procedure UpdateAfterburnerState; override;
    procedure ProcessCombatDialogue; override;
    procedure ReactToExtortionDemand(Ranger: Pointer); override;
    function BuildMoneyExtortionResponse(OtherShip: TShip; var Response: WideString; DemandedAmount: Integer): Boolean; override;
    function BuildCargoExtortionResponse(OtherShip: TShip; var Response: WideString): Boolean; override;
    function BuildTrucePaymentResponse(OtherShip: TShip; var Response: WideString; OfferedAmount: Integer): Boolean; override;
    function BuildAttackRequestResponse(Requester: TShip; var Response: WideString; Target: TShip): Boolean; override;
    function AcceptPartnershipOffer(OtherShip: TShip; var Response: WideString; PaymentAmount: Integer): Boolean; override;
    function BuildPartnershipOfferResponse(OtherShip: TShip; var Response: WideString; PaymentAmount: Integer): Boolean; override;
    procedure RefreshCurrentStanding; override;
    destructor Destroy; override;
    procedure InitBlazer(Star: TStar);
    procedure InitKeller(Star: TStar);
    procedure InitTerron(Star: TStar);
    procedure InitializeDominator(Kind: TKlingType; Planet: TPlanet; Series: TDominatorSeries);
    procedure InitGenerated(Kind: TKlingType; Planet: TPlanet; Series: TDominatorSeries);
    procedure MiniBossNextDayLogic;
    procedure BlazerNextDayLogic;
    procedure KellerNextDayLogic;
    procedure TerronNextDayLogic;
    function SelectBertorLeader: TShip;
    function ShouldKamikaze: Boolean;
    function LandOnRandomFriendlyPlanet(OverrideScriptOrder: Boolean): Boolean;
    function RetreatToReinforcedStar: Boolean;
    function RetreatIfHullCritical: Boolean;
    function FindKellerAttackTarget: TStar;
    function FindKellerReinforcementTarget: TStar;
    procedure SelectKellerMission;
    procedure SelectKellerReinforcementMission;
    procedure OpenKellerMissionHole;
    function RelocateBertorWithinConstellation: Boolean;
    function SpawnEscortShips(Kind: TKlingType; DesiredCount: Integer): Integer;
    procedure CoordinateSeriesInvasions(Series: TDominatorSeries);
    procedure MoveToRandomPatrolPoint;
    procedure MoveNearKellerMissionHole;
    function IsProgramActive(ProgramId: TProgramIndex): Boolean;
    procedure SetInventoryDominatorOwner;
    procedure ImproveStandardEquipment;
    procedure DetectAttackingPlayer(Attacker: TShip);
    function IsPlayerCamouflageEffective(Ship: TShip): Boolean;
    procedure RefreshCombatSkills;
    function HasNearbyBertorAura: Boolean;
  end;

var

  DominatorEquipmentSizeIndices: array[TKlingType] of array[0..1] of Integer =
      ((1, 1), (1, 3), (2, 4), (3, 4), (3, 5), (4, 5), (1, 1), (4, 5));

  DominatorWeaponDistributionByTier: array[1..7] of Integer = (1, 1, 2, 2, 3, 3, 4);

  DominatorWeaponWeights: array[1..4] of array[TKlingType] of array[t_IndustrialLaser..t_TorpedoTube] of Integer = (
      (
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 30, 5, 30, 5, 25, 5),
          (0, 0, 0, 30, 0, 0, 0, 0, 25, 5, 5, 0, 30, 0, 5),
          (0, 0, 0, 0, 10, 0, 20, 30, 0, 0, 0, 0, 0, 0, 40),
          (0, 20, 0, 20, 0, 30, 30, 0, 0, 0, 0, 0, 0, 0, 0),
          (25, 0, 50, 0, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (15, 0, 50, 0, 25, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0)
      ),
      (
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 30, 5, 30, 5, 25, 5),
          (0, 0, 0, 30, 0, 0, 0, 0, 25, 5, 5, 0, 30, 0, 5),
          (0, 0, 0, 0, 10, 0, 20, 30, 0, 0, 0, 0, 0, 0, 40),
          (0, 20, 0, 20, 0, 30, 30, 0, 0, 0, 0, 0, 0, 0, 0),
          (5, 0, 30, 0, 10, 0, 0, 0, 0, 5, 50, 0, 0, 0, 0),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 10, 0, 40, 0, 15, 30, 5, 0, 0, 0, 0, 0, 0)
      ),
      (
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 30, 5, 30, 5, 25, 5),
          (0, 0, 0, 30, 0, 0, 0, 0, 25, 5, 5, 0, 30, 0, 5),
          (0, 0, 0, 0, 5, 0, 5, 20, 0, 10, 10, 0, 0, 0, 50),
          (0, 5, 0, 5, 0, 30, 20, 0, 15, 0, 0, 25, 0, 0, 0),
          (5, 0, 30, 0, 10, 0, 0, 0, 0, 5, 50, 0, 0, 0, 0),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 10, 0, 40, 0, 15, 30, 5, 0, 0, 0, 0, 0, 0)
      ),
      (
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 30, 15, 35, 10),
          (0, 0, 0, 10, 0, 0, 0, 0, 25, 10, 0, 10, 30, 0, 15),
          (0, 0, 0, 0, 5, 0, 5, 20, 0, 10, 10, 0, 0, 0, 50),
          (0, 5, 0, 5, 0, 30, 20, 0, 15, 0, 0, 25, 0, 0, 0),
          (5, 0, 30, 0, 10, 0, 0, 0, 0, 5, 50, 0, 0, 0, 0),
          (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 50),
          (0, 0, 10, 0, 40, 0, 15, 30, 5, 0, 0, 0, 0, 0, 0)
      )
  );

  DominatorGenerationTuning: array[1..7] of array[1..19] of Integer = (
      (65, 1, 3, 1, 3, 1, 3, 1, 3, 1, 5, 1, 2, 5, 25, 5, 20, 0, 10),
      (75, 1, 5, 1, 5, 1, 5, 1, 5, 2, 6, 1, 3, 15, 50, 10, 40, 0, 20),
      (85, 2, 7, 2, 7, 2, 7, 2, 7, 3, 7, 2, 4, 30, 75, 20, 60, 15, 40),
      (95, 3, 8, 3, 8, 3, 8, 3, 8, 4, 8, 2, 5, 45, 95, 30, 80, 30, 80),
      (95, 4, 8, 4, 8, 4, 8, 4, 8, 6, 8, 3, 5, 50, 95, 50, 95, 40, 95),
      (95, 6, 8, 6, 8, 6, 8, 6, 8, 7, 8, 4, 5, 75, 95, 75, 95, 70, 95),
      (95, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 5, 5, 95, 95, 95, 95, 95, 95)
  );

  BlazerShip: TKling;

  KellerShip: TKling;

  TerronShip: TKling;

  PieceCreatorTargetStarId: Cardinal;

  DominatorSpawnPlanet: TPlanet;

implementation

uses
{$IFDEF NATIVE_MERCS_RENOVATION}
  MercsRenovation,
{$ENDIF}
  GameDiagnostics,
  GR_Main,
  SE_Hole,
  SysUtils,
  aAsteroid,
  aMissile,
  aScript,
  Classes,
  aRanger,
  aMyFunction,
  Globals,
  GlobalsV,
  EC_Str,
  Math,
  EC_Struct,
  aPlayer;

const
  // Native ANSI exception text contains UTF-8 bytes; ordinary Russian literals
  // compile to Windows-1251. Text: Клинг выпустился со скоростью 0
  DominatorZeroSpeedError =
      #$D0#$9A#$D0#$BB#$D0#$B8#$D0#$BD#$D0#$B3#$20#$D0#$B2#$D1#$8B#$D0#$BF#$D1#$83#$D1#$81#$D1#$82#$D0#$B8#$D0#$BB#$D1#$81#$D1#$8F#$20#$D1#$81#$D0#$BE#$20#$D1#$81#$D0#$BA#$D0#$BE#$D1#$80#$D0#$BE#$D1#$81#$D1#$82#$D1#$8C#$D1#$8E#$20#$30;

destructor TKling.Destroy;
var
  I: Integer;
  Ranger: TRanger;
begin
  if KlingType = ktBoss then
    for I := 0 to Galaxy.Rangers.Count - 1 do
    begin
      Ranger := Galaxy.Rangers[I];
      if Ranger.LastDockedNonPlanetLocation = Self then
        Ranger.LastDockedNonPlanetLocation := nil;
    end;
  inherited;
end;

procedure TKling.InitBlazer(Star: TStar);
begin
  TypeId := stKling;
  OwnerId := oiDominator;
  KlingType := ktBoss;
  DominatorSeries := dsBlazer;
  SetMoney(MaxInt);
  NodeReserve :=
      Round(NextRandomFloatRange(0.8, 1.2, RandomState) * DominatorShipDefinitions[KlingType].BaseNodeReserve * Galaxy.GetNodeDropModifier);
  Position.X := 0;
  Position.Y := 0;
  CurrentStar := Star;
  CurrentStar.Ships.Add(Self);
  CurrentStar.DominatorSeries := DominatorSeries;
  HomePlanet := nil;
  CurrentPlanet := nil;
  Inc(CurrentStar.ShipTypeCounts[stKling]);
  Name := DominatorShipDefinitions[KlingType].DisplayNames[DominatorSeries];
  RefreshCombatSkills;
  ActiveProgramAppliedTurn := 0;
  ChameleonActive := False;
  GraphDominator := Galaxy.GraphDominatorSurfacesEnabled;
  CreateAndEquipHull(
      RoundAndTruncateToHundreds(
          (HullCapacityScale * 6000) * Galaxy.GetDominatorBossHullScale * NextRandomFloatRange(0.9, 1.1, RandomState)
      ),
      8,
      oiDominator,
      -1,
      False
  );
  CreateAndEquipFuelTanks(100, 8, oiDominator);
  CreateAndEquipEngine(Round(EngineBaseSize * EquipmentSizeFactors[1]), 8, oiDominator);
  CreateAndEquipWeapon(t_TorpedoTube, Round(WeaponInfos[t_TorpedoTube].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_TorpedoTube, Round(WeaponInfos[t_TorpedoTube].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_IMHO9000, Round(WeaponInfos[t_IMHO9000].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_Disintegrator, Round(WeaponInfos[t_Disintegrator].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  if Galaxy.GetDifficultyTierIndex > 0 then
    CreateAndEquipWeapon(t_Turbogravitron, Round(WeaponInfos[t_Turbogravitron].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipDefGenerator(Round(DefGeneratorBaseSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipRepairRobot(
      Round(RepairRobotBaseSize * EquipmentSizeFactors[5]),
      Round(RemapClamped(Galaxy.GetEffectiveDifficultyLevel, 0, 24, 4, 8)),
      OwnerId
  );
  SetInventoryDominatorOwner;
  if GetDefGenerator <> nil then
  begin
    GetDefGenerator.DamageFactor := Max(0.14, 0.7 - Galaxy.GetEffectiveDifficultyLevel * 0.01);
    GetHull.Armor := Round(Galaxy.GetEffectiveDifficultyLevel / 8) + 11;
  end;
  ImproveStandardEquipment;
  RefreshDerivedStats(True);
  RefreshCurrentStanding;
  if Speed = 0 then
    raise Exception.Create(DominatorZeroSpeedError);
end;

procedure TKling.InitKeller(Star: TStar);
begin
  TypeId := stKling;
  OwnerId := oiDominator;
  KlingType := ktBoss;
  DominatorSeries := dsKeller;
  SetMoney(MaxInt);
  NodeReserve := Round(NextRandomFloatRange(0.8, 1.2, RandomState) * DominatorShipDefinitions[KlingType].BaseNodeReserve);
  Position.X := 0;
  Position.Y := 0;
  CurrentStar := Star;
  CurrentStar.Ships.Add(Self);
  CurrentStar.DominatorSeries := DominatorSeries;
  HomePlanet := nil;
  CurrentPlanet := nil;
  Inc(CurrentStar.ShipTypeCounts[stKling]);
  Name := DominatorShipDefinitions[KlingType].DisplayNames[DominatorSeries];
  RefreshCombatSkills;
  ActiveProgramAppliedTurn := 0;
  ChameleonActive := False;
  GraphDominator := Galaxy.GraphDominatorSurfacesEnabled;
  CreateAndEquipHull(
      RoundAndTruncateToHundreds(
          (HullCapacityScale * 4000) * Galaxy.GetDominatorBossHullScale * NextRandomFloatRange(0.9, 1.1, RandomState)
      ),
      8,
      oiDominator,
      -1,
      False
  );
  CreateAndEquipFuelTanks(100, 8, oiDominator);
  CreateAndEquipEngine(Round(EngineBaseSize * EquipmentSizeFactors[1]), 8, oiDominator);
  CreateAndEquipWeapon(t_TorpedoTube, Round(WeaponInfos[t_TorpedoTube].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_Vertix, Round(WeaponInfos[t_Vertix].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_IMHO9000, Round(WeaponInfos[t_IMHO9000].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_Multiresonator, Round(WeaponInfos[t_Multiresonator].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  if Galaxy.GetDifficultyTierIndex > 0 then
    CreateAndEquipWeapon(t_AtomicVision, Round(WeaponInfos[t_AtomicVision].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipDefGenerator(Round(DefGeneratorBaseSize * EquipmentSizeFactors[5]), 8, oiDominator);
  Inc(
      CreateAndEquipRepairRobot(
              Round(RepairRobotBaseSize * EquipmentSizeFactors[5]),
              Round(RemapClamped(Galaxy.GetEffectiveDifficultyLevel, 0, 24, 4, 8)),
              OwnerId)
          .RepairPoints,
      Galaxy.GetEffectiveDifficultyLevel
  );
  SetInventoryDominatorOwner;
  if (GetDefGenerator <> nil) and GetDefGenerator.HasStandardStats then
    case Galaxy.GetDifficultyTierIndex of
      0:;
      1: GetDefGenerator.Improve(ikMinor);
      2: GetDefGenerator.Improve(ikMedium);
    else
      GetDefGenerator.Improve(ikMajor);
    end;
  ImproveStandardEquipment;
  RefreshDerivedStats(True);
  RefreshCurrentStanding;
  if Speed = 0 then
    raise Exception.Create(DominatorZeroSpeedError);
end;

procedure TKling.InitTerron(Star: TStar);
var
  I: Integer;
  Planet: TPlanet;
  Weapon: TWeapon;
begin
  TypeId := stKling;
  OwnerId := oiDominator;
  KlingType := ktBoss;
  DominatorSeries := dsTerron;
  SetMoney(MaxInt);
  NodeReserve := Round(NextRandomFloatRange(0.8, 1.2, RandomState) * DominatorShipDefinitions[KlingType].BaseNodeReserve);
  Position.X := 1000;
  Position.Y := 0;
  CurrentStar := Star;
  CurrentStar.Name := LookupLocalizedTextByKey('Star.' + DominatorSeriesNames[DominatorSeries]);
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if Planet.OwnerId in [oiMaloc..oiGaal, oiPirate] then
    begin
      Planet.OwnerId := oiMaloc;
      Planet.RaceId := oiMaloc;
    end;
  end;
  CurrentStar.Ships.Add(Self);
  CurrentStar.DominatorSeries := DominatorSeries;
  HomePlanet := nil;
  CurrentPlanet := nil;
  Inc(CurrentStar.ShipTypeCounts[stKling]);
  Name := DominatorShipDefinitions[KlingType].DisplayNames[DominatorSeries];
  RefreshCombatSkills;
  ActiveProgramAppliedTurn := 0;
  ChameleonActive := False;
  GraphDominator := Galaxy.GraphDominatorSurfacesEnabled;
  Inc(
      CreateAndEquipHull(
              RoundAndTruncateToHundreds(
                  (HullCapacityScale * 10000) * Galaxy.GetDominatorBossHullScale * NextRandomFloatRange(0.9, 1.1, RandomState)
              ),
              8,
              oiDominator,
              -1,
              False)
          .Armor,
      Galaxy.GetEffectiveDifficultyLevel div 4
  );
  CreateAndEquipFuelTanks(100, 8, oiDominator);
  CreateAndEquipEngine(Round(EngineBaseSize * EquipmentSizeFactors[1]), 8, oiDominator);
  Weapon := CreateAndEquipWeapon(t_IMHO9000, Round(WeaponInfos[t_IMHO9000].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  Inc(Weapon.Range, 5 * Galaxy.GetEffectiveDifficultyLevel);
  Inc(Weapon.MaxDamage, Galaxy.GetEffectiveDifficultyLevel div 2);
  CreateAndEquipWeapon(t_MissileLauncher, Round(WeaponInfos[t_MissileLauncher].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipWeapon(t_MissileLauncher, Round(WeaponInfos[t_MissileLauncher].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  Weapon :=
      CreateAndEquipWeapon(t_Multiresonator, Round(WeaponInfos[t_Multiresonator].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  Inc(Weapon.Range, 5 * Galaxy.GetEffectiveDifficultyLevel);
  Inc(Weapon.MaxDamage, Galaxy.GetEffectiveDifficultyLevel div 2);
  if Galaxy.GetDifficultyTierIndex > 1 then
    CreateAndEquipWeapon(t_TorpedoTube, Round(WeaponInfos[t_TorpedoTube].AverageSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipDefGenerator(Round(DefGeneratorBaseSize * EquipmentSizeFactors[5]), 8, oiDominator);
  CreateAndEquipRepairRobot(
      Round(RepairRobotBaseSize * EquipmentSizeFactors[5]),
      Round(RemapClamped(Galaxy.GetEffectiveDifficultyLevel, 0, 24, 4, 8)),
      OwnerId
  );
  SetInventoryDominatorOwner;
  if (GetDefGenerator <> nil) and GetDefGenerator.HasStandardStats then
    case Galaxy.GetDifficultyTierIndex of
      0:;
      1: GetDefGenerator.Improve(ikMinor);
      2: GetDefGenerator.Improve(ikMedium);
    else
      GetDefGenerator.Improve(ikMajor);
    end;
  GetHull.Armor := Round(Galaxy.GetEffectiveDifficultyLevel / 8) + 11;
  ImproveStandardEquipment;
  RefreshDerivedStats(True);
  RefreshCurrentStanding;
  if Speed = 0 then
    raise Exception.Create(DominatorZeroSpeedError);
end;

procedure TKling.InitializeDominator(Kind: TKlingType; Planet: TPlanet; Series: TDominatorSeries);
begin
  TypeId := stKling;
  OwnerId := oiDominator;
  KlingType := Kind;
  DominatorSeries := Series;
  SetMoney(Round(Galaxy.MaxRangerWealth * DominatorShipDefinitions[Kind].InitialWealthScale));
  NodeReserve := Round((NextRandomUnitFloat(RandomState) + 0.5) * DominatorShipDefinitions[Kind].BaseNodeReserve);
  if KlingType <> ktBoss then
  begin
    CurrentStar := Planet.CurrentStar;
    CurrentStar.Ships.Add(Self);
    HomePlanet := nil;
    CurrentPlanet := Planet;
  end;
  Inc(CurrentStar.ShipTypeCounts[stKling]);
  Name := '';
  if (ModShipNameConfig <> nil) and (ModShipNameConfig.CountBlocks('Dominator') > 0) then
    Name :=
        ModShipNameConfig
                .GetBlock('Dominator')
                .GetParamValue(NextRandomIntRange(0, ModShipNameConfig.GetBlock('Dominator').GetParamCount - 1, RandomState))
            + ' '
            + '-'
            + IntToStr(Id mod 100 + 1)
            + '-';
  if Length(GetName) = 0 then
    Name :=
        LanguageDataConfig
                .GetBlock('ShipName')
                .GetBlock('Kling')
                .GetParamValue(
                    NextRandomIntRange(0, LanguageDataConfig.GetBlock('ShipName').GetBlock('Kling').GetParamCount - 1, RandomState))
            + ' '
            + '-'
            + IntToStr(Id mod 100 + 1)
            + '-';
  ActiveProgramAppliedTurn := 0;
  RefreshCombatSkills;
end;

procedure TKling.InitGenerated(Kind: TKlingType; Planet: TPlanet; Series: TDominatorSeries);
var
  ControlPercent, MinimumControl, MiddleControl, Tier, MaximumControl: Integer;
  MaximumSizeIndex, MinimumSizeIndex, Rating, WarRating, DistanceRating, Distribution: Integer;
  Roll, I, WeightSum, WeaponCount, TechLevel, ImprovementChance, Attempts: Integer;
  Equipment: TEquipment;
  WeaponType: TItemType;
  Chosen, Accepted: Boolean;

  function RandomInteger(BoundA, BoundB: Integer): Integer;
  begin
    Result := NextRandomIntRange(BoundA, BoundB, RandomState);
  end;

  function RandomEquipmentSize(BaseSize, MinimumSizeIndex, MaximumSizeIndex: Integer): Integer;
  begin
    Result :=
        RandomInteger(
            Round(BaseSize * EquipmentSizeFactors[MinimumSizeIndex] * 0.9),
            Round(BaseSize * EquipmentSizeFactors[MaximumSizeIndex])
        );
  end;

  function SizeForKind(BaseSize: Integer): Integer;
  begin
    Result := RandomEquipmentSize(BaseSize, DominatorEquipmentSizeIndices[KlingType, 1], DominatorEquipmentSizeIndices[KlingType, 0]);
  end;

  function RandomTuning(MinimumColumn, MaximumColumn: Integer): Integer;
  var
    A, B: Integer;
  begin
    A :=
        Round(
            RemapClamped(
                ControlPercent,
                MinimumControl,
                MiddleControl,
                DominatorGenerationTuning[Tier, MaximumColumn],
                DominatorGenerationTuning[Tier, MinimumColumn]
            )
        );
    B :=
        Round(
            RemapClamped(
                ControlPercent,
                MiddleControl,
                MaximumControl,
                DominatorGenerationTuning[Tier, MaximumColumn],
                DominatorGenerationTuning[Tier, MinimumColumn]
            )
        );
    A := Min(A, B);
    Result := RandomInteger(A, B);
  end;

  function InterpolatedTuning(MinimumColumn, MaximumColumn: Integer): Integer;
  begin
    Result :=
        Round(
            RemapClamped(
                ControlPercent,
                MinimumControl,
                MaximumControl,
                DominatorGenerationTuning[Tier, MaximumColumn],
                DominatorGenerationTuning[Tier, MinimumColumn]
            )
        );
  end;

begin
  InitializeDominator(Kind, Planet, Series);
  ControlPercent := Galaxy.GetFactionControlPercent(sfDominators);
  Rating := Round(125 * Galaxy.GetEffectiveDifficultyLevel + RemapClamped(Galaxy.CurrentTurn, GalaxyWarmupTurns, 22200, 0, 3000));
  WarRating := -150 * Galaxy.WarDeltaWin[sfDominators];
  DistanceRating := 0;
  for I := 0 to Galaxy.Stars.Count - 1 do
    if (CurrentStar.StarDistances[I].Star.ControlFaction <> sfDominators)
        or (CurrentStar.StarDistances[I].Star.Status.HostileFaction <> '') then
    begin
      DistanceRating := 40 * I;
      Break;
    end;
  if WarRating > 0 then
    Rating := Rating + WarRating + DistanceRating div 4
  else if WarRating + DistanceRating < 0 then
    Rating := Rating + WarRating + DistanceRating
  else
    Inc(Rating, (WarRating + DistanceRating) div 4);
  Rating := Max(0, Rating);
  Tier := Rating div 1000 + 1;
  if NextRandomIntRange(0, 1000, RandomState) < Rating mod 1000 then
    Inc(Tier);
  if Kind = ktBertor then
    Inc(Tier);
  if Kind = ktKlig then
    Dec(Tier);
  Tier := Max(1, Min(Tier, 7));
  if Galaxy.CurrentTurn >= 666 then
    if Galaxy.DominatorModLevel = 1 then
      Tier := Max(Tier, 5)
    else if Galaxy.DominatorModLevel = 2 then
      Tier := Max(Tier, 6)
    else if Galaxy.DominatorModLevel = 3 then
      Tier := Max(Tier, 7);
  MinimumControl := 1;
  MaximumControl := DominatorGenerationTuning[Tier, 1];
  MiddleControl := Round(RemapClamped(Galaxy.CurrentTurn, GalaxyWarmupTurns, 11250, MaximumControl div 4, 3 * MaximumControl div 4));
  ChameleonActive := False;
  GraphDominator := Galaxy.GraphDominatorSurfacesEnabled;
  CreateAndEquipHull(
      Round(
          RandomInteger(DominatorShipDefinitions[KlingType].MinimumHullSize, DominatorShipDefinitions[KlingType].MaximumHullSize)
              * HullCapacityScale
      ),
      RandomTuning(2, 3),
      oiDominator,
      -1,
      False
  );
  CreateAndEquipEngine(SizeForKind(EngineBaseSize), RandomTuning(10, 11), oiDominator);
  if RandomInteger(1, 100) <= InterpolatedTuning(14, 15) then
    CreateAndEquipRepairRobot(SizeForKind(RepairRobotBaseSize), RandomTuning(4, 5), oiDominator);
  if RandomInteger(1, 100) <= InterpolatedTuning(16, 17) then
    CreateAndEquipDefGenerator(SizeForKind(DefGeneratorBaseSize), RandomTuning(6, 7), oiDominator);
  TechLevel := Galaxy.TechLevel;
  CreateAndEquipFuelTanks(SizeForKind(FuelTanksBaseSize), RandomInteger(1, TechLevel), oiDominator);
  CreateAndEquipRadar(SizeForKind(RadarBaseSize), RandomInteger(1, TechLevel), oiDominator);
  CreateAndEquipScanner(SizeForKind(ScannerBaseSize), RandomInteger(1, TechLevel), oiDominator);
  CreateAndEquipCargoHook(SizeForKind(CargoHookBaseSize), RandomInteger(1, Min(TechLevel, 7)), oiDominator);
  Distribution := DominatorWeaponDistributionByTier[Tier];
  WeaponCount := RandomTuning(12, 13);
  for I := 1 to WeaponCount do
  begin
    Accepted := False;
    Attempts := 0;
    repeat
      Inc(Attempts);
      if Attempts > 1000 then
        Break;
      WeaponType := t_IndustrialLaser;
      Roll := RandomInteger(1, 100);
      Chosen := False;
      WeightSum := 0;
      while (WeaponType <= t_TorpedoTube) and not Chosen do
      begin
        Inc(WeightSum, DominatorWeaponWeights[Distribution, KlingType, WeaponType]);
        if Roll <= WeightSum then
        begin
          MaximumSizeIndex := DominatorEquipmentSizeIndices[KlingType, 0];
          MinimumSizeIndex := DominatorEquipmentSizeIndices[KlingType, 1];
          if WeaponInfos[WeaponType].ShotType = wstAreaDamage then
          begin
            MaximumSizeIndex := 2;
            MinimumSizeIndex := 1;
          end;
          Accepted :=
              not Galaxy.AreDominatorRacialWeaponsEnabled
                  or (((DominatorSeries <> dsBlazer) or not (WeaponType in [t_IMHO9000, t_Vertix]))
                      and ((DominatorSeries <> dsTerron) or not (WeaponType in [t_Vertix, t_TorpedoTube]))
                      and ((DominatorSeries <> dsKeller) or not (WeaponType in [t_IMHO9000, t_TorpedoTube])));
          if Accepted then
            CreateAndEquipWeapon(
                WeaponType,
                RandomEquipmentSize(WeaponInfos[WeaponType].AverageSize, MaximumSizeIndex, MinimumSizeIndex),
                RandomTuning(8, 9),
                oiDominator
            );
          Chosen := True;
        end;
        Inc(WeaponType);
      end;
    until Accepted;
  end;
  Roll := GetCargoFreeSpace;
  if Roll < 0 then
  begin
    Inc(GetHull.Weight, Abs(Roll));
    if GetEngine <> nil then
      GetEngine.Improve(ikAny);
  end;
  GetHull.HullPoints := GetHull.Weight;
  RefreshGraphicSize;
  RefreshDerivedStats(True);
  if (GetScanner <> nil) and (RandomInteger(1, 100) > ControlPercent) then
    GetScanner.Improve(ikAny);
  if (GetRadar <> nil) and (RandomInteger(1, 100) > ControlPercent) then
    GetRadar.Improve(ikAny);
  if (GetCargoHook <> nil) and (RandomInteger(1, 100) > ControlPercent) then
    GetCargoHook.Improve(ikAny);
  if (GetFuelTanks <> nil) and (RandomInteger(1, 100) > ControlPercent) then
    GetFuelTanks.Improve(ikAny);
  ImprovementChance := RandomTuning(18, 19);
  if ImprovementChance > 0 then
    case DominatorSeries of
      dsBlazer:
        for I := 1 to 5 do
          if (Weapons[I] <> nil) and (RandomInteger(1, 100) <= ImprovementChance) then
            Weapons[I].Improve(ikAny);
      dsKeller:
        if (GetDefGenerator <> nil) and (RandomInteger(1, 100) <= ImprovementChance) then
          GetDefGenerator.Improve(ikAny);
      dsTerron:
        if (GetRepairRobot <> nil) and (RandomInteger(1, 100) <= ImprovementChance) then
          GetRepairRobot.Improve(ikAny);
    end;
  for I := 1 to Inventory.Count - 1 do
  begin
    Equipment := Inventory[I];
    Equipment.ConditionPercent := NextRandomIntRange(5, 100, RandomState);
  end;
  SetInventoryDominatorOwner;
  RefreshDerivedStats(True);
  RefreshCurrentStanding;
end;

procedure TKling.SaveToBuffer(Buffer: TBufEC);
begin
  inherited;
  Buffer.AddAnsiChar(AnsiChar(KlingType));
  Buffer.AddAnsiChar(AnsiChar(DominatorSeries));
  Buffer.AddIntegerValue(ActiveProgramAppliedTurn);
  Buffer.AddAnsiChar(AnsiChar(ActiveProgramId));
end;

procedure TKling.LoadFromBuffer(Buffer: TBufEC; Galaxy: TGalaxy);
begin
  inherited;
  KlingType := TKlingType(Buffer.GetByte);
  DominatorSeries := TDominatorSeries(Buffer.GetByte);
  ActiveProgramAppliedTurn := Buffer.GetInt32;
  ActiveProgramId := TProgramIndex(Buffer.GetByte);
  if LoadedSaveVersion <= 147 then
    ClearRecentlyDroppedItems;
end;

procedure TKling.ResolveLoadedReferences(Galaxy: TGalaxy);
begin
  inherited;
end;

procedure TKling.NextDay;
begin
  try
    if (Integer(Seed) + Galaxy.CurrentTurn) mod 100 = 0 then
      CalculateStrength;
    AuraEffectShownThisTurn := False;
    inherited;
    if (ScriptShip <> nil) and HasScriptControl then
    begin
      ScriptNextDay;
      if (ScriptShip <> nil) and (KlingType <> ktBoss) then
        Exit;
    end;
    if KlingType = ktBoss then
    begin
      if Self = BlazerShip then
        BlazerNextDayLogic
      else if Self = KellerShip then
        KellerNextDayLogic
      else if Self = TerronShip then
        TerronNextDayLogic
      else
        NextDayLogic;
    end
    else if KlingType = ktBertor then
      MiniBossNextDayLogic
    else
      NextDayLogic;
    if (ScriptShip <> nil) and not HasScriptControl then
      ScriptNextDay;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.NextDay ' + GetFullName(' '));
      raise;
    end;
  end;
end;

procedure TKling.NextDayLogic;
var
  Stage: Integer;
  Ship: TShip;

begin
  Stage := 0;
  try
    if CurrentPlanet <> nil then
    begin
      Stage := 1;
      RepairBrokenEquipmentAtLocation;
      RefuelAtLocation;
      RefreshDerivedStats(True);
      OrderTakeoff;
    end
    else if ((BlazerShip <> nil) and (DockedTo = BlazerShip)) or ((KellerShip <> nil) and (DockedTo = KellerShip)) then
      OrderTakeoff
    else if (TerronShip <> nil) and (DockedTo = TerronShip) then
      DestroyQueued := True
    else if InNormalSpace then
    begin
      Stage := 2;
      if IsProgramActive(prgDisconnection) then
        Exit;
      AssignWeaponTargetsInStar;
      if IsProgramActive(prgInsanity) then
      begin
        MoveToRandomPatrolPoint;
        Exit;
      end;
      if (DominatorSeries = dsTerron)
          and (TerronShip <> nil)
          and not HasIndependentScriptFaction
          and (Galaxy.TerronToStarTurn >= TerronTransformationFlag) then
      begin
        if CurrentStar <> TerronShip.CurrentStar then
          OrderJump(TerronShip.CurrentStar, False)
        else
          OrderLanding(TerronShip, False);
      end
      else
      begin
        Stage := 3;
        if (Order = soFollowShip)
            and (OrderTarget <> nil)
            and (OrderTarget is TShip)
            and (OrderTarget <> EnemyShip)
            and not (TShip(OrderTarget).Order in [soMove, soJump]) then
          OrderNone(False);
        if (PartnerShip <> nil) and (PartnerShip.CurrentStar <> CurrentStar) then
          OrderJump(PartnerShip.CurrentStar, True)
        else if (PartnerShip <> nil)
            and PartnerShip.InNormalSpace
            and (PartnerShip.Order = soJump)
            and (PartnerShip.EstimateOrderTravelTurns <= 3) then
          OrderFollowShip(PartnerShip, fmFollowNear, True)
        else if (not OrderAbsolute or not (OrderTarget is TShip)) and (not (OrderTarget is TStar) or (EstimateOrderTravelTurns >= 3)) then
        begin
          Stage := 4;
          SelectEnemyShipInStar;
          Stage := 5;
          EngageEnemyShip;
          Stage := 6;
          UpdateAfterburnerState;
          Stage := 7;
          if (Order = soNone) and HasHullDamageOrBrokenEquippedItems then
            LandOnRandomFriendlyPlanet(False);
          Stage := 8;
          if (Order = soNone)
              and (CurrentStar.Id = Galaxy.KellerResearchTargetStarId)
              and (KellerShip <> nil)
              and (NextRandomIntRange(0, 99, RandomState) < 20)
              and not HasIndependentScriptFaction then
            LandOnRandomFriendlyPlanet(False);
          Stage := 9;
          if (Order = soNone)
              and (KellerShip <> nil)
              and (CurrentStar = KellerShip.CurrentStar)
              and KellerShip.InNormalSpace
              and (NextRandomIntRange(0, 99, RandomState) < 20) then
            OrderMove(KellerShip.Position, False);
          Stage := 10;
          if Order in [soNone..soMove] then
          begin
            Stage := 11;
            Ship := SelectBertorLeader;
            if Ship <> nil then
              if Sqrt(Sqr(Ship.Position.X) + Sqr(Ship.Position.Y)) > Min(8 * Ship.Speed, 2 * Speed) then
              begin
                Stage := 12;
                OrderFollowShip(Ship, fmMinWeaponRange, False);
              end;
          end;
          Stage := 13;
          if Order = soNone then
            MoveToRandomPatrolPoint;
        end;
      end;
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.NextDayLogic ' + GetFullName(' ') + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TKling.MiniBossNextDayLogic;
var
  Stage: Integer;
begin
  Stage := 0;
  try
    if CurrentPlanet <> nil then
    begin
      Stage := 1;
      RepairBrokenEquipmentAtLocation;
      RefuelAtLocation;
      RefreshDerivedStats(True);
      OrderTakeoff;
      Exit;
    end
    else if (TerronShip <> nil) and (DockedTo = TerronShip) then
    begin
      DestroyQueued := True;
      Exit;
    end
    else if DockedTo <> nil then
    begin
      OrderTakeoff;
      Exit;
    end
    else
    begin
      if not InNormalSpace then
        Exit;
      Stage := 2;
      AssignWeaponTargetsInStar;
      if (DominatorSeries = dsTerron) and (TerronShip <> nil) and (Galaxy.TerronToStarTurn >= TerronTransformationFlag) then
      begin
        if CurrentStar <> TerronShip.CurrentStar then
          OrderJump(TerronShip.CurrentStar, False)
        else
          OrderLanding(TerronShip, False);
        Exit;
      end
      else
      begin
        Stage := 3;
        if (OrderAbsolute and (OrderTarget is TShip)) or ((OrderTarget is TStar) and (EstimateOrderTravelTurns < 3)) then
          Exit;
        begin
          Stage := 4;
          SelectEnemyShipInStar;
          EngageEnemyShip;
          if (Order = soNone) and HasHullDamageOrBrokenEquippedItems then
            LandOnRandomFriendlyPlanet(False);
          if (Order = soNone)
              and (CurrentStar.Id = Galaxy.KellerResearchTargetStarId)
              and (KellerShip <> nil)
              and (NextRandomIntRange(0, 99, RandomState) < 20) then
            LandOnRandomFriendlyPlanet(False);
          if (Order = soNone)
              and (KellerShip <> nil)
              and (CurrentStar = KellerShip.CurrentStar)
              and KellerShip.InNormalSpace
              and (NextRandomIntRange(0, 99, RandomState) < 20) then
            OrderMove(KellerShip.Position, False);
          Stage := 5;
          if (Order in [soNone..soMove]) and ((CurrentStar.Id <> Galaxy.KellerResearchTargetStarId) or (KellerShip = nil)) then
            if (Galaxy.CurrentTurn + Integer(Seed)) mod (200 - 20 * Round(Galaxy.GetEffectiveDifficultyLevel / 8)) = 0 then
              RelocateBertorWithinConstellation;
          if Order = soNone then
            MoveToRandomPatrolPoint;
          Stage := 6;
          if Order <> soJump then
            if SpawnEscortShips(ktKlig, 5) > 0 then
              OrderNone(False);
        end;
      end;
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.MiniBossNextDayLogic ' + GetFullName(' ') + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TKling.BlazerNextDayLogic;
var
  Stage: Integer;
begin
  Stage := 0;
  try
    if CurrentStar.ShipTypeCounts[stKling] = CurrentStar.Ships.Count then
    begin
      Stage := 1;
      RepairBrokenEquipmentAtLocation;
      GetHull.HullPoints := GetHull.Weight;
      RefuelAtLocation;
      RefreshDerivedStats(True);
    end
    else if GetPlayer.CurrentStar <> CurrentStar then
    begin
      Stage := 2;
      RepairBrokenEquipmentAtLocation;
      GetHull.HullPoints := Max(GetHull.HullPoints, GetHull.Weight div 4);
      RefuelAtLocation;
    end;
    if InNormalSpace then
    begin
      Stage := 3;
      if Galaxy.BlazerLandingPlanetId > 0 then
      begin
        Stage := 4;
        OrderLanding(TPlanet(Galaxy.IdToPlanet(Galaxy.BlazerLandingPlanetId)), False);
      end
      else
      begin
        Stage := 5;
        CoordinateSeriesInvasions(dsBlazer);
        if not OrderAbsolute then
        begin
          Stage := 6;
          if DaysSincePlayerSeen > 3 then
            if ((Galaxy.CurrentTurn + Integer(Seed)) mod (10 - Round(Galaxy.GetEffectiveDifficultyLevel / 8)) = 0)
                and (CurrentStar.ShipTypeCounts[stKling] >= 1) then
              RetreatToReinforcedStar;
          if Order = soNone then
            MoveToRandomPatrolPoint;
        end;
        Stage := 7;
        AssignWeaponTargetsInStar;
        if not RetreatIfHullCritical and (GetPlayer.CurrentStar = CurrentStar) then
        begin
          SelectEnemyShipInStar;
          EngageEnemyShip;
        end;
      end;
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.BlazerNextDayLogic ' + GetFullName(' ') + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TKling.KellerNextDayLogic;
var
  IntervalBonus: Integer;
  Hole: THole;
  Stage: Integer;
begin
  Stage := 0;
  try
    RepairBrokenEquipmentAtLocation;
    RefuelAtLocation;
    if GetPlayer.CurrentStar <> CurrentStar then
      GetHull.HullPoints := Max(GetHull.HullPoints, GetHull.Weight div 2);
    Stage := 1;
    SelectKellerMission;
    SelectKellerReinforcementMission;
    if InNormalSpace then
    begin
      CoordinateSeriesInvasions(dsKeller);
      if (Galaxy.CountFactionStars(sfDominators) < 2)
          and (GetPlayer <> nil)
          and (GetPlayer.IsOutsideStarSpace or (GetPlayer.CurrentStar <> CurrentStar)) then
        IntervalBonus := 30
      else
        IntervalBonus := 1;
      if ((Galaxy.KellerResearchTargetStarId <> 0) and (Galaxy.KellerResearchTargetStarId <> CurrentStar.Id))
          or (Galaxy.CurrentTurn mod Galaxy.ScaleIntByTechLevel(5, IntervalBonus + 30) = 0)
          or (GetHull.HullPoints < 1300)
          or ((GetPlayer <> nil)
              and ((GetPlayer.CurrentStar = CurrentStar) or (GetPlayer.OrderTarget = CurrentStar))
              and (Galaxy.TechLevel < 7)
              and (Galaxy.GetFactionControlPercent(sfCoalition) < 70)) then
      begin
        Stage := 2;
        Hole := Galaxy.FindHoleInStarByKind(CurrentStar, 4);
        if Hole <> nil then
          if ((Hole.CreatedTurn + 3 <= Galaxy.CurrentTurn) and ((Galaxy.KellerResearchTargetStarId = 0) or (GetHull.HullPoints < 700)))
              or ((Galaxy.KellerResearchTargetStarId <> 0) and (Galaxy.KellerResearchTargetStarId <> CurrentStar.Id)) then
          begin
            OrderJumpHole(Hole, False);
            Galaxy.KellerMissionState := 4;
          end;
      end;
      Stage := 3;
      if Order = soNone then
        MoveNearKellerMissionHole;
      AssignWeaponTargetsInStar;
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.KellerNextDayLogic ' + GetFullName(' ') + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

procedure TKling.TerronNextDayLogic;
var
  Stage: Integer;
begin
  Stage := 0;
  try
    RepairBrokenEquipmentAtLocation;
    RefuelAtLocation;
    if GetPlayer.CurrentStar <> CurrentStar then
      GetHull.HullPoints := Max(GetHull.HullPoints, GetHull.Weight div 4);
    if InNormalSpace then
    begin
      if Galaxy.TerronToStarTurn > 0 then
        OrderMove(MakePointF(-100, -100), False)
      else
      begin
        Stage := 1;
        CoordinateSeriesInvasions(dsTerron);
        OrderMove(MakePointF(0, 0), False);
        Stage := 2;
        if Galaxy.TerronWeaponLockTurn = 0 then
          AssignWeaponTargetsInStar;
        if GetPlayer.CurrentStar = CurrentStar then
          SelectEnemyShipInStar;
      end;
    end;
  except
    on E: Exception do
    begin
      AddGameExceptionContext(E, 'TKling.TerronNextDayLogic ' + GetFullName(' ') + '; stage=' + IntToStr(Stage));
      raise;
    end;
  end;
end;

function TKling.SelectBertorLeader: TShip;
var
  Ship: TShip;
  I: Integer;
  Count: Cardinal;
  PlayerIsBertor: Boolean;
begin
  Result := nil;
  Count := 0;
  PlayerIsBertor :=
      (GetPlayer.CurrentStar = CurrentStar)
          and GetPlayer.InNormalSpace
          and IsPlayerCamouflageEffective(GetPlayer)
          and GetPlayer.ChameleonActive
          and (GetPlayer.ChameleonVisualType in [ktBertor]);
  if PlayerIsBertor then
  begin
    Result := GetPlayer;
    Inc(Count);
  end;
  for I := 0 to CurrentStar.Ships.Count - 1 do
  begin
    Ship := CurrentStar.Ships[I];
    if Ship.InNormalSpace
        and (Ship is TKling)
        and ((Ship as TKling).KlingType in [ktBertor])
        and ((Ship as TKling).DominatorSeries = DominatorSeries) then
    begin
      if Ship = PartnerShip then
      begin
        Result := Ship;
        Exit;
      end;
      if Count = 0 then
        Result := Ship
      else
        Result := nil;
      Inc(Count);
    end;
  end;
  if Count > 1 then
  begin
    Count := (Seed + CurrentStar.GenerationSeed) mod Count;
    if PlayerIsBertor then
    begin
      if Count = 0 then
      begin
        Result := GetPlayer;
        Exit;
      end;
      Dec(Count);
    end;
    for I := 0 to CurrentStar.Ships.Count - 1 do
    begin
      Ship := CurrentStar.Ships[I];
      if Ship.InNormalSpace
          and (Ship is TKling)
          and ((Ship as TKling).KlingType in [ktBertor])
          and ((Ship as TKling).DominatorSeries = DominatorSeries) then
      begin
        if Count = 0 then
        begin
          Result := Ship;
          Exit;
        end;
        Dec(Count);
      end;
    end;
  end;
end;

function TKling.ShouldKamikaze: Boolean;
begin
  Result := False;
  if KlingType <> ktKlig then
    Exit;
  if EnemyShip = nil then
    Exit;
  if not EnemyShip.InNormalSpace then
    Exit;
  if EnemyShip.CurrentStar <> CurrentStar then
    Exit;
  if EnemyShip.IsHullDestroyed then
    Exit;
  if AfterburnerActive then
  begin
    Result := True;
    Exit;
  end;
  if PointDistance(Position, EnemyShip.Position) > Speed * 1.5 then
    Exit;
  if ChanceToWin(EnemyShip) <= 0.2 then
    Result := True;
end;

function TKling.LandOnRandomFriendlyPlanet(OverrideScriptOrder: Boolean): Boolean;
begin
  BuildReachablePlanetQueue;
  if PlanetQueue.Count > 0 then
  begin
    OrderLanding(PlanetQueue[NextRandomIntRange(0, PlanetQueue.Count - 1, RandomState)], OverrideScriptOrder);
    Result := True;
  end
  else
    Result := False;
end;

procedure TKling.BuildReachablePlanetQueue;
var
  I: Integer;
  Planet: TPlanet;
begin
  ClearPlanetQueue;
  PlanetQueue := TList.Create;
  if (Speed <> 0) and (CurrentStar.Status.HostileFaction = '') then
    for I := 0 to CurrentStar.Planets.Count - 1 do
    begin
      Planet := CurrentStar.Planets[I];
      if (Planet.OwnerId = oiDominator)
          or ((Planet.CurrentStar.Id = Galaxy.KellerResearchTargetStarId)
              and (Planet.OwnerId <> oiUninhabited)
              and (KellerShip <> nil)) then
        PlanetQueue.Add(Planet);
    end;
end;

function TKling.CanQueueReachablePlanet(Planet: TPlanet): Boolean;
begin
  Result := Planet.OwnerId = oiDominator;
end;

function TKling.RetreatToReinforcedStar: Boolean;
const
  DominatorShipMask = [stKling];
var
  I: Integer;
  Star: TStar;
  Stars: TList;
begin
  Result := False;
  Stars := TList.Create;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if (Star <> CurrentStar)
        and (Star.Constellation.Id <> 20)
        and not IsStarProtectedByScript(Star)
        and ((Star.ShipTypeCounts[stKling] >= 10)
            or (Star.SumBestRangerRelativeStrength(DominatorShipMask)
                >= DominatorRetreatStrengthByTier[Star.Constellation.HomeDistanceTier]))
        and (Star.ShipTypeCounts[stKling] >= 6)
        and ((KellerShip = nil) or not KellerShip.InNormalSpace or (KellerShip.CurrentStar <> Star))
        and ((TerronShip = nil) or not TerronShip.InNormalSpace or (TerronShip.CurrentStar <> Star))
        and (Star.ControlFaction = sfDominators)
        and (Star.DominatorSeries = DominatorSeries)
        and (Star.Status.HostileFaction = '')
        and (Star.Battle = 0) then
      Stars.Add(Star);
  end;
  if Stars.Count > 2 then
  begin
    I := Stars.IndexOf(TransitOriginStar);
    if I > 0 then
      Stars.Delete(I); // Native retains the previous system when it occupies index zero.
  end;
  if Stars.Count > 0 then
  begin
    OrderJump(Stars[NextRandomIntRange(0, Stars.Count - 1, RandomState)], True);
    Result := True;
  end;
  Stars.Free;
end;

function TKling.RetreatIfHullCritical: Boolean;
begin
  Result := False;
  if GetHull.HullPoints <= GetHull.Weight div 3 then
  begin
    Result := True;
    if (Order <> soJump) and not RetreatToReinforcedStar then
      Result := False;
  end;
end;

function TKling.FindKellerAttackTarget: TStar;
const
  CoalitionShipMask = [stRanger..stTranclucator];
var
  I, J, Score, BestScore, Index: Integer;
  BestStar, Star, Neighbor: TStar;
begin
  BestScore := MaxInt;
  BestStar := nil;
  Index := SeededRandomIntRange(0, Galaxy.Stars.Count - 1, Cardinal(Galaxy.CurrentTurn) + Galaxy.GenerationSeed);
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    IncrementWrapped(Index, 0, Galaxy.Stars.Count - 1);
    Star := GetPlayer.CurrentStar.StarDistances[Index].Star;
    if (Star.Constellation.Id <> 20)
        and ((BlazerShip = nil) or (BlazerShip.CurrentStar <> Star))
        and ((TerronShip = nil) or (TerronShip.CurrentStar <> Star))
        and ((Star.ControlFaction <> sfDominators) or (Star.Battle <> 0)) then
      if (Galaxy.CurrentTurn > GalaxyWarmupTurns)
          or (PointDistanceSquared(Star.Position, GetPlayer.CurrentStar.Position)
              >= Sqr((1 - Galaxy.CurrentTurn / GalaxyWarmupTurns) * 70 + 35)) then
        if ((Star.Battle = 0) or (Star.DominatorSeries <> dsKeller) or (Star.ShipTypeCounts[stKling] <= 6))
            and not IsStarProtectedByScript(Star) then
        begin
          Score := 0;
          for J := 1 to Galaxy.Stars.Count - 1 do
          begin
            Neighbor := Star.StarDistances[J].Star;
            if (Neighbor.ControlFaction = sfCoalition) and (Neighbor.Status.HostileFaction = '') then
              Inc(Score, Star.StarDistances[J].Distance)
            else if Neighbor.Battle <> 0 then
              Inc(Score, 2 * Star.StarDistances[J].Distance);
          end;
          if (Star.Battle <> 0) and (Star.DominatorSeries <> dsKeller) then
            Score := Round(2 * Score);
          Score := Round(Score * RemapClamped(Star.CountShipsByTypeMask(CoalitionShipMask), 1, 10, 2, 10));
          Score := Round(Score * NextRandomFloatRange(1, 3, RandomState));
          if (GetPlayer.HomePlanet.CurrentStar = Star)
              and (Galaxy.CurrentTurn < Galaxy.InterpolateDifficulty(-1, 1.2, 1, 0.7, 0.5) * 800 + GalaxyWarmupTurns) then
            Score := MaxInt - 1;
          if Score < BestScore then
          begin
            BestScore := Score;
            BestStar := Star;
          end;
        end;
  end;
  Result := BestStar;
end;

function TKling.FindKellerReinforcementTarget: TStar;
var
  I, J, Score, BestScore, Index: Integer;
  BestStar, Star: TStar;
  Ship: TShip;
begin
  BestScore := MaxInt;
  BestStar := nil;
  Index := SeededRandomIntRange(0, Galaxy.Stars.Count - 1, Cardinal(Galaxy.CurrentTurn) + Galaxy.GenerationSeed);
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    IncrementWrapped(Index, 0, Galaxy.Stars.Count - 1);
    Star := Galaxy.Stars[Index];
    if (Star.Constellation.Id <> 20)
        and ((BlazerShip = nil) or (BlazerShip.CurrentStar <> Star))
        and ((TerronShip = nil) or (TerronShip.CurrentStar <> Star))
        and (Star.ControlFaction = sfDominators)
        and ((Star.DominatorSeries <> dsKeller) or (Star.Status.HostileFaction <> ''))
        and not IsStarProtectedByScript(Star) then
    begin
      Score := 0;
      for J := 0 to Star.Ships.Count - 1 do
      begin
        Ship := Star.Ships[J];
        if not Ship.InHyperspace and (Ship is TKling) then
          if (Ship as TKling).DominatorSeries = dsKeller then
            Dec(Score)
          else
            Inc(Score);
      end;
      if (Score >= 0) and (Score < BestScore) then
      begin
        BestScore := Score;
        BestStar := Star;
      end;
    end;
  end;
  Result := BestStar;
end;

procedure TKling.SelectKellerMission;
var
  Text: WideString;
begin
  if (Galaxy.KellerMissionState = 0) and (Galaxy.KellerLeaveTurn = 0) then
    if (Galaxy.CurrentTurn mod (NextRandomIntRange(60, 80, RandomState) + Galaxy.ScaleIntByTechLevel(20, 0)) = 0)
        or (Galaxy.CurrentTurn mod 230 = 0)
        or ((Galaxy.CurrentTurn mod NextRandomIntRange(5, 10, RandomState) = 0) and (Galaxy.CountFactionStars(sfDominators) < 2))
        or (Galaxy.KellerResearchTargetStarId <> 0) then
    begin
      if Galaxy.KellerResearchTargetStarId = 0 then
        Galaxy.KellerTargetStar := FindKellerAttackTarget
      else
        Galaxy.KellerTargetStar := Galaxy.IdToStar(Galaxy.KellerResearchTargetStarId);
      if Galaxy.KellerTargetStar <> nil then
      begin
        Galaxy.KellerMissionState := 1;
        if (GetPlayer <> nil) and (GetPlayer.CountActiveArtefacts(t_ArtefactAnalyzer) > 0) then
        begin
          Text :=
              FormatText1(
                  LocalizedColorText('Artefacts.ArtAnalyzer.KellerHole'),
                  TextHighlightColorTag,
                  '<Star>',
                  Galaxy.KellerTargetStar.Name
              );
          if Text <> '' then
            AddOrUpdatePlayerBubble(pmGalaxyNews, Galaxy.CurrentTurn, Text, '');
        end;
      end;
    end;
end;

procedure TKling.SelectKellerReinforcementMission;
begin
  if (Galaxy.KellerMissionState = 0)
      and (Galaxy.KellerResearchTargetStarId = 0)
      and (Galaxy.KellerLeaveTurn = 0)
      and (NextRandomIntRange(0, 1000, RandomState) + 1000 <= Galaxy.CurrentTurn) then
    if NextRandomIntRange(0, 10000, RandomState)
        < Galaxy.GetFactionControlPercent(sfDominators) * (100 - Galaxy.GetFactionControlPercent(sfDominators)) then
      if NextRandomIntRange(0, 1000, RandomState) > RemapClamped(Galaxy.GetDominatorSeriesControlShare(dsKeller), 0.7, 1.2, 0, 1000) then
      begin
        Galaxy.KellerTargetStar := FindKellerReinforcementTarget;
        if Galaxy.KellerTargetStar <> nil then
          Galaxy.KellerMissionState := 1;
      end;
end;

procedure TKling.OpenKellerMissionHole;
var
  Ship: TKling;
  Hole: THole;
  Angle, Radius: Single;
  I, Count, Threshold, RandomMaximum: Integer;
  Series: TDominatorSeries;

  procedure SpawnReinforcement(OrderData: Integer);
  begin
    Ship := TObject(DominatorSpawnPlanet.SpawnWeightedDominatorShip) as TKling;
    Ship.Order := soJumpHole;
    Ship.OrderTarget := Hole;
    if OrderData = 0 then
      Ship.OrderStateData := DominatorSpawnPlanet.CurrentStar.ShipTypeCounts[stKling] or $10000
    else
      Ship.OrderStateData := OrderData;
    Ship.InHyperspace := True;
    Ship.CurrentPlanet := nil;
  end;
begin
  if Galaxy.KellerMissionState = 2 then
  begin
    Galaxy.KellerMissionState := 3;
    for I := 0 to Galaxy.Holes.Count - 1 do
    begin
      Hole := Galaxy.Holes[I];
      if Hole.HoleType = 0 then
        Hole.HoleType := 3;
    end;
    Hole := THole.Create;
    Hole.InitializeGraphic('');
    Hole.Graphic.SetState(1);
    Hole.Star1 := Galaxy.KellerTargetStar;
    Hole.Star2 := Hole.Star1;
    Hole.HoleType := 4;
    Hole.CreatedTurn := Galaxy.CurrentTurn;
    Angle := HeadingDegreesToRadians(NextRandomIntRange(0, 359, RandomState));
    Radius := NextRandomIntRange(2000, 3000, RandomState);
    Hole.Position1.X := Sin(Angle) * Radius;
    Hole.Position1.Y := Cos(Angle) * Radius;
    Hole.Position2.X := 100000;
    Hole.Position2.Y := 100000;
    Galaxy.Holes.Add(Hole);
    KellerShip.OrderNone(False);
    KellerShip.Order := soJumpHole;
    KellerShip.OrderTarget := Hole;
    KellerShip.OrderStateData := $10003;
    KellerShip.InHyperspace := True;
    DominatorSpawnPlanet.CurrentStar := Hole.Star1;
    Series := Hole.Star1.DominatorSeries;
    Hole.Star1.DominatorSeries := dsKeller;
    Threshold := Round(Galaxy.GetDominatorAggressionLevel * 1.25) + 60;
    RandomMaximum := Round(Galaxy.GetDominatorAggressionLevel * 0.125) + 1;
    Count :=
        NextRandomIntRange(1, RandomMaximum, RandomState)
            + Round(RemapClamped(Galaxy.GetFactionControlPercent(sfDominators), 0, Threshold, 12, 2));
    if Galaxy.CurrentTurn >= 666 then
      if Galaxy.DominatorModLevel = 1 then
        Count := 15
      else if Galaxy.DominatorModLevel = 2 then
        Count := 17
      else if Galaxy.DominatorModLevel = 3 then
        Count := 19;
    DominatorSpawnPlanet.GenerationSeed := Seed;
    DominatorSpawnPlanet.RandomState := RandomState;
    for I := 1 to Count do
      SpawnReinforcement(I + 1);
    Hole.Star1.DominatorSeries := Series;
  end;
end;

function TKling.RelocateBertorWithinConstellation: Boolean;
var
  I: Integer;
  Star: TStar;
  Stars: TList;
  Constellation: TConstellation;
  EscortCount: Integer;
  Ship: TShip;
begin
  Result := False;
  Constellation := CurrentStar.Constellation;
  if Constellation.Id = 20 then
    Exit;
  EscortCount := 0;
  for I := 0 to CurrentStar.Ships.Count - 1 do
  begin
    Ship := CurrentStar.Ships[I];
    if not Ship.InNormalSpace then
      Continue;
    if not (Ship is TKling) then
    begin
      if not IsPlayerCamouflageEffective(Ship) then
        Exit;
    end
    else
    begin
      if TKling(Ship).DominatorSeries <> DominatorSeries then
        Exit;
      if (TKling(Ship).KlingType in [ktEquantor..ktShtip]) and (Ship <> Self) then
        Inc(EscortCount);
    end;
  end;
  if EscortCount < 2 then
    Exit;
  Stars := TList.Create;
  for I := 0 to Constellation.Stars.Count - 1 do
  begin
    Star := Constellation.Stars[I];
    if (Star <> CurrentStar)
        and not IsStarProtectedByScript(Star)
        and (Star.ShipTypeCounts[stKling] >= 6)
        and ((KellerShip = nil) or not KellerShip.InNormalSpace or (KellerShip.CurrentStar <> Star))
        and ((TerronShip = nil) or not TerronShip.InNormalSpace or (TerronShip.CurrentStar <> Star))
        and ((BlazerShip = nil) or not BlazerShip.InNormalSpace or (BlazerShip.CurrentStar <> Star))
        and (Star.ControlFaction in [sfDominators])
        and (Star.DominatorSeries = DominatorSeries)
        and (Star.Battle = 0)
        and (Star.Status.HostileFaction = '') then
      Stars.Add(Star);
  end;
  if Stars.Count > 2 then
  begin
    I := Stars.IndexOf(TransitOriginStar);
    if I >= 0 then
      Stars.Delete(I);
  end;
  if Stars.Count > 0 then
  begin
    OrderJump(Stars[NextRandomIntRange(0, Stars.Count - 1, RandomState)], True);
    Result := True;
  end;
  Stars.Free;
end;

function TKling.SpawnEscortShips(Kind: TKlingType; DesiredCount: Integer): Integer;
var
  Series: TDominatorSeries;
  I, EscortCount, SpawnTimer: Integer;
  Ship: TShip;
begin
  Result := 0;
  if DesiredCount < 1 then
    Exit;
  EscortCount := 0;
  for I := 0 to CurrentStar.Ships.Count - 1 do
    if TShip(CurrentStar.Ships[I]).PartnerShip = Self then
      Inc(EscortCount);
  if TransitOriginStar <> nil then
    for I := 0 to TransitOriginStar.Ships.Count - 1 do
      if TShip(TransitOriginStar.Ships[I]).PartnerShip = Self then
        Inc(EscortCount);
  if NextRandomIntRange(0, 2 * DesiredCount, RandomState) < DesiredCount - EscortCount then
    Exit;
  DominatorSpawnPlanet.CurrentStar := CurrentStar;
  Series := CurrentStar.DominatorSeries;
  CurrentStar.DominatorSeries := DominatorSeries;
  SpawnTimer := CurrentStar.DaysSinceLastNpcShipSpawn;
  DominatorSpawnPlanet.GenerationSeed := Seed;
  DominatorSpawnPlanet.RandomState := Seed;
  while Result + EscortCount < DesiredCount do
  begin
    Ship := DominatorSpawnPlanet.SpawnDominatorShip(Kind);
    if Ship = nil then
      Break;
    Inc(Result);
    Ship.PartnerShip := Self;
    Ship.Position.X := Position.X;
    Ship.Position.Y := Position.Y;
    Ship.CurrentPlanet := nil;
    Ship.DockedTo := Self;
    Ship.OrderTakeoff;
    Ship.MovementDirection := PointBearingDegrees(Ship.Position, Ship.OrderDestination);
  end;
  CurrentStar.DominatorSeries := Series;
  CurrentStar.DaysSinceLastNpcShipSpawn := SpawnTimer;
end;

procedure TKling.CoordinateSeriesInvasions(Series: TDominatorSeries);
var
  TargetStar: TStar;
  TargetCount, NonDominatorCount, OtherSeriesCount, Action: Integer;
  Origin: TStar;
  NearbyRange, OriginCount: Integer;
  TargetStrength, NonDominatorStrength, OtherSeriesStrength, OriginStrength: Extended;
  SendCount, SendIndex, Sent: Integer;
  Ship: TShip;
  ControlPercent: Byte;
  Chance, MinimumPopulation, I, Attempts, NearbyIndex: Integer;
  Strength: Extended;
  BaseChance, ControlThreshold: Integer;

  function NonDominatorDistanceIndex(Star: TStar): Integer;
  var
    I: Integer;
  begin
    Result := 1000;
    for I := 0 to Galaxy.Stars.Count - 1 do
      if (Star.StarDistances[I].Star.ControlFaction <> sfDominators) and (Star.StarDistances[I].Star.Status.HostileFaction = '') then
      begin
        Result := I;
        Exit;
      end;
  end;

  function OtherSeriesDistanceIndex(Star: TStar): Integer;
  var
    I: Integer;
    OtherStar: TStar;
  begin
    Result := 1000;
    for I := 0 to Galaxy.Stars.Count - 1 do
    begin
      OtherStar := Star.StarDistances[I].Star;
      if (OtherStar.ControlFaction <> sfDominators) or (Series <> OtherStar.DominatorSeries) or (OtherStar.Status.HostileFaction <> '') then
      begin
        Result := I;
        Exit;
      end;
    end;
  end;

  procedure ChooseAction;

    function TargetIsNotTerron: Boolean;
    begin
      Result := True;
      if (TerronShip <> nil) and (TerronShip.CurrentStar = TargetStar) then
        Result := False;
    end;
  begin
    // Actions 1/3 reinforce; 2/7 rebalance; 4/6 invade; 5 supports an existing foothold.
    if (Series = dsTerron)
        and (TerronShip.CurrentStar = TargetStar)
        and ((TargetCount < NonDominatorCount) or (TargetCount < OtherSeriesCount)) then
      Action := 1
    else if TargetStar.ControlFaction = sfDominators then
    begin
      if (TargetStar.DominatorSeries = Series) and (TargetStar.Status.HostileFaction = '') then
      begin
        if OtherSeriesDistanceIndex(Origin) > NearbyRange then
          if (OtherSeriesDistanceIndex(Origin) > OtherSeriesDistanceIndex(TargetStar))
              and (OtherSeriesCount = 0)
              and (TargetCount > 0)
              and (OriginCount > TargetCount * 0.8) then
            Action := 7;
        if (OtherSeriesCount = 0) and (TargetCount > 0) and (OriginCount > 4 * TargetCount) then
          Action := 2;
        if (TargetCount < NonDominatorCount) or (TargetStrength < NonDominatorStrength) then
          Action := 3;
        if ((TargetCount < OtherSeriesCount) or (TargetStrength < OtherSeriesStrength))
            and (NextRandomIntRange(0, 1000, RandomState) + 1000 < Galaxy.CurrentTurn) then
          if NextRandomIntRange(0, 1000, RandomState) > Galaxy.GetDominatorSeriesControlShare(Series) * 1000 then
            Action := 3;
      end
      else
      begin
        if (TargetCount > 0) and ((TargetCount < OtherSeriesCount) or (TargetStrength < OtherSeriesStrength)) then
          Action := 5;
        if (Series <> dsKeller)
            and TargetIsNotTerron
            and (TargetCount = 0)
            and ((OriginCount > 3 * OtherSeriesCount)
                or ((NonDominatorDistanceIndex(Origin) > NearbyRange) and (OriginCount > OtherSeriesCount * 0.6)))
            and (NextRandomIntRange(0, 1000, RandomState) + 1000 < Galaxy.CurrentTurn) then
          if NextRandomIntRange(0, 1400, RandomState) > Galaxy.GetDominatorSeriesControlShare(Series) * 1000 then
            Action := 4;
      end;
    end
    else
    begin
      if (TargetCount > 0) and ((TargetCount < NonDominatorCount) or (TargetStrength < NonDominatorStrength)) then
        Action := 5;
      if (Series <> dsKeller)
          and (TargetCount = 0)
          and (OtherSeriesCount = 0)
          and ((NonDominatorCount < OriginCount) or (NonDominatorStrength < OriginStrength)) then
        Action := 6;
    end;
  end;

  procedure SendShips;
  var
    Text: WideString;
  begin
    if Action = 2 then
      SendCount := OriginCount div 4
    else if Action = 7 then
      SendCount := OriginCount div 6
    else
      SendCount := OriginCount - OriginCount div 4;
    SendIndex := 0;
    Sent := 0;
    // Native <= deliberately permits one more ship than SendCount.
    while (SendIndex < Origin.Ships.Count) and (Sent <= SendCount) and (SendCount > 0) do
    begin
      Ship := Origin.Ships[SendIndex];
      Inc(SendIndex);
      if (Ship is TKling)
          and ((Ship as TKling).DominatorSeries = Series)
          and not Ship.OrderAbsolute
          and not Ship.IsOutsideStarSpace
          and (Ship <> BlazerShip)
          and (Ship <> KellerShip)
          and (Ship <> TerronShip)
          and ((Ship as TKling).KlingType in [ktEquantor..ktShtip])
          and ((Ship as TKling).ActiveProgramAppliedTurn <= 0) then
      begin
        Ship.OrderJump(TargetStar, True);
        Inc(Sent);
      end;
    end;
    if (Action = 6) and (Sent > 0) and (TargetStar.ControlFaction <> sfDominators) and (TargetStar.Status.HostileFaction = '') then
      if (GetPlayer <> nil) and (GetPlayer.CountActiveArtefacts(t_ArtefactAnalyzer) > 0) then
      begin
        Text := FormatText1(LocalizedText('Artefacts.ArtAnalyzer.AttackDomik'), TextHighlightColorTag, '<Star>', TargetStar.Name);
        if Text <> '' then
          AddOrUpdatePlayerBubble(pmGalaxyNews, Galaxy.CurrentTurn, Text, '');
      end;
  end;
begin
  if GetPlayer = nil then
    Exit;
  ControlPercent := Galaxy.GetFactionControlPercent(sfDominators);
  BaseChance := Round(Galaxy.ScaleDifficultyExponentially(Galaxy.GetDominatorAggressionLevel, 10, 2));
  ControlThreshold := Round(5 * Galaxy.GetDominatorAggressionLevel / 8) + 80;
  Chance := Round(RemapClamped(ControlPercent, 1, ControlThreshold, BaseChance, 0));
  Chance := Round(Chance * RemapClamped(Galaxy.WarDeltaWin[sfDominators], 0, 10, 1, 0.3));
  if Galaxy.CurrentTurn >= 666 then
    if Galaxy.DominatorModLevel = 1 then
      Chance := 400
    else if Galaxy.DominatorModLevel = 2 then
      Chance := 600
    else if Galaxy.DominatorModLevel = 3 then
      Chance := 800;
  if Chance = 0 then
    Exit;
  case Series of
    dsKeller: NearbyRange := 9;
    dsBlazer: NearbyRange := 8;
    dsTerron: NearbyRange := 7;
  end;
  case Series of
    dsKeller: MinimumPopulation := 11;
    dsBlazer: MinimumPopulation := 9;
    dsTerron: MinimumPopulation := 7;
  end;
  I := 0;
  while I <= Galaxy.Stars.Count - 1 do
  begin
    Origin := Galaxy.Stars[I];
    Inc(I);
    if (Origin.ControlFaction = sfDominators)
        and (Origin.Battle = 0)
        and (Origin.DominatorSeries = Series)
        and (Origin.Status.HostileFaction = '') then
      if (NextRandomIntRange(1, 1000, Galaxy.RandomState) <= Chance)
          and (Origin.CountForcesByOwnerGroups(Strength, True, False, True, True) <= 0)
          and (Origin.CountDominatorForces(Series, False, True, Strength) <= 0) then
      begin
        OriginCount := Origin.CountDominatorForces(Series, True, False, OriginStrength);
        if OriginCount >= MinimumPopulation then
        begin
          Action := 0;
          Attempts := NearbyRange;
          NearbyIndex := NextRandomIntRange(1, NearbyRange, Galaxy.RandomState);
          while (Attempts > 0) and (Action = 0) do
          begin
            TargetStar := Origin.StarDistances[NearbyIndex].Star;
            NearbyIndex := IncrementWrapped(NearbyIndex, 1, NearbyRange);
            Dec(Attempts);
            if (TargetStar.Constellation.Id <> 20) and (TargetStar <> Origin) and not IsStarProtectedByScript(TargetStar) then
              if (Galaxy.CurrentTurn > GalaxyWarmupTurns)
                  or ((GetPlayer.CurrentStar <> TargetStar)
                      and (PointDistanceSquared(TargetStar.Position, GetPlayer.CurrentStar.Position)
                          >= Sqr((1 - Galaxy.CurrentTurn / GalaxyWarmupTurns) * 70 + 35))) then
                if (BlazerShip = nil) or (Galaxy.BlazerLandingPlanetId = 0) or (BlazerShip.CurrentStar <> TargetStar) then
                begin
                  TargetCount := TargetStar.CountDominatorForces(Series, False, False, TargetStrength);
                  OtherSeriesCount := TargetStar.CountDominatorForces(Series, False, True, OtherSeriesStrength);
                  NonDominatorCount := TargetStar.CountForcesByOwnerGroups(NonDominatorStrength, True, False, True, True);
                  ChooseAction;
                  if ((Action <> 6) and (Action <> 5) and (Action <> 3))
                      or (NextRandomIntRange(1, 60, RandomState) > TargetStar.PlayerPresenceLevel) then
                    if Action <> 0 then
                      SendShips;
                end;
          end;
        end;
      end;
  end;
end;

procedure TKling.MoveToRandomPatrolPoint;
var
  Planet: TPlanet;
  Polar: TPolarPoint;
begin
  Planet := CurrentStar.Planets[0];
  Polar := Planet.Orbit;
  Polar.AngleDegrees := NextRandomIntRange(0, 359, RandomState);
  if (NextRandomIntRange(0, 50, RandomState) = 0) and (4 * Galaxy.GetAIJunkToleranceLevel < CurrentStar.Items.Count) then
    Polar.Radius := CurrentStar.ComputeMapDiameter / 2;
  OrderMove(PolarToPoint(Polar), False);
end;

procedure TKling.MoveNearKellerMissionHole;
var
  Destination: TPointF;
  Hole: THole;
  Angle, Radius: Single;
begin
  Hole := Galaxy.FindHoleInStarByKind(CurrentStar, 4);
  if Hole <> nil then
  begin
    if Hole.Star1 = CurrentStar then
      Destination := Hole.Position1
    else
      Destination := Hole.Position2;
    Angle := HeadingDegreesToRadians(NextRandomIntRange(0, 359, RandomState));
    Radius := NextRandomIntRange(100, 150, RandomState);
    Destination.X := Destination.X + Sin(Angle) * Radius;
    Destination.Y := Destination.Y - Cos(Angle) * Radius;
    OrderMove(Destination, False);
  end;
end;

procedure TKling.RepairBrokenEquipmentAtLocation;
var
  I: Integer;
  Equipment: TEquipment;
begin
  if CurrentPlanet <> nil then
    GetHull.HullPoints := GetHull.Weight;
  for I := 1 to Inventory.Count - 1 do
  begin
    Equipment := Inventory[I];
    if (Equipment.BrokenFlag <> 0) or (Equipment.ConditionPercent < 10) then
      Equipment.Repair;
  end;
end;

function TKling.GetHomeStar: TStar;
begin
  Result := nil;
end;

function TKling.GetName: WideString;
begin
  Result := Name;
end;

function TKling.GetFullName(const Separator: WideString): WideString;
var
  Path, Text: WideString;
begin
  if TypeNameOverrideKey <> '' then
  begin
    Path := 'ShipType.Dominator.' + DominatorSeriesNames[DominatorSeries] + '.' + TypeNameOverrideKey;
    if LanguageDataConfig.CountParamsByPath(Path) > 0 then
      Text := LocalizedText(Path)
    else
      Text := LocalizedText('ShipType.TypeName.' + TypeNameOverrideKey);
    if Text <> '' then
      Result := Text + Separator + Name
    else
      Result := Name;
  end
  else if KlingType = ktBoss then
    Result := DominatorShipDefinitions[KlingType].DisplayNames[DominatorSeries]
  else
    Result := DominatorShipDefinitions[KlingType].DisplayNames[DominatorSeries] + Separator + Name;
end;

function TKling.GetGreetingShipCategory: TGreetingShipCategory;
begin
  Result := gscKling;
end;

function TKling.GetDominantCareer: TRangerCareer;
begin
  Result := rcWarrior;
end;

function TKling.GetStrengthScaledPirateStatus: TPercent;
begin
  Result := 100;
end;

function TKling.GetDesiredCargoFreeSpace: Integer;
begin
  Result := 0;
end;

function TKling.IsProgramActive(ProgramId: TProgramIndex): Boolean;
begin
  Result := (ActiveProgramAppliedTurn > 0) and (ProgramId = ActiveProgramId);
end;

procedure TKling.RefuelAtLocation;
begin
  if GetFuelTanks <> nil then
    GetFuelTanks.Fuel := GetFuelTanks.Capacity;
end;

procedure TKling.SetInventoryDominatorOwner;
var
  I: Integer;
  Equipment: TEquipment;
begin
  for I := 0 to Inventory.Count - 1 do
  begin
    Equipment := Inventory[I];
    Equipment.OwnerId := oiDominator;
    Equipment.DominatorSeries := DominatorSeries;
  end;
end;

procedure TKling.ImproveStandardEquipment;
var
  I: Integer;
  Equipment: TEquipment;
begin
  for I := 0 to Inventory.Count - 1 do
  begin
    Equipment := Inventory[I];
    if Equipment.HasStandardStats and (NextRandomUnitFloat(RandomState) < 0.25) then
      case Galaxy.GetDifficultyTierIndex of
        0:
          if NextRandomUnitFloat(RandomState) < 0.8 then
            Equipment.Improve(ikMinor)
          else
            Equipment.Improve(ikAny);
        1:
          if NextRandomUnitFloat(RandomState) < 0.6 then
            Equipment.Improve(ikMinor)
          else
            Equipment.Improve(ikAny);
        2:
          if NextRandomUnitFloat(RandomState) < 0.6 then
            Equipment.Improve(ikMedium)
          else
            Equipment.Improve(ikAny);
        3:
          if NextRandomUnitFloat(RandomState) < 0.6 then
            Equipment.Improve(ikMajor)
          else
            Equipment.Improve(ikAny);
      else
        Equipment.Improve(ikMajor);
      end;
  end;
end;

function TKling.RelationToNonRanger(Ship: TShip): Byte;
begin
  if Ship is TKling then
    if (Ship as TKling).DominatorSeries = DominatorSeries then
      Result := 100
    else
      Result := 40
  else
    Result := 0;
  if CurrentStanding = ssNeutral then
    Result := 100;
end;

function TKling.RelationToRanger(Ranger: Pointer): Byte;
begin
  Result := 0;
  if CurrentStanding = ssNeutral then
    Result := 100;
end;

procedure TKling.ChangeRelationToRanger(Ranger: Pointer; Amount: Integer);
begin
end;

procedure TKling.ReactToAttack(Attacker: TShip);
begin
  if Attacker.OwnerId <> oiDominator then
    EnemyShip := Attacker
  else if (Attacker as TKling).DominatorSeries <> DominatorSeries then
    EnemyShip := Attacker;
end;

function TKling.RecomputeFearState: Boolean;
begin
  Result := False;
end;

function TKling.AcceptsRansomDemandFrom(Ship: TShip): Boolean;
begin
  Result := False;
end;

function TKling.TrustsAttackRequester(Ship: TShip): Boolean;
begin
  Result := False;
end;

function TKling.AcceptsAppealFrom(Ship: TShip): Boolean;
begin
  Result := Ship.OwnerId = OwnerId;
end;

procedure TKling.AssignWeaponTargetsInStar;
var
  I, J, Assigned: Integer;
  Ship: TShip;
  Weapon: TWeapon;
  Item: TItem;
  Asteroid: TAsteroid;
  Distance: Single;
  Missile: TMissile;
begin
  for I := 1 to WeaponCount do
  begin
    Weapon := Weapons[I];
    Weapon.Target := nil;
  end;
  Assigned := 0;
  if (EnemyShip <> nil) and (EnemyShip.CurrentStar = CurrentStar) and EnemyShip.InNormalSpace then
    for J := 1 to WeaponCount do
    begin
      Weapon := Weapons[J];
      if (Weapon.Target = nil) and IsEquipmentUsable(Weapon) then
        if PointDistanceSquared(Position, EnemyShip.Position) <= Sqr(GetWeaponRange(Weapon)) then
        begin
          Weapon.Target := EnemyShip;
          Inc(Assigned);
          if (Assigned = WeaponCount) and not (KlingType in [ktBoss..ktUrgant, ktBertor]) then
            Exit;
        end;
    end;
  for I := 0 to CurrentStar.Ships.Count - 1 do
  begin
    Ship := CurrentStar.Ships[I];
    if Ship.InNormalSpace
        and (Ship <> Self)
        and ((RelationToShip(Ship) <= 50) or IsProgramActive(prgInsanity))
        and not IsPlayerCamouflageEffective(Ship) then
      for J := 1 to WeaponCount do
      begin
        Weapon := Weapons[J];
        if ((Weapon.Target = nil) or (Weapon.GetWeaponInfo.ShotType = wstAreaDamage)) and IsEquipmentUsable(Weapon) then
          if PointDistanceSquared(Position, Ship.Position) <= Sqr(GetWeaponRange(Weapon)) then
          begin
            if Weapon.Target = nil then
            begin
              Weapon.Target := Ship;
              Inc(Assigned);
              if (Assigned = WeaponCount) and not (KlingType in [ktBoss..ktUrgant, ktBertor]) then
                Exit;
            end
            else if TShip(Weapon.Target).GetHull.HullPoints < Ship.GetHull.HullPoints then
              Weapon.Target := Ship;
          end;
      end;
  end;
  if Assigned >= WeaponCount then
    Exit;
  for I := 0 to CurrentStar.Missiles.Count - 1 do
  begin
    Missile := CurrentStar.Missiles[I];
    if (Missile.Target = Self) and (Missile.OwnerShip <> Self) then
      for J := 1 to WeaponCount do
      begin
        Weapon := Weapons[J];
        if not (Weapon.GetWeaponInfo^.ShotType in [wstTorpedo..wstRocket]) and (Weapon.Target = nil) and IsEquipmentUsable(Weapon) then
          if PointDistanceSquared(Position, Missile.Position) <= Sqr(GetWeaponRange(Weapon)) then
          begin
            Weapon.Target := Missile;
            Inc(Assigned);
            if Assigned = WeaponCount then
              Exit;
            Break;
          end;
      end;
  end;
  for I := 0 to CurrentStar.Items.Count - 1 do
  begin
    Item := CurrentStar.Items[I];
    if ((Item.ScriptItem = nil) or (TScriptItem(Item.ScriptItem).Name = '')) and CanSafelyDetonateItem(Item) then
      for J := 1 to WeaponCount do
      begin
        Weapon := Weapons[J];
        if not (Weapon.GetWeaponInfo.ShotType in [wstTorpedo..wstRocket]) and (Weapon.Target = nil) and IsEquipmentUsable(Weapon) then
          if PointDistanceSquared(Position, Item.Position) <= Sqr(GetWeaponRange(Weapon)) then
          begin
            Weapon.Target := Item;
            Inc(Assigned);
            if Assigned = WeaponCount then
              Exit;
            Break;
          end;
      end;
  end;
  if GetPlayer.CurrentStar = CurrentStar then
    for I := 0 to CurrentStar.Asteroids.Count - 1 do
    begin
      Asteroid := CurrentStar.Asteroids[I];
      Distance := PointDistanceSquared(Position, Asteroid.Position);
      if Distance <= AsteroidTargetRangeSquared then
        for J := 1 to WeaponCount do
        begin
          Weapon := Weapons[J];
          // Native asteroid targeting can overwrite an existing assignment.
          if not (Weapon.GetWeaponInfo^.ShotType in [wstAreaDamage..wstRocket]) and IsEquipmentUsable(Weapon) then
            if Sqr(GetWeaponRange(Weapon)) >= Distance then
            begin
              Weapon.Target := Asteroid;
              Inc(Assigned);
              if Assigned = WeaponCount then
                Exit;
              Break;
            end;
        end;
    end;
end;

procedure TKling.DetectAttackingPlayer(Attacker: TShip);
begin
  if (GetPlayer = Attacker)
      and (Attacker.CurrentStar = CurrentStar)
      and not TPlayer(Attacker).ChameleonDetected[DominatorSeries]
      and (GetPlayer.ChameleonLogic[DominatorSeries] < 2)
      and not HasIndependentScriptFaction then
  begin
    TPlayer(Attacker).ChameleonDetected[DominatorSeries] := True;
    if TPlayer(Attacker).ChameleonActive and (TPlayer(Attacker).ChameleonSeries = DominatorSeries) then
      AddOrUpdatePlayerBubble(pmGalaxyNews, Galaxy.CurrentTurn, LocalizedText('ShipInfo.AddInfo.Chameleon.Detect'), '');
  end;
end;

function TKling.IsPlayerCamouflageEffective(Ship: TShip): Boolean;
begin
  Result := False;
  if (GetPlayer <> nil)
      and (GetPlayer = Ship)
      and not HasIndependentScriptFaction
      and not Ship.IsOutsideStarSpace
      and (not TPlayer(Ship).ChameleonDetected[DominatorSeries] or (GetPlayer.ChameleonLogic[DominatorSeries] >= 2)) then
  begin
    if (not TPlayer(Ship).ChameleonActive or (TPlayer(Ship).ChameleonSeries <> DominatorSeries))
        and (GetPlayer.ChameleonLogic[DominatorSeries] = 0) then
      TPlayer(Ship).ChameleonDetected[DominatorSeries] := True
    else
      Result := True;
  end;
{$IFDEF NATIVE_MERCS_RENOVATION}
  if MercRelay(Ship) then
    Result := True;
{$ENDIF}
end;

procedure TKling.SelectEnemyShipInStar;
var
  I: Integer;
  Ship: TShip;
  Distance, BestDistance: Double;
begin
  if (EnemyShip = nil)
      or (EnemyShip.CurrentStar <> CurrentStar)
      or (Speed * Speed < PointDistanceSquared(Position, EnemyShip.Position))
      or (not EnemyShip.InNormalSpace and (not EnemyShip.IsDocked or (EnemyShip.ConsecutiveDockedDays >= 2))) then
    if UsableWeaponCount <> 0 then
    begin
      EnemyShip := nil;
      BestDistance := 100000;
      for I := 0 to CurrentStar.Ships.Count - 1 do
      begin
        Ship := CurrentStar.Ships[I];
        if Ship.InNormalSpace then
        begin
          if HasIndependentScriptFaction then
          begin
            if Ship.HasIndependentScriptFaction and (TScriptShip(ScriptShip).StateText = TScriptShip(Ship.ScriptShip).StateText) then
              Continue;
          end
          else if ((Ship.OwnerId = oiDominator)
                  and ((Ship as TKling).DominatorSeries = DominatorSeries)
                  and (Ship.CurrentStanding <> ssCustom))
              or IsPlayerCamouflageEffective(Ship) then
            Continue;
          if (EnemyShip = nil)
              or not (Ship.TypeId in [rstRangerCenter..rstCustomStation])
              or (EnemyShip.TypeId in [rstRangerCenter..rstCustomStation]) then
          begin
            Distance := PointDistance(Position, Ship.Position);
            if NextRandomFloatRange(0.3, 3, RandomState) * BestDistance > Distance then
            begin
              EnemyShip := Ship;
              BestDistance := Distance;
            end;
          end;
        end;
      end;
    end;
end;

procedure TKling.EngageEnemyShip;
begin
  if Order = soFollowShip then
    OrderNone(False);
  if (EnemyShip <> nil) and (EnemyShip.CurrentStar = CurrentStar) then
    if EnemyShip.InNormalSpace then
      if ShouldKamikaze then
        OrderFollowShip(EnemyShip, fmKamikaze, False)
      else
        OrderFollowShip(EnemyShip, fmMinWeaponRange, False)
    else if EnemyShip.CurrentPlanet <> nil then
      OrderMove(EnemyShip.CurrentPlanet.GetPosition, False);
end;

procedure TKling.UpdateAfterburnerState;
begin
  AfterburnerActive := ShouldKamikaze and (GetSlotCount(sskAfterburner) > 0) and (GetEngine <> nil) and (GetEngine.ConditionPercent > 10);
  RefreshDerivedStats(True);
end;

procedure TKling.ProcessCombatDialogue;
begin
end;

procedure TKling.ReactToExtortionDemand(Ranger: Pointer);
begin
end;

function TKling.BuildMoneyExtortionResponse(OtherShip: TShip; var Response: WideString; DemandedAmount: Integer): Boolean;
begin
  Result := False;
end;

function TKling.BuildCargoExtortionResponse(OtherShip: TShip; var Response: WideString): Boolean;
begin
  Result := False;
end;

function TKling.BuildTrucePaymentResponse(OtherShip: TShip; var Response: WideString; OfferedAmount: Integer): Boolean;
begin
  Result := False;
end;

function TKling.BuildAttackRequestResponse(Requester: TShip; var Response: WideString; Target: TShip): Boolean;
begin
  Result := False;
end;

function TKling.AcceptPartnershipOffer(OtherShip: TShip; var Response: WideString; PaymentAmount: Integer): Boolean;
begin
  Result := False;
  Response := 'Not supporting';
end;

function TKling.BuildPartnershipOfferResponse(OtherShip: TShip; var Response: WideString; PaymentAmount: Integer): Boolean;
begin
  Result := False;
  Response := 'Not supporting';
end;

procedure TKling.RefreshCombatSkills;
var
  Percent: Byte;
  Lower, Upper, Maximum, Minimum, Threshold, StartPercent, MidPercent: Integer;
begin
  if KlingType = ktBoss then
  begin
    BaseSkills[psAccuracy] := 6;
    BaseSkills[psManeuverability] := 6;
    BaseSkills[psLeadership] := 6;
  end
  else
  begin
    FreeExperience := Galaxy.CurrentTurn;
    Minimum := 0;
    Maximum := Round(Galaxy.InterpolateDifficulty(-1, 2, 3, 4, 6));
    Maximum := Min(Maximum, 6);
    Threshold := Round(Galaxy.GetEffectiveDifficultyLevel * 1.25) + 65;
    if Galaxy.CurrentTurn >= 666 then
      if Galaxy.DominatorModLevel = 1 then
      begin
        Maximum := 6;
        Minimum := 1;
        Threshold := 100;
      end
      else if Galaxy.DominatorModLevel = 2 then
      begin
        Maximum := 6;
        Minimum := 3;
        Threshold := 100;
      end
      else if Galaxy.DominatorModLevel = 3 then
      begin
        Maximum := 6;
        Minimum := 5;
        Threshold := 100;
      end;
    StartPercent := 1;
    MidPercent := Threshold div 2;
    Percent := Galaxy.GetFactionControlPercent(sfDominators);
    Lower := Round(RemapClamped(Percent, StartPercent, MidPercent, Maximum, Minimum));
    Upper := Round(RemapClamped(Percent, MidPercent, Threshold, Maximum, Minimum));
    Lower := Min(Lower, Upper);
    BaseSkills[psAccuracy] := NextRandomIntRange(Lower, Upper, RandomState);
    BaseSkills[psManeuverability] := NextRandomIntRange(Lower, Upper, RandomState);
    BaseSkills[psTechnical] := 6;
  end;
  TechKnowledge := 8;
end;

function TKling.CalculateSpeed: Integer;
var
  Speed: Integer;
begin
  Speed := inherited CalculateSpeed;
  if KlingType = ktBoss then
    Speed := Max(350, Speed);
  Result := Speed;
end;

function TKling.HasNearbyBertorAura: Boolean;
var
  I: Integer;
  Ship: TShip;
begin
  Result := False;
  if KlingType = ktBoss then
    Exit;
  if KlingType = ktBertor then
    Exit;
  if HasIndependentScriptFaction then
    Exit;
  for I := 0 to CurrentStar.Ships.Count - 1 do
  begin
    Ship := CurrentStar.Ships[I];
    if (Ship is TKling)
        and ((Ship as TKling).KlingType = ktBertor)
        and ((Ship as TKling).DominatorSeries = DominatorSeries)
        and (Ship <> Self)
        and Ship.InNormalSpace
        and not Ship.IsHullDestroyed
        and (PointDistance(Position, Ship.Position) <= 500) then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

procedure TKling.RefreshCurrentStanding;
var
  StandingMode: TScriptStandingOverrideMode;
begin
  StandingMode := GetScriptStandingOverrideMode;
  if StandingMode = ssmCustomFaction then
    CurrentStanding := ssCustom
  else if StandingMode <> ssmFixed then
    if (Self = BlazerShip) and (Galaxy.BlazerLandingPlanetId <> 0) then
      CurrentStanding := ssNeutral
    else
      CurrentStanding := ssDominator;
end;

end.
