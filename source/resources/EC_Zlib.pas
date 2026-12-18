unit EC_Zlib;

{$I GameOptions.inc}

interface

function CompressZL01(Dest, Source: Pointer; SourceSize: Integer): Integer;

// Only ZL01 accepts nil for a header-only size query. Both readers return zero on failure.
function ExpandZL01(Dest: Pointer; DestCapacity: Integer; Source: Pointer; SourceSize: Integer): Integer;
function ExpandZL02(Dest: Pointer; DestCapacity: Integer; Source: Pointer; SourceSize: Integer): Integer;

implementation

uses
  GR_Native,
  ZBase,
  ZDeflate;

const
  MagicZL01 = $31304C5A;
  MagicZL02 = $32304C5A;

function CompressZL01(Dest, Source: Pointer; SourceSize: Integer): Integer;
var
  Stream: z_stream;
  Header: array[0..1] of Cardinal;
begin
  Result := 0;
  // ZLib.dll $1000B7C0 requires at least 16 input bytes and allows only
  // SourceSize - 8 bytes for the stream: a larger result is left uncompressed.
  if SourceSize < 16 then
    Exit;
  // Level 4 keeps saves compact without level 9's CPU cost.
  FillChar(Stream, SizeOf(Stream), 0);
  Stream.next_in := Source;
  Stream.avail_in := SourceSize;
  Stream.next_out := PByte(Dest) + 8;
  Stream.avail_out := SourceSize - 8;
  if deflateInit(Stream, 4) <> Z_OK then
    Exit;
  try
    if deflate(Stream, Z_FINISH) <> Z_STREAM_END then
      Exit;
    Header[0] := NtoLE(Cardinal(MagicZL01));
    Header[1] := NtoLE(Cardinal(SourceSize));
    Move(Header, Dest^, SizeOf(Header));
    Result := Stream.total_out + SizeOf(Header);
  finally
    deflateEnd(Stream);
  end;
end;

function ExpandZlibBlock(Dest: Pointer; DestCapacity: Integer; Source: Pointer; SourceSize: Integer; RequiredMagic: Cardinal): Integer;
var
  Magic, ExpectedSize: Cardinal;
begin
  Result := 0;
  if (SourceSize < 8) or (Source = nil) then
    Exit;
  Move(Source^, Magic, SizeOf(Magic));
  if LEtoN(Magic) <> RequiredMagic then
    Exit;
  Move((PByte(Source) + 4)^, ExpectedSize, SizeOf(ExpectedSize));
  ExpectedSize := LEtoN(ExpectedSize);
  if (ExpectedSize = 0) or (ExpectedSize > High(Integer)) then
    Exit;
  if (RequiredMagic = MagicZL01) and (Dest = nil) then
    Exit(Integer(ExpectedSize));
  if (Dest = nil) or (DestCapacity < Integer(ExpectedSize)) then
    Exit;
  Result := InflateBlock(Dest, ExpectedSize, PByte(Source) + 8, SourceSize - 8);
end;

function ExpandZL01(Dest: Pointer; DestCapacity: Integer; Source: Pointer; SourceSize: Integer): Integer;
begin
  Result := ExpandZlibBlock(Dest, DestCapacity, Source, SourceSize, MagicZL01);
end;

function ExpandZL02(Dest: Pointer; DestCapacity: Integer; Source: Pointer; SourceSize: Integer): Integer;
begin
  Result := ExpandZlibBlock(Dest, DestCapacity, Source, SourceSize, MagicZL02);
end;

end.
