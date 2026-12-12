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
end.
