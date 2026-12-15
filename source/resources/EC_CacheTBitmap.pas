unit EC_CacheTBitmap;

{$I GameOptions.inc}

interface

uses
  Types,
  Classes,
  EC_Buf,
  EC_Cache,
  EC_CacheBitmap;

type

  TCTBitmapControlEC = class;

  TCTBitmapEC = class;

  TCTBitmapControlEC = class(TCacheControlEC)
    procedure QueueLoadIfMissing(PendingLoads: TList); override;
    function CreateData: TCacheDataEC; override;
    function AcquireData: TCacheDataEC; override;
  end;

  TCTBitmapEC = class(TCBitmapEC)
    PixelSize: TPoint;
    procedure LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString); override;
  end;

function AcquireCachedTransBitmap(Control: TCacheControlEC): TCTBitmapEC;

implementation

uses
  GR_DX,
  GR_GraphBuf;

procedure TCTBitmapControlEC.QueueLoadIfMissing(PendingLoads: TList);
begin
  QueueMissingData(PendingLoads, TCTBitmapEC);
end;

function TCTBitmapControlEC.CreateData: TCacheDataEC;
begin
  Result := TCTBitmapEC.Create;
end;

function AcquireCachedTransBitmap(Control: TCacheControlEC): TCTBitmapEC;
begin
  Result := Control.AcquireDataFromConfig(TCTBitmapEC) as TCTBitmapEC;
end;

function TCTBitmapControlEC.AcquireData: TCacheDataEC;
begin
  Result := AcquireCachedTransBitmap(Self);
end;

procedure TCTBitmapEC.LoadFromConfigBuffer(SourceBuffer: TBufEC; const LoadOption: WideString);
var
  Source: TGraphBufGR;
  X, Y: Integer;
  Row: PWord;
  Dest: PCardinal;
begin
  Source := TGraphBufGR.Create(False);
  try
    Source.LoadImage(SourceBuffer);
    Source.ApplyOperations(LoadOption);
    PixelSize := Point(Source.Width, Source.Height);
    Bitmap.AllocateRgbaTight(Source.Width, Source.Height);
    // These images use RGB565 zero as their transparent color key.
    Dest := Bitmap.GetPixels;
    for Y := 0 to Source.Height - 1 do
    begin
      Row := PWord(PByte(Source.GetPixels) + Y * Source.PitchBytes);
      for X := 0 to Source.Width - 1 do
      begin
        if Row[X] = 0 then
          Dest^ := 0
        else
          Dest^ := Color565ToArgb(Row[X]);
        Inc(Dest);
      end;
    end;
    ResidentBytes := Bitmap.PitchBytes * Bitmap.Height;
  finally
    Source.Free;
  end;
end;

end.
