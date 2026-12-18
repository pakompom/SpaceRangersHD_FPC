unit aPacket;

{$I GameOptions.inc}

interface

procedure InitializePackageCollection;

procedure LoadConfiguredPackages;

procedure FinalizePackageCollection;

implementation

uses
  SysUtils,
  SyncObjs,
  EC_HsFile,
  EC_BlockPar,
  GR_Main;

procedure InitializePackageCollection;
begin
  PackageFileLock := TCriticalSection.Create;
  try
    PackageCollection := TPackCollectionEC.Create;
    PackageCollection.AddPack.UseLooseFiles := True;
    PackageCollection.OpenAllPackages;
  except
    FinalizePackageCollection;
    raise;
  end;
end;

procedure AddConfiguredPackages(Config: TBlockParEC);
var
  Block: TBlockParEC;
  ParamIndex: Integer;
begin
  Block := Config.GetBlock('Packages');
  for ParamIndex := 0 to Block.GetParamCount - 1 do
    PackageCollection.AddPack.PackagePath := AnsiString(Block.GetParamValue(ParamIndex));
end;

procedure LoadConfiguredPackages;
var
  ModIndex: Integer;
begin
  PackageCollection.CloseAllPackages;
  for ModIndex := 0 to ModLanguageInstallConfigs.Count - 1 do
    AddConfiguredPackages(ModLanguageInstallConfigs[ModIndex]);
  AddConfiguredPackages(LanguageInstallConfig);
  for ModIndex := 0 to ModInstallConfigs.Count - 1 do
    AddConfiguredPackages(ModInstallConfigs[ModIndex]);
  AddConfiguredPackages(InstallConfig);
  PackageCollection.OpenAllPackages;
end;

procedure FinalizePackageCollection;
begin
  FreeAndNil(PackageCollection);
  FreeAndNil(PackageFileLock);
end;

end.
