unit GameCocoaCursor;

{$MODE DELPHI}
{$MODESWITCH OBJECTIVEC1}
{$LINKFRAMEWORK AppKit}

interface

procedure SetCocoaCursorHidden(Hidden: Boolean);

implementation

// pasfmt's Delphi parser does not recognize Objective Pascal class declarations.
{pasfmt off}
type
  TCocoaCursor = objcclass external name 'NSCursor'
    class procedure hide; message 'hide';
    class procedure unhide; message 'unhide';
  end;

var
  HiddenByGame: Boolean;

procedure SetCocoaCursorHidden(Hidden: Boolean);
begin
  // Cmd-Tab can replace SDL's transparent cursor image after focus returns.
  // AppKit counts hide calls, so own exactly one while the game needs it.
  if Hidden = HiddenByGame then
    Exit;
  if Hidden then
    TCocoaCursor.hide
  else
    TCocoaCursor.unhide;
  HiddenByGame := Hidden;
end;

end.
