unit FemAgent;

{$I GameOptions.inc}

interface

{$IFDEF NATIVE_FEM_AGENT}
uses
  aShip;

procedure RegisterFemAgent;
procedure ResetFemAgent;
function FemAgentEnabled: Boolean;
function IsFemaleAgent(Ship: TShip): Boolean;
function FemAgentTalkPrefix(Ship: TShip): WideString;
function FemAgentCharacterSuffix(Ship: TShip): WideString;
function FemAgentGreetingKey(Ship: TShip; const Key: WideString): WideString;
{$ENDIF}

implementation

{$IFDEF NATIVE_FEM_AGENT}
uses
  EC_Expression,
  NativeScriptLibrary,
  GameObjectRegistry,
  aConst,
  aGalaxy,
  aGalaxyStruct,
  GR_Main;

const
  GreetingPrefix = 'ShipGreetings.Standart.';
  DefaultVariant = 'Female';

type
  TAgentText = (atTalk, atCharacter, atGreeting);

var
  Enabled: Boolean;

procedure ResetFemAgent;
begin
  Enabled := False;
end;

function FemAgentEnabled: Boolean;
begin
  Result := Enabled;
end;

function FindAgentInfo(Ship: TShip): PCustomShipInfo;
var
  I: Integer;
  Info: PCustomShipInfo;
begin
  Result := nil;
  if (Ship = nil) or (Ship.CustomShipInfos = nil) then
    Exit;
  for I := 0 to Ship.CustomShipInfos.Count - 1 do
  begin
    Info := Ship.CustomShipInfos[I];
    if (Info <> nil) and not Info.DeleteQueued and (Info.TypeName = 'FemaleAgent') then
      Exit(Info);
  end;
end;

function IsFemaleAgent(Ship: TShip): Boolean;
begin
  Result := ((Galaxy = nil) or (Galaxy.SpecialSimulationMode = 0)) and (FindAgentInfo(Ship) <> nil);
end;

// Each context chooses its own fallback. A mod may supply a custom talk tree
// without supplying career names or all the possible greeting variants.
function AgentVariant(Ship: TShip; Context: TAgentText; const Suffix: WideString): WideString;
var
  Info: PCustomShipInfo;
  RaceVariant: WideString;

  function Available(const Name: WideString): Boolean;
  var
    I: Integer;
    Key: WideString;
  begin
    Result := False;
    if (Name = '') or (Length(Name) > 100) then
      Exit;
    for I := 1 to Length(Name) do
      if (Name[I] < ' ') or (Name[I] = ':')
          or ((Context = atCharacter) and ((Name[I] = '.') or (Name[I] = '/') or (Name[I] = '\'))) then
        Exit;
    case Context of
      atTalk: Result := LanguageDataConfig.FindBlockByPath('Talk.' + Name) <> nil;
      atCharacter: Result := LanguageDataConfig.FindBlockByPath('ShipCharacter' + Name) <> nil;
      atGreeting:
      begin
        Key := GreetingPrefix + Name + Suffix;
        Result := (LanguageDataConfig.FindEntryByPath(Key, False) <> nil)
            or (LanguageDataConfig.FindEntryByPath(Key + '0', False) <> nil);
      end;
    end;
  end;

begin
  Result := DefaultVariant;
  if not Enabled or (LanguageDataConfig = nil) then
    Exit;
  Info := FindAgentInfo(Ship);
  if Info = nil then
    Exit;
  if Available(Info.TextData1) then
    Exit(Info.TextData1);
  if Ship.PilotRace in [oiMaloc..oiGaal] then
  begin
    RaceVariant := DefaultVariant + OwnerToSys(Ship.PilotRace);
    if Available(RaceVariant) then
      Result := RaceVariant;
  end;
end;

function FemAgentTalkPrefix(Ship: TShip): WideString;
begin
  Result := AgentVariant(Ship, atTalk, '') + '.';
end;

function FemAgentCharacterSuffix(Ship: TShip): WideString;
begin
  Result := AgentVariant(Ship, atCharacter, '');
end;

function FemAgentGreetingKey(Ship: TShip; const Key: WideString): WideString;
const
  Prefix = GreetingPrefix + DefaultVariant;
var
  Suffix: WideString;
begin
  Result := Key;
  if not Enabled or (Length(Key) <= Length(Prefix)) or (Copy(Key, 1, Length(Prefix)) <> Prefix) then
    Exit;
  Suffix := Copy(Key, Length(Prefix) + 1, MaxInt);
  Result := GreetingPrefix + AgentVariant(Ship, atGreeting, Suffix) + Suffix;
end;

procedure SF_FemAgentOn(av: array of TVarEC; Code: TCodeEC);
begin
  // The DLL returns 1 for a fresh installation and 2 for an existing one.
  av[0].SetInt(1 + Ord(Enabled));
  Enabled := True;
end;

procedure SF_FemAgentIs(av: array of TVarEC; Code: TCodeEC);
var
  Ship: TShip;
begin
  Ship := TShip(av[1].GetDword);
  av[0].SetInt(Ord(IsLiveGameObject(Ship) and (Ship is TShip) and IsFemaleAgent(Ship)));
end;

procedure RegisterFemAgent;
begin
  RegisterNativeScriptFunction('FemAgent', 'int,FemAgentOn,int', @SF_FemAgentOn);
  RegisterNativeScriptFunction('FemAgent', 'int,FemAgentIs,dword', @SF_FemAgentIs);
end;
{$ENDIF}
end.
