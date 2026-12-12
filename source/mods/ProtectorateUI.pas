unit ProtectorateUI;

{$I GameOptions.inc}

// Script-controlled presentation and award rules from ShuMercsHQ_Prot.
interface

{$IFDEF NATIVE_PROTECTORATE}
procedure RegisterProtectorateUI;
procedure ResetProtectorateUI;
function ResetProtectorateNewsMute: Boolean;
function BlockProtectorateDialog(const Name: WideString): Boolean;
function ProtectorateAwardBlocked(Ship: TObject; Id: Integer): Boolean;
function ProtectorateAwardRecipient(Ship: TObject): Boolean;
function ProtectorateNewsReady: Boolean;
function ProtectorateNewsFor(Star: TObject): Boolean;
function StarNewsKey(Star: TObject; const Original, Replacement: WideString): WideString;
function PrisonNewsKey(Ship: TObject; const Original: WideString): WideString;
function ProtectorateCongratulations(const Original: WideString): WideString;
function ProtectorateVideoActive: Boolean;
procedure FinishProtectorateVideo;

var
  ProtectorateSaveEmblem, ProtectorateSpaceWindow, ProtectorateEconomicNews, CoalitionNewsMuted: Boolean;
{$ENDIF}

implementation

{$IFDEF NATIVE_PROTECTORATE}
uses
  EC_Expression, NativeScriptLibrary, Protectorate, ProtectorateItems,
  aGalaxyStruct, aShip, aPlanet, aPlayer, aScript, GR_Main, Globals, GlobalsV, GI_MessageLoop;

var
  NewsInitialized, AwardsBlocked, VictoryBlocked, EconomyInitialized: Boolean;

function ResetProtectorateNewsMute: Boolean;
begin
  Result := CoalitionNewsMuted or AwardsBlocked;
  CoalitionNewsMuted := False;
  AwardsBlocked := False;
end;

procedure ResetProtectorateUI;
begin
  ProtectorateSaveEmblem := False;
  ProtectorateSpaceWindow := False;
  ProtectorateEconomicNews := False;
  EconomyInitialized := False;
  NewsInitialized := False;
  ResetProtectorateNewsMute;
  VictoryBlocked := False;
  ResetProtectorateItems;
end;

function BlockProtectorateDialog(const Name: WideString): Boolean;
begin
  Result := VictoryBlocked and (Copy(Name, 1, 11) = 'DialogRCWin');
end;

procedure SF_RCWinBlock(av: array of TVarEC; Code: TCodeEC);
var
  I, Removed: Integer;
  Entry: PScriptDialogOverride;
begin
  VictoryBlocked := av[1].AsInteger <> 0;
  Removed := 0;
  if VictoryBlocked and (ScriptDialogOverrides <> nil) then
    for I := ScriptDialogOverrides.Count - 1 downto 0 do
    begin
      Entry := ScriptDialogOverrides[I];
      if BlockProtectorateDialog(Entry.DialogName) then
      begin
        ScriptDialogOverrides.Delete(I);
        Dispose(Entry);
        Inc(Removed);
      end;
    end;
  av[0].AsInteger := 1 + 2 * Removed;
end;

procedure SF_SaveEmblem(av: array of TVarEC; Code: TCodeEC);
begin
  ProtectorateSaveEmblem := av[1].AsInteger > 0;
  av[0].AsInteger := 4;
end;

procedure SF_SpaceWin(av: array of TVarEC; Code: TCodeEC);
begin
  ProtectorateSpaceWindow := True;
  av[0].AsInteger := 1;
end;

procedure SF_Video(av: array of TVarEC; Code: TCodeEC);
begin
  if av[1].AsInteger <> 1 then
    av[0].AsInteger := Ord(not SkipVideo)
  else if QueuedVideos = nil then
    av[0].AsInteger := -1
  else
  begin
    av[0].AsInteger := QueuedVideos.Count;
    if (QueuedVideos.Count > 0) and (QueuedVideos.Count < 64) then
    begin
      // The proclamation is fire-and-forget. Completing it reopens the
      // current station without running the script's turn code again.
      with PScriptVDRequest(QueuedVideos[QueuedVideos.Count - 1])^ do
      begin
        Detached := True;
        Script := nil;
      end;
    end;
  end;
end;

function ProtectorateVideoActive: Boolean;
begin
  Result := (QueuedVideos <> nil) and (QueuedVideos.Count > 0) and PScriptVDRequest(QueuedVideos[0]).Detached;
end;

procedure FinishProtectorateVideo;
begin
  if RegisteredScreens[CurrentScreenId] <> nil then
  begin
    RequestedScreenId := CurrentScreenId;
    TMessageLoopGI(RegisteredScreens[CurrentScreenId]).RequestClose(1);
  end;
end;

procedure SF_EconNews(av: array of TVarEC; Code: TCodeEC);
begin
  // The original reports the number of enabled economic event branches.
  ProtectorateEconomicNews := av[1].AsInteger > 0;
  EconomyInitialized := EconomyInitialized or ProtectorateEconomicNews;
  if EconomyInitialized then
    av[0].AsInteger := 14
  else
    av[0].AsInteger := -1;
end;

procedure SF_NewsInit(av: array of TVarEC; Code: TCodeEC);
begin
  NewsInitialized := True;
  av[0].AsInteger := 36;
end;

procedure SF_NewsMute(av: array of TVarEC; Code: TCodeEC);
begin
  CoalitionNewsMuted := (av[1].AsInteger and 1) <> 0;
  AwardsBlocked := (av[1].AsInteger and 2) <> 0;
  if NewsInitialized then
    av[0].AsInteger := 36
  else
    av[0].AsInteger := -1;
end;

function ProtectorateAwardRecipient(Ship: TObject): Boolean;
var
  S: TShip;
begin
  if not AwardsBlocked or (Ship = nil) then
    Exit(False);
  S := TShip(Ship);
  Result := (S = GetPlayer) or ((S.TypeId = stRanger) and (S.TypeNameOverrideKey = 'ProtOperative'))
      or ((S.TypeId = stTransport) and (S.ScriptShip <> nil) and (Length(S.TypeNameOverrideKey) >= 10)
          and (Copy(S.TypeNameOverrideKey, 1, 9) = 'ProtFleet') and (S.TypeNameOverrideKey[10] in ['E', 'L', 'T']));
end;

function ProtectorateAwardBlocked(Ship: TObject; Id: Integer): Boolean;
begin
  Result := (Id in [13, 33, 37, 38, 39]) and ProtectorateAwardRecipient(Ship);
end;

function ProtectorateNewsReady: Boolean;
begin
  Result := NewsInitialized;
end;

function ProtectorateNewsFor(Star: TObject): Boolean;
begin
  Result := NewsInitialized and (Star <> nil) and ProtectorateOwns(Star);
end;

function StarNewsKey(Star: TObject; const Original, Replacement: WideString): WideString;
begin
  if not NewsInitialized then
    Exit(Original);
  if Replacement = 'LiberatedKling' then
  begin
    if not ProtectorateLiberated(Star, sfDominators) then
      Exit(Original);
  end
  else if Replacement = 'LiberatedPirates' then
  begin
    if not ProtectorateLiberated(Star, sfPirates) then
      Exit(Original);
  end
  else if not ProtectorateNewsFor(Star) then
    Exit(Original);
  Result := 'GalaxyNews.Prot.' + Replacement;
end;

function PrisonNewsKey(Ship: TObject; const Original: WideString): WideString;
var
  S: TShip;
begin
  Result := Original;
  if not NewsInitialized then
    Exit;
  S := TShip(Ship);
  if (S.TypeId = stRanger) and (S.TypeNameOverrideKey = 'ProtOperative') then
    Result := 'GalaxyNews.Prot.PrisonOp'
  else if (S.ScriptShip = nil) and (S.CurrentPlanet <> nil) and (S.CurrentPlanet.OwnerId in [oiMaloc..oiGaal])
      and ProtectorateNewsFor(S.CurrentPlanet.CurrentStar) then
  begin
    if S.TypeId = stRanger then
      Result := 'GalaxyNews.Prot.PrisonRanger'
    else if S.TypeId = stPirate then
      Result := 'GalaxyNews.Prot.PrisonPirate';
  end;
end;

function ProtectorateCongratulations(const Original: WideString): WideString;
begin
  Result := Original;
  if not NewsInitialized or (GetPlayer = nil) or (GetPlayer.CurrentPlanet = nil)
      or not ProtectorateNewsFor(GetPlayer.CurrentPlanet.CurrentStar) then
    Exit;
  if Original = 'FormGov.PlayerAfterCongratulationsLiberator' then
    Result := 'GalaxyNews.Prot.CongratAnswer'
  else if Original = 'PlanetCongratulations.LiberationAwardNormals.' then
    Result := 'GalaxyNews.Prot.CongratAward.'
  else if Original = 'PlanetCongratulations.LiberationStarNormalsFromKling.' then
    Result := 'GalaxyNews.Prot.CongratFromKling.'
  else if Original = 'PlanetCongratulations.LiberationStarNormalsFromPirateClan.' then
    Result := 'GalaxyNews.Prot.CongratFromClan.';
end;

procedure RegisterProtectorateUI;
const
  Lib = 'ShuMercsHQ_Prot';
begin
  RegisterNativeScriptFunction(Lib, 'int,ProtVideo,int', @SF_Video);
  RegisterNativeScriptFunction(Lib, 'int,ProtSaveEmblem,int', @SF_SaveEmblem);
  RegisterNativeScriptFunction(Lib, 'int,ProtSpaceWin', @SF_SpaceWin);
  RegisterNativeScriptFunction(Lib, 'int,ProtRCWinBlock,int', @SF_RCWinBlock);
  RegisterNativeScriptFunction(Lib, 'int,ProtEconNews,int', @SF_EconNews);
  RegisterNativeScriptFunction(Lib, 'int,ProtNewsInit', @SF_NewsInit);
  RegisterNativeScriptFunction(Lib, 'int,ProtNewsMute,int', @SF_NewsMute);
  RegisterProtectorateItems;
end;
{$ENDIF}

end.
