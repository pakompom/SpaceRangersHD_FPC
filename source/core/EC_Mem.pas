unit EC_Mem;

{$I GameOptions.inc}

interface

uses
  GameHeap;

function AllocEC(ByteCount: Integer): Pointer;

function AllocClearEC(ByteCount: Integer): Pointer;

function ReAllocREC(Data: Pointer; ByteCount: Integer): Pointer;

procedure FreeEC(Data: Pointer);

function AllocFromHeapEC(Heap: TGameHeapHandle; ByteCount: Integer): Pointer;

function AllocClearFromHeapEC(Heap: TGameHeapHandle; ByteCount: Integer): Pointer;

function ReAllocFromHeapREC(Heap: TGameHeapHandle; Data: Pointer; ByteCount: Integer): Pointer;

procedure FreeFromHeapEC(Heap: TGameHeapHandle; Data: Pointer);

function AddPointerOffset(Data: Pointer; ByteOffset: Integer): Pointer; cdecl;

procedure WriteByteEC(Dest: Pointer; Value: Byte); cdecl;

procedure WriteWordEC(Dest: Pointer; Value: Word); cdecl;

procedure WriteIntegerEC(Dest: Pointer; Value: Integer); cdecl;

procedure WriteInt32EC(Dest: Pointer; Value: Integer); cdecl;

procedure WriteSingleEC(Dest: Pointer; Value: Single); cdecl;

procedure WriteDoubleEC(Dest: Pointer; Value: Double); cdecl;

function ReadByteEC(Source: Pointer): Byte; cdecl;

function ReadWideCharEC(Source: Pointer): WideChar; cdecl;

function ReadWordEC(Source: Pointer): Word; cdecl;

function ReadDWordEC(Source: Pointer): Cardinal; cdecl;

function ReadIntegerEC(Source: Pointer): Integer; cdecl;

function ReadSingleEC(Source: Pointer): Single; cdecl;

function ReadDoubleEC(Source: Pointer): Double; cdecl;

implementation

uses
  GameDiagnostics,
  GR_DX,
  GR_Main,
  SysUtils;

function AllocEC(ByteCount: Integer): Pointer;
var
  Memory: Pointer;
begin
  Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, 0, ByteCount);
  if Memory = nil then
  begin
    LogGameMessage(gllWarning, 'memory', 'AllocEC failed for ' + IntToStr(ByteCount) + ' bytes; retrying allocation');
    ReleaseAllTextureSurfaces;
    Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, 0, ByteCount);
    if Memory <> nil then
      LogGameMessage(gllInfo, 'memory', 'AllocEC succeeded for ' + IntToStr(ByteCount) + ' bytes on retry')
    else
    begin
      LogGameMessage(gllError, 'memory', 'AllocEC retry failed for ' + IntToStr(ByteCount) + ' bytes');
      LogMemoryUsage;
      raise Exception.Create('AllocEC. size=' + SysUtils.IntToStr(ByteCount));
    end;
  end;
  Result := Memory;
end;

function AllocClearEC(ByteCount: Integer): Pointer;
var
  Memory: Pointer;
begin
  Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, GameHeap.HEAP_ZERO_MEMORY, ByteCount);
  if Memory = nil then
  begin
    LogGameMessage(gllWarning, 'memory', 'AllocClearEC failed for ' + IntToStr(ByteCount) + ' bytes; retrying allocation');
    ReleaseAllTextureSurfaces;
    Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, GameHeap.HEAP_ZERO_MEMORY, ByteCount);
    if Memory <> nil then
      LogGameMessage(gllInfo, 'memory', 'AllocClearEC succeeded for ' + IntToStr(ByteCount) + ' bytes on retry')
    else
    begin
      LogGameMessage(gllError, 'memory', 'AllocClearEC retry failed for ' + IntToStr(ByteCount) + ' bytes');
      LogMemoryUsage;
      raise Exception.Create('AllocClearEC. size=' + SysUtils.IntToStr(ByteCount));
    end;
  end;
  Result := Memory;
end;

function ReAllocREC(Data: Pointer; ByteCount: Integer): Pointer;
var
  Memory: Pointer;
begin
  if (ByteCount <= 0) and (Data <> nil) then
  begin
    GameHeap.HeapFree(GameHeap.GetProcessHeap, 0, Data);
    Memory := nil;
  end
  else if ByteCount <= 0 then
    Memory := nil
  else if (ByteCount > 0) and (Data <> nil) then
  begin
    Memory := GameHeap.HeapReAlloc(GameHeap.GetProcessHeap, 0, Data, ByteCount);
    if Memory = nil then
    begin
      LogGameMessage(gllWarning, 'memory', 'ReAllocREC failed for ' + IntToStr(ByteCount) + ' bytes; retrying allocation');
      ReleaseAllTextureSurfaces;
      Memory := GameHeap.HeapReAlloc(GameHeap.GetProcessHeap, 0, Data, ByteCount);
      if Memory <> nil then
        LogGameMessage(gllInfo, 'memory', 'ReAllocREC succeeded for ' + IntToStr(ByteCount) + ' bytes on retry')
      else
      begin
        LogGameMessage(gllError, 'memory', 'ReAllocREC retry failed for ' + IntToStr(ByteCount) + ' bytes');
        LogMemoryUsage;
        raise Exception.Create('ReAllocREC. size=' + SysUtils.IntToStr(ByteCount));
      end;
    end;
  end
  else
  begin
    Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, 0, ByteCount);
    if Memory = nil then
    begin
      LogGameMessage(gllWarning, 'memory', 'ReAllocREC failed for ' + IntToStr(ByteCount) + ' bytes; retrying allocation');
      ReleaseAllTextureSurfaces;
      Memory := GameHeap.HeapAlloc(GameHeap.GetProcessHeap, 0, ByteCount);
      if Memory <> nil then
        LogGameMessage(gllInfo, 'memory', 'ReAllocREC succeeded for ' + IntToStr(ByteCount) + ' bytes on retry')
      else
      begin
        LogGameMessage(gllError, 'memory', 'ReAllocREC retry failed for ' + IntToStr(ByteCount) + ' bytes');
        LogMemoryUsage;
        raise Exception.Create('ReAllocREC. size=' + SysUtils.IntToStr(ByteCount));
      end;
    end;
  end;
  Result := Memory;
end;

procedure FreeEC(Data: Pointer);
begin
  GameHeap.HeapFree(GameHeap.GetProcessHeap, 0, Data)
end;

function AllocFromHeapEC(Heap: TGameHeapHandle; ByteCount: Integer): Pointer;
var
  Memory: Pointer;
begin
  Memory := GameHeap.HeapAlloc(Heap, 0, ByteCount);
  if Memory = nil then
  begin
    raise Exception.Create('AllocEC. size=' + SysUtils.IntToStr(ByteCount));
  end;
  Result := Memory;
end;

function AllocClearFromHeapEC(Heap: TGameHeapHandle; ByteCount: Integer): Pointer;
var
  Memory: Pointer;
begin
  Memory := GameHeap.HeapAlloc(Heap, GameHeap.HEAP_ZERO_MEMORY, ByteCount);
  if Memory = nil then
  begin
    raise Exception.Create('AllocClearEC. size=' + SysUtils.IntToStr(ByteCount));
  end;
  Result := Memory;
end;

function ReAllocFromHeapREC(Heap: TGameHeapHandle; Data: Pointer; ByteCount: Integer): Pointer;

begin
  if (ByteCount <= 0) and (Data <> nil) then
  begin
    GameHeap.HeapFree(Heap, 0, Data);
    Data := nil;
  end
  else if ByteCount <= 0 then
    Data := nil
  else if (ByteCount > 0) and (Data <> nil) then
  begin
    Data := GameHeap.HeapReAlloc(Heap, 0, Data, ByteCount);
    if Data = nil then
    begin
      raise Exception.Create('ReAllocREC. size=' + SysUtils.IntToStr(ByteCount));
    end;
  end
  else
  begin
    Data := GameHeap.HeapAlloc(Heap, 0, ByteCount);
    if Data = nil then
    begin
      raise Exception.Create('ReAllocREC. size=' + SysUtils.IntToStr(ByteCount));
    end;
  end;
  Result := Data;
end;

procedure FreeFromHeapEC(Heap: TGameHeapHandle; Data: Pointer);
begin
  GameHeap.HeapFree(Heap, 0, Data)
end;

function AddPointerOffset(Data: Pointer; ByteOffset: Integer): Pointer; cdecl;
begin
  Result := PByte(Data) + ByteOffset;
end;

// Move permits unaligned addresses and preserves the stored floating-point bits.
procedure WriteByteEC(Dest: Pointer; Value: Byte); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

procedure WriteWordEC(Dest: Pointer; Value: Word); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

procedure WriteIntegerEC(Dest: Pointer; Value: Integer); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

procedure WriteInt32EC(Dest: Pointer; Value: Integer); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

procedure WriteSingleEC(Dest: Pointer; Value: Single); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

procedure WriteDoubleEC(Dest: Pointer; Value: Double); cdecl;
begin
  Move(Value, Dest^, SizeOf(Value));
end;

function ReadByteEC(Source: Pointer): Byte; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadWideCharEC(Source: Pointer): WideChar; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadWordEC(Source: Pointer): Word; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadDWordEC(Source: Pointer): Cardinal; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadIntegerEC(Source: Pointer): Integer; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadSingleEC(Source: Pointer): Single; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

function ReadDoubleEC(Source: Pointer): Double; cdecl;
begin
  Move(Source^, Result, SizeOf(Result));
end;

end.
