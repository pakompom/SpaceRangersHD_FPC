unit EC_CachePalBitmap;

{$I GameOptions.inc}

interface

uses
  EC_Buf,
  GR_GraphBufPal,
  EC_Cache,
  Classes;

type

  TCPalBitmapControlEC = class;

  TCPalBitmapEC = class;

  TCPalBitmapControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCPalBitmapEC = class(TCacheDataEC)
    Bitmap: TGraphBufPalGR;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    constructor Create;
    destructor Destroy; override;
  end;

function AcquireOrCreatePalBitmap(Control: TCacheControlEC): TCPalBitmapEC;

implementation

uses
  GR_Main;

procedure TCPalBitmapControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCPalBitmapEC);
end;

function TCPalBitmapControlEC.CreateData: TCacheDataEC;
begin
  Result := TCPalBitmapEC.Create;
end;

function AcquireOrCreatePalBitmap(Control: TCacheControlEC): TCPalBitmapEC;
begin
  Result := Control.AcquireDataFromConfig(TCPalBitmapEC) as TCPalBitmapEC;
end;

function TCPalBitmapControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireOrCreatePalBitmap(Self);
end;

constructor TCPalBitmapEC.Create;
begin
  inherited Create;
  Bitmap := TGraphBufPalGR.Create;
end;

destructor TCPalBitmapEC.Destroy;
begin
  if Bitmap <> nil then
  begin
    Bitmap.Free;
    Bitmap := nil;
  end;
  inherited Destroy;
end;

procedure TCPalBitmapEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
begin
  Bitmap.LoadImage(SourceBuffer);
  ResidentBytes := Bitmap.PitchBytes * Bitmap.Height + Bitmap.PaletteCount * SizeOf(Bitmap.Palette^);
end;

end.
