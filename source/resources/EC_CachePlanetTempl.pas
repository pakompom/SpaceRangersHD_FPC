unit EC_CachePlanetTempl;

{$I GameOptions.inc}

interface

uses
  EC_Buf,
  EC_Cache,
  Classes;

type

  TCPlanetTemplControlEC = class;

  TCPlanetTemplEC = class;

  TCPlanetTemplControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCPlanetTemplEC = class(TCacheDataEC)
    TemplateData: Pointer;
    ImageHeight: Integer;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
    destructor Destroy; override;
  end;

function AcquireOrCreatePlanetTemplate(Control: TCacheControlEC): TCPlanetTemplEC;

implementation

uses
  GR_Native,
  EC_Str,
  GR_GraphBuf,
  SysUtils;

procedure TCPlanetTemplControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCPlanetTemplEC);
end;

function TCPlanetTemplControlEC.CreateData: TCacheDataEC;
begin
  Result := TCPlanetTemplEC.Create;
end;

function AcquireOrCreatePlanetTemplate(Control: TCacheControlEC): TCPlanetTemplEC;
begin
  Result := Control.AcquireDataFromConfig(TCPlanetTemplEC) as TCPlanetTemplEC;
end;

function TCPlanetTemplControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireOrCreatePlanetTemplate(Self);
end;

destructor TCPlanetTemplEC.Destroy;
begin
  FreePlanetTemplate(TemplateData);
  inherited Destroy;
end;

procedure TCPlanetTemplEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
var
  Bitmap: TGraphBufGR;
  TextureWidth, TextureHeight: Integer;
begin
  Bitmap := TGraphBufGR.Create(False);
  try
    Bitmap.LoadImageRgba(SourceBuffer);
    if Bitmap.Width < Bitmap.Height then
      raise Exception.Create('Planet mask is narrower than its diameter');
    TextureWidth := ExtractDigitsToIntW(ExtractDelimitedPartW(LoadOption, 0, ','));
    TextureHeight := ExtractDigitsToIntW(ExtractDelimitedPartW(LoadOption, 1, ','));
    TemplateData := BuildPlanetTemplate(Bitmap.GetPixels, Bitmap.PitchBytes, Bitmap.Height, TextureWidth, TextureHeight, ResidentBytes);
    if TemplateData = nil then
      raise Exception.Create('Failed to build planet template');
    ImageHeight := Bitmap.Height;
  finally
    Bitmap.Free;
  end;
end;

end.
