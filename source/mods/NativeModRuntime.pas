unit NativeModRuntime;

{$I GameOptions.inc}

interface

procedure ResetNativeMods;

implementation

uses
{$IFDEF NATIVE_UTILITY_FUNCTIONS_PACK}
  UtilityFunctionsPack,
{$ENDIF}
{$IFDEF NATIVE_AUTOSEARCH}
  AutoSearch,
{$ENDIF}
{$IFDEF NATIVE_FEM_AGENT}
  FemAgent,
{$ENDIF}
{$IFDEF NATIVE_MERCS_RENOVATION}
  MercsRenovation,
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE_RANKS}
  ProtectorateRanks,
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE}
  Protectorate,
{$ENDIF}
  NativeScriptLibrary;

procedure ResetNativeMods;
begin
{$IFDEF NATIVE_UTILITY_FUNCTIONS_PACK}
  ResetUtilityFunctionsPack;
{$ENDIF}
{$IFDEF NATIVE_AUTOSEARCH}
  ResetAutoSearch;
{$ENDIF}
{$IFDEF NATIVE_FEM_AGENT}
  ResetFemAgent;
{$ENDIF}
{$IFDEF NATIVE_MERCS_RENOVATION}
  ResetMercsRenovation;
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE_RANKS}
  ResetProtectorateRanks;
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE}
  ResetProtectorate;
{$ENDIF}
end;

initialization
{$IFDEF NATIVE_UTILITY_FUNCTIONS_PACK}
  RegisterUtilityFunctionsPack;
{$ENDIF}
{$IFDEF NATIVE_AUTOSEARCH}
  RegisterAutoSearch;
{$ENDIF}
{$IFDEF NATIVE_FEM_AGENT}
  RegisterFemAgent;
{$ENDIF}
{$IFDEF NATIVE_MERCS_RENOVATION}
  RegisterMercsRenovation;
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE_RANKS}
  RegisterProtectorateRanks;
{$ENDIF}
{$IFDEF NATIVE_PROTECTORATE}
  RegisterProtectorate;
{$ENDIF}
end.
