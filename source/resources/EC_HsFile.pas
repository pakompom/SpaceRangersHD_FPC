unit EC_HsFile;

{$I GameOptions.inc}

interface

uses
  SysUtils,
  SyncObjs;

type

  THashEC = class;

  THsFolderEC = class;

  TPackCollectionEC = class;

  TPackFileEC = class;

  PointerToTPackEntryEC = ^TPackEntryEC;

  TPackEntryEC = packed record
    StoredSize: Cardinal;
    DataSize: Cardinal;
    UpperName: array[0..62] of AnsiChar;
    OriginalName: array[0..62] of AnsiChar;
    Kind: Integer;
    KindCopy: Integer;
    Flags: Cardinal;
    Gap92: array[0..3] of Byte;
    TargetOffset: Cardinal;
    ChildFolder: THsFolderEC;
  end;

  PPackEntryEC = PointerToTPackEntryEC;

  THsFolderEC = class(TObject)
    UpperName: AnsiString;
    OriginalName: AnsiString;
    HeaderSize: Cardinal;
    EntryCount: Cardinal;
    EntryRecordSize: Cardinal;
    Parent: THsFolderEC;
    EntryBuffer: PPackEntryEC;
    ChangedFlag: Boolean;
    InitializedEmptyFlag: Boolean;
    constructor Create(FolderName: AnsiString);
    constructor CreateChild(FolderName: AnsiString; Parent: THsFolderEC);
    destructor Destroy; override;
    function GetEntry(Index: Cardinal): PPackEntryEC;
    function FindEntry(EntryName: AnsiString): PPackEntryEC;
    procedure InitializeEmpty;
    function Load(FileHandle: THandle; SubtreeOffset: Cardinal): Boolean;
    procedure Unload;
    function ResolveEntryByPath(EntryPath: AnsiString): PPackEntryEC;
    procedure UpdateParentEntry;
  end;

  THashSlotEC = packed record
    FullHash: Cardinal;
    MappedValue: Integer;
    HitCount: Cardinal;
    Unknown0C: Integer;
    KeySuffix: array[0..31] of AnsiChar;
    Gap30: array[0..3] of Byte;
  end;

  THashSlotArray = array[0..1023] of THashSlotEC;

  TPackOpenSlotEC = packed record
    FileHandle: THandle;
    IsAvailable: Boolean;
    DataStartOffset: Cardinal;
    CurrentDataOffset: Cardinal;
    DataSize: Cardinal;
    CompressedBlockBuffer: Pointer;
    DecompressedBlockBuffer: Pointer;
    UsesChainedBlocks: Boolean;
    CurrentBlockIndex: Integer;
    NextChainedBlockIndex: Cardinal;
    NextChainedBlockOffset: Cardinal;
  end;

  TPackOpenSlotArray = array[0..15] of TPackOpenSlotEC;

  TPackFileEC = class(TObject)
    NextPack: TPackFileEC;
    PrevPack: TPackFileEC;
    UseLooseFiles: Boolean;
    PackageHandle: THandle;
    PackagePath: AnsiString;
    RootFolder: THsFolderEC;
    OpenSlots: TPackOpenSlotArray;
    RootSubtreeOffset: Cardinal;
    Gap200: array[0..11] of Byte;
    CollectionIndex: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure SetPackagePath(NewPackagePath: AnsiString);
    procedure CloseAllOpenEntrySlots;
    function Open: Boolean;
    function Close: Boolean;
    function CloseForDestroy: Boolean;
    function FindFreeOpenSlotIndex: Integer;
    function OpenEntryByPath(EntryPath: AnsiString; DesiredAccess: Cardinal): Integer;
    function CreateLooseFile(FilePath: WideString): Integer;
    function CloseEntrySlot(SlotIndex: Cardinal): Boolean;
    function TryGetChainedBlockStoredSizeAtIndex(FirstBlockOffset: Cardinal; BlockIndex: Cardinal; out StoredSize: Cardinal): Boolean;
    function ReadEntrySlot(SlotIndex: Cardinal; Buffer: Pointer; ByteCount: Cardinal): Boolean;
    function WriteEntrySlot(SlotIndex: Cardinal; Buffer: Pointer; ByteCount: Cardinal): Boolean;
    function SeekEntrySlot(SlotIndex: Cardinal; Offset: Cardinal; Origin: Integer): Boolean;
    function GetEntrySlotPosition(SlotIndex: Cardinal): Cardinal;
    function GetEntrySlotSize(SlotIndex: Cardinal): Cardinal;
  end;

  TPackFileArray = array[0..127] of TPackFileEC;

  THashEC = class(TObject)
    OperationCount: Cardinal;
    HitCount: Cardinal;
    HitCountCopy: Cardinal;
    StaleValueCount: Cardinal;
    MissCount: Cardinal;
    ReservedText: AnsiString;
    Slots: THashSlotArray;
    constructor Create;
    destructor Destroy; override;
    function ComputeLookupBucketAndFullHash(var Key: AnsiString; out FullHash: Cardinal): Integer;
    function FindOrInsertKeySlot(Key: AnsiString): Integer;
    procedure SetSlotMappedValue(SlotIndex: Integer; Value: Integer);
    function InitializeEmptyTable(BucketCount: Integer): Boolean;
    function ReleaseTable: Boolean;
    function GetSlotMappedValue(SlotIndex: Integer): Integer;
    procedure MaybeResetStatistics;
    procedure NoteStaleMappedValue;
  end;

  TPackCollectionEC = class(TObject)
    FirstPack: TPackFileEC;
    LastPack: TPackFileEC;
    NameToPackIndexHash: THashEC;
    UseFastNameIndex: Boolean;
    PackByIndex: TPackFileArray;
    constructor Create;
    destructor Destroy; override;
    procedure Clear(FreePacks: Boolean);
    procedure AddPackToFront(Pack: TPackFileEC);
    procedure AddPackToBack(Pack: TPackFileEC);
    procedure RemovePack(Pack: TPackFileEC; FreePack: Boolean);
    function OpenAllPackages: Boolean;
    function CloseAllPackages: Boolean;
    function GetPackByIndex(PackIndex: Integer): TPackFileEC;
    function OpenEntryByPathAcrossPackages(EntryPath: AnsiString; DesiredAccess: Cardinal; FirstPackageOnly: Boolean): Integer;
    function CreateLooseFile(FilePath: WideString): Integer;
    function CloseEntryHandle(Handle: Integer): Boolean;
    function ReadEntryHandle(Handle: Integer; var Buffer; ByteCount: Cardinal): Boolean;
    function WriteEntryHandle(Handle: Integer; var Buffer; ByteCount: Cardinal): Boolean;
    function SeekEntryHandle(Handle: Integer; Offset: Cardinal; Origin: Integer): Boolean;
    function GetEntryHandlePosition(Handle: Integer): Cardinal;
    function GetEntryHandleSize(Handle: Integer): Cardinal;
  end;

var

  PackageCollection: TPackCollectionEC;

  PackageFileLock: TCriticalSection;

  LooseFileRoot: AnsiString;

function OffsetPackPointer(Data: Pointer; ByteOffset: Cardinal): Pointer;

function AnsiBeforeFirstDelimiter(Text: AnsiString; Delimiters: AnsiString): AnsiString;

function AnsiAfterFirstDelimiter(Text: AnsiString; Delimiters: AnsiString): AnsiString;

function MatchLookupKeySuffix(var Key: AnsiString; SuffixBytes: PAnsiChar; SuffixLength: Integer): Boolean;

procedure CopyLookupKeySuffix(DestSuffixBytes: PAnsiChar; SuffixLength: Integer; var Key: AnsiString);

implementation

uses
  EC_Zlib,
  GameSystem
{$IFDEF MSWINDOWS}
  ,
  Windows
{$ENDIF}
{$IFDEF UNIX}
  ,
  BaseUnix
{$ENDIF}
{$IFDEF WASI}
  ,
  wasiapi
{$ENDIF}
      ;

const
  DiskPackEntrySize = 158;
  // A collection handle combines the package index and its four-bit open slot.
  PackOpenSlotShift = 4;
  PackOpenSlotCount = 1 shl PackOpenSlotShift;
  PackCompressionBlockShift = 16;
  PackCompressionBlockSize = 1 shl PackCompressionBlockShift;
  PackCompressedBufferSize = 72112;
  PackSlotRangeError = 'Номер файла не может быть более ';

{$IFDEF SWITCH}
function NativeClose(Handle: LongInt): LongInt; cdecl; external name 'close';
{$ENDIF}

function ReadPackageFile(Handle: THandle; var Buffer; ByteCount: Cardinal; out BytesRead: Cardinal): Boolean;
var
  Count: LongInt;
begin
  Count := FileRead(Handle, Buffer, ByteCount);
  Result := Count >= 0;
  if Result then
    BytesRead := Count
  else
    BytesRead := 0;
end;

function WritePackageFile(Handle: THandle; const Buffer; ByteCount: Cardinal; out BytesWritten: Cardinal): Boolean;
var
  Count: LongInt;
begin
  Count := FileWrite(Handle, Buffer, ByteCount);
  Result := Count >= 0;
  if Result then
    BytesWritten := Count
  else
    BytesWritten := 0;
end;

function ClosePackageFile(Handle: THandle): Boolean;
begin
  // SysUtils.FileClose discards the result; the package API reports close failures.
{$IFDEF MSWINDOWS}
  Result := Windows.CloseHandle(Handle);
{$ENDIF}
{$IFDEF UNIX}
  Result := fpClose(Handle) = 0;
{$ENDIF}
{$IFDEF WASI}
  Result := __wasi_fd_close(Handle) = __WASI_ERRNO_SUCCESS;
{$ENDIF}
{$IFDEF SWITCH}
  Result := NativeClose(Handle) = 0;
{$ENDIF}
end;

function OffsetPackPointer(Data: Pointer; ByteOffset: Cardinal): Pointer;
begin
  Result := Pointer(PAnsiChar(Data) + ByteOffset);
end;

function AnsiBeforeFirstDelimiter(Text, Delimiters: AnsiString): AnsiString;
var
  i, j: Integer;
begin
  i := 1;
  while i <= Length(Text) do
  begin
    for j := 1 to Length(Delimiters) do
      if Delimiters[j] = Text[i] then
      begin
        Result := Copy(Text, 1, i - 1);
        Exit;
      end;
    Inc(i);
  end;
  Result := Text;
end;

function AnsiAfterFirstDelimiter(Text, Delimiters: AnsiString): AnsiString;
var
  i, j: Integer;
begin
  i := 1;
  while i <= Length(Text) do
  begin
    for j := 1 to Length(Delimiters) do
      if Delimiters[j] = Text[i] then
      begin
        Result := Copy(Text, i + 1, Length(Text) - i);
        Exit;
      end;
    Inc(i);
  end;
  Result := '';
end;

constructor TPackFileEC.Create;
var
  i: Integer;
begin
  PackageHandle := THandle(-1);
  UseLooseFiles := False;
  PackagePath := '';
  RootFolder := nil;
  RootSubtreeOffset := 0;
  NextPack := nil;
  PrevPack := nil;
  CollectionIndex := -1;
  for i := Low(OpenSlots) to High(OpenSlots) do
    OpenSlots[i].IsAvailable := True;
end;

destructor TPackFileEC.Destroy;
begin
  CloseAllOpenEntrySlots;
  CloseForDestroy;
end;

procedure TPackFileEC.SetPackagePath(NewPackagePath: AnsiString);
begin
  PackagePath := NewPackagePath;
end;

procedure TPackFileEC.CloseAllOpenEntrySlots;
var
  i: Integer;
begin
  for i := Low(OpenSlots) to High(OpenSlots) do
    if not OpenSlots[i].IsAvailable then
    begin
      CloseEntrySlot(i);
      OpenSlots[i].IsAvailable := True;
    end;
end;

function TPackFileEC.Open: Boolean;
var
  BytesRead: Cardinal;
begin
  if (PackageHandle <> THandle(-1)) or (RootFolder <> nil) then
    Close;
  if UseLooseFiles then
  begin
    RootSubtreeOffset := 0;
    RootFolder := THsFolderEC.Create('');
    RootFolder.InitializeEmpty;
    Result := True;
    Exit;
  end;

  PackageHandle := FileOpen(NativeGamePath(PackagePath), fmOpenReadWrite or fmShareDenyNone);
  // Installed packages can be read-only, including browser HTTP assets.
  if PackageHandle = THandle(-1) then
    PackageHandle := FileOpen(NativeGamePath(PackagePath), fmOpenRead or fmShareDenyNone);
  if PackageHandle = THandle(-1) then
  begin
    raise Exception.Create('Error openning package file [READ]:' + PackagePath);
    PackageHandle := THandle(-1);
    Exit;
  end;

  if not ReadPackageFile(PackageHandle, RootSubtreeOffset, SizeOf(RootSubtreeOffset), BytesRead) then
  begin
    ClosePackageFile(PackageHandle);
    raise Exception.Create('Error reading package file:' + PackagePath);
    PackageHandle := THandle(-1);
    Exit;
  end;

  RootFolder := THsFolderEC.Create('');
  if not RootFolder.Load(PackageHandle, RootSubtreeOffset) then
  begin
    RootFolder.Free;
    RootFolder := nil;
    Close;
    raise Exception.Create('Error reading file system of the package file:' + PackagePath);
    Exit;
  end;

  Result := True;
end;

function TPackFileEC.Close: Boolean;
var
  Success: Boolean;
begin
  Result := False;
  if (PackageHandle = THandle(-1)) and (RootFolder = nil) then
    Exit;
  CloseAllOpenEntrySlots;
  if RootFolder <> nil then
  begin
    RootFolder.Free;
    RootFolder := nil;
  end;
  if PackageHandle <> THandle(-1) then
    Success := ClosePackageFile(PackageHandle)
  else
    Success := True;
  PackageHandle := THandle(-1);
  if Success then
    Result := True;
end;

function TPackFileEC.CloseForDestroy: Boolean;
var
  Success: Boolean;
begin
  Result := False;
  if (PackageHandle = THandle(-1)) and (RootFolder = nil) then
    Exit;
  CloseAllOpenEntrySlots;
  if RootFolder <> nil then
  begin
    RootFolder.Free;
    RootFolder := nil;
  end;
  if PackageHandle <> THandle(-1) then
    Success := ClosePackageFile(PackageHandle)
  else
    Success := True;
  PackageHandle := THandle(-1);
  if Success then
    Result := True;
end;

function TPackFileEC.FindFreeOpenSlotIndex: Integer;
var
  i: Integer;
begin
  for i := Low(OpenSlots) to High(OpenSlots) do
    if OpenSlots[i].IsAvailable then
    begin
      Result := i;
      Exit
    end;
  Result := -1;
end;

function TPackFileEC.OpenEntryByPath(EntryPath: AnsiString; DesiredAccess: Cardinal): Integer;
var
  Slot: Integer;
  Entry: PPackEntryEC;
  Position: Cardinal;
  FilePath: UnicodeString;
begin
  Result := -1;
  Slot := FindFreeOpenSlotIndex;
  if Slot = -1 then
    Exit;
  if RootFolder = nil then
    raise Exception.Create('Package not opened :' + EntryPath);
  if not UseLooseFiles then
  begin
    Entry := RootFolder.ResolveEntryByPath(EntryPath);
    if Entry = nil then
      Exit;
  end
  else
  begin
    // Package keys above are unchanged; only loose files need OS path lookup.
    FilePath := NativeGamePath(LooseFileRoot + EntryPath);
    if not SysUtils.FileExists(FilePath) then
      Exit;
    OpenSlots[Slot].FileHandle := FileOpen(FilePath, DesiredAccess or fmShareDenyWrite);
    if OpenSlots[Slot].FileHandle = THandle(-1) then
      Exit;
    OpenSlots[Slot].DataStartOffset := 0;
    OpenSlots[Slot].CurrentDataOffset := 0;
    OpenSlots[Slot].DataSize := FileSeek(OpenSlots[Slot].FileHandle, Int64(0), fsFromEnd);
    OpenSlots[Slot].CompressedBlockBuffer := nil;
    OpenSlots[Slot].DecompressedBlockBuffer := nil;
    OpenSlots[Slot].UsesChainedBlocks := False;
    OpenSlots[Slot].CurrentBlockIndex := -1;
    if OpenSlots[Slot].DataSize = $FFFFFFFF then
      raise Exception.Create('Сбой в файловой системе :' + EntryPath);
    Position := FileSeek(OpenSlots[Slot].FileHandle, Int64(0), fsFromBeginning);
    if Position = $FFFFFFFF then
      raise Exception.Create('Сбой в файловой системе:' + EntryPath);
    OpenSlots[Slot].IsAvailable := False;
    Result := Slot;
    Exit;
  end;
  if PackageHandle = THandle(-1) then
    Exit;
  OpenSlots[Slot].FileHandle := PackageHandle;
  OpenSlots[Slot].DataStartOffset := Entry.TargetOffset + 4;
  OpenSlots[Slot].CurrentDataOffset := Entry.TargetOffset + 4;
  OpenSlots[Slot].DataSize := Entry.DataSize;
  OpenSlots[Slot].IsAvailable := False;
  OpenSlots[Slot].UsesChainedBlocks := Entry.Kind = 2;
  OpenSlots[Slot].CurrentBlockIndex := -1;
  OpenSlots[Slot].NextChainedBlockIndex := 0;
  OpenSlots[Slot].NextChainedBlockOffset := OpenSlots[Slot].DataStartOffset;
  if OpenSlots[Slot].UsesChainedBlocks then
  begin
    OpenSlots[Slot].CompressedBlockBuffer := AllocMem(PackCompressedBufferSize);
    OpenSlots[Slot].DecompressedBlockBuffer := AllocMem(PackCompressionBlockSize);
  end
  else
  begin
    OpenSlots[Slot].CompressedBlockBuffer := nil;
    OpenSlots[Slot].DecompressedBlockBuffer := nil;
  end;
  Position := FileSeek(OpenSlots[Slot].FileHandle, Int64(OpenSlots[Slot].CurrentDataOffset), fsFromBeginning);
  if Position = $FFFFFFFF then
    raise Exception.Create('Сбой в пакетном файле :' + PackagePath + ':' + EntryPath);
  Result := Slot;
end;

function TPackFileEC.CreateLooseFile(FilePath: WideString): Integer;
var
  Slot: Integer;
begin
  Result := -1;
  Slot := FindFreeOpenSlotIndex;
  if Slot = -1 then
    Exit;
  OpenSlots[Slot].FileHandle := FileCreate(NativeGamePath(FilePath), fmShareDenyWrite, &666);
  if OpenSlots[Slot].FileHandle = THandle(-1) then
    Exit;
  OpenSlots[Slot].DataStartOffset := 0;
  OpenSlots[Slot].CurrentDataOffset := 0;
  OpenSlots[Slot].DataSize := 0;
  OpenSlots[Slot].CompressedBlockBuffer := nil;
  OpenSlots[Slot].DecompressedBlockBuffer := nil;
  OpenSlots[Slot].UsesChainedBlocks := False;
  OpenSlots[Slot].CurrentBlockIndex := -1;
  OpenSlots[Slot].IsAvailable := False;
  Result := Slot;
end;

function TPackFileEC.CloseEntrySlot(SlotIndex: Cardinal): Boolean;
begin
  Result := False;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  Result := True;
  if OpenSlots[SlotIndex].FileHandle = PackageHandle then
  begin
    if OpenSlots[SlotIndex].UsesChainedBlocks then
    begin
      FreeMem(OpenSlots[SlotIndex].CompressedBlockBuffer);
      OpenSlots[SlotIndex].CompressedBlockBuffer := nil;
      FreeMem(OpenSlots[SlotIndex].DecompressedBlockBuffer);
      OpenSlots[SlotIndex].DecompressedBlockBuffer := nil;
    end;
    OpenSlots[SlotIndex].IsAvailable := True;
  end
  else
  begin
    if not Boolean(ClosePackageFile(OpenSlots[SlotIndex].FileHandle)) then
      raise Exception.Create('Ошибка закрытия файла : ' + SysUtils.IntToStr(SlotIndex));
    if OpenSlots[SlotIndex].UsesChainedBlocks then
    begin
      FreeMem(OpenSlots[SlotIndex].CompressedBlockBuffer);
      OpenSlots[SlotIndex].CompressedBlockBuffer := nil;
      FreeMem(OpenSlots[SlotIndex].DecompressedBlockBuffer);
      OpenSlots[SlotIndex].DecompressedBlockBuffer := nil;
    end;
    OpenSlots[SlotIndex].IsAvailable := True;
  end;
end;

function TPackFileEC.TryGetChainedBlockStoredSizeAtIndex(FirstBlockOffset, BlockIndex: Cardinal; out StoredSize: Cardinal): Boolean;
var
  BytesRead, Offset: Cardinal;
begin
  Result := False;
  Offset := FirstBlockOffset;
  while True do
  begin
    if FileSeek(PackageHandle, Int64(Offset), fsFromBeginning) <> Int64(Offset) then
      Exit;
    if not ReadPackageFile(PackageHandle, StoredSize, SizeOf(StoredSize), BytesRead) or (BytesRead <> SizeOf(StoredSize)) then
      Exit;
    if BlockIndex = 0 then
      Break;
    Dec(BlockIndex);
    Offset := Offset + StoredSize + SizeOf(StoredSize);
  end;
  Result := True;
end;

function TPackFileEC.ReadEntrySlot(SlotIndex: Cardinal; Buffer: Pointer; ByteCount: Cardinal): Boolean;
var
  BytesRead, BlockIndex, BlockOffset, ChunkSize, StoredSize, RelativeOffset, BlockSize: Cardinal;
  Decoded, Dest: Pointer;
begin
  Result := False;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  if OpenSlots[SlotIndex].UsesChainedBlocks then
  begin
    RelativeOffset := OpenSlots[SlotIndex].CurrentDataOffset - OpenSlots[SlotIndex].DataStartOffset;
    if (RelativeOffset > OpenSlots[SlotIndex].DataSize) or (ByteCount > OpenSlots[SlotIndex].DataSize - RelativeOffset) then
      Exit;
    Decoded := OpenSlots[SlotIndex].DecompressedBlockBuffer;
    Dest := Buffer;
    while ByteCount <> 0 do
    begin
      RelativeOffset := OpenSlots[SlotIndex].CurrentDataOffset - OpenSlots[SlotIndex].DataStartOffset;
      BlockIndex := RelativeOffset shr PackCompressionBlockShift;
      BlockOffset := RelativeOffset - BlockIndex * PackCompressionBlockSize;
      ChunkSize := ByteCount;
      if PackCompressionBlockSize - BlockOffset < ChunkSize then
        ChunkSize := PackCompressionBlockSize - BlockOffset;
      if OpenSlots[SlotIndex].CurrentBlockIndex <> Integer(BlockIndex) then
      begin
        Result := False;
        // Sequential reads need only the next header. Always seek explicitly:
        // other open entries share the package handle and may have moved it.
        if BlockIndex = OpenSlots[SlotIndex].NextChainedBlockIndex then
        begin
          if FileSeek(PackageHandle, Int64(OpenSlots[SlotIndex].NextChainedBlockOffset), fsFromBeginning)
              <> Int64(OpenSlots[SlotIndex].NextChainedBlockOffset) then
            Exit;
          if not ReadPackageFile(PackageHandle, StoredSize, SizeOf(StoredSize), BytesRead) or (BytesRead <> SizeOf(StoredSize)) then
            Exit;
          Inc(OpenSlots[SlotIndex].NextChainedBlockOffset, StoredSize + SizeOf(StoredSize));
        end
        else
        begin
          if not TryGetChainedBlockStoredSizeAtIndex(OpenSlots[SlotIndex].DataStartOffset, BlockIndex, StoredSize) then
            Exit;
          OpenSlots[SlotIndex].NextChainedBlockOffset := FileSeek(PackageHandle, Int64(0), fsFromCurrent) + StoredSize;
        end;
        OpenSlots[SlotIndex].NextChainedBlockIndex := BlockIndex + 1;
        if StoredSize > PackCompressedBufferSize then
          Exit;
        Result := ReadPackageFile(PackageHandle, OpenSlots[SlotIndex].CompressedBlockBuffer^, StoredSize, BytesRead);
        if not Result or (BytesRead <> StoredSize) then
        begin
          Result := False;
          Exit;
        end;
        // A failed inflate may already have overwritten the previous block.
        OpenSlots[SlotIndex].CurrentBlockIndex := -1;
        BlockSize := OpenSlots[SlotIndex].DataSize - BlockIndex * PackCompressionBlockSize;
        if BlockSize > PackCompressionBlockSize then
          BlockSize := PackCompressionBlockSize;
        Result := ExpandZL02(Decoded, BlockSize, OpenSlots[SlotIndex].CompressedBlockBuffer, StoredSize) = Integer(BlockSize);
        if not Result then
          Exit;
        OpenSlots[SlotIndex].CurrentBlockIndex := BlockIndex;
      end;
      Move(OffsetPackPointer(Decoded, BlockOffset)^, Dest^, ChunkSize);
      Dest := OffsetPackPointer(Dest, ChunkSize);
      Dec(ByteCount, ChunkSize);
      Inc(OpenSlots[SlotIndex].CurrentDataOffset, ChunkSize);
    end;
    Result := True;
  end
  else
  begin
    FileSeek(OpenSlots[SlotIndex].FileHandle, Int64(OpenSlots[SlotIndex].CurrentDataOffset), fsFromBeginning);
    Result := ReadPackageFile(OpenSlots[SlotIndex].FileHandle, Buffer^, ByteCount, BytesRead);
    Result := Result and (ByteCount = BytesRead);
    Inc(OpenSlots[SlotIndex].CurrentDataOffset, BytesRead);
  end;
end;

function TPackFileEC.WriteEntrySlot(SlotIndex: Cardinal; Buffer: Pointer; ByteCount: Cardinal): Boolean;
var
  BytesWritten, Size: Cardinal;
begin
  Result := False;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  if OpenSlots[SlotIndex].UsesChainedBlocks then
    raise Exception.Create('Ошибочная операция записи в сжатый файл');
  FileSeek(OpenSlots[SlotIndex].FileHandle, Int64(OpenSlots[SlotIndex].CurrentDataOffset), fsFromBeginning);
  Result := WritePackageFile(OpenSlots[SlotIndex].FileHandle, Buffer^, ByteCount, BytesWritten);
  Result := Result and (ByteCount = BytesWritten);
  Inc(OpenSlots[SlotIndex].CurrentDataOffset, BytesWritten);
  Size := OpenSlots[SlotIndex].CurrentDataOffset - OpenSlots[SlotIndex].DataStartOffset;
  if Size > OpenSlots[SlotIndex].DataSize then
    OpenSlots[SlotIndex].DataSize := Size;
end;

function TPackFileEC.SeekEntrySlot(SlotIndex, Offset: Cardinal; Origin: Integer): Boolean;
var
  Position, BlockIndex: Cardinal;
begin
  Result := False;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  if Origin = fsFromCurrent then
    Offset := OpenSlots[SlotIndex].CurrentDataOffset + Offset - OpenSlots[SlotIndex].DataStartOffset
  else if Origin = fsFromEnd then
    Offset := OpenSlots[SlotIndex].DataSize - Offset;
  if OpenSlots[SlotIndex].UsesChainedBlocks then
  begin
    if Offset > OpenSlots[SlotIndex].DataSize then
      Exit;
    BlockIndex := Offset shr PackCompressionBlockShift;
    if OpenSlots[SlotIndex].CurrentBlockIndex <> Integer(BlockIndex) then
      OpenSlots[SlotIndex].CurrentBlockIndex := -1;
    OpenSlots[SlotIndex].CurrentDataOffset := OpenSlots[SlotIndex].DataStartOffset + Offset;
  end
  else
  begin
    Position := FileSeek(OpenSlots[SlotIndex].FileHandle, Int64(OpenSlots[SlotIndex].DataStartOffset + Offset), fsFromBeginning);
    if Position = $FFFFFFFF then
      raise Exception.Create('Ошибка установки указателя в пакетном файле :' + PackagePath);
    OpenSlots[SlotIndex].CurrentDataOffset := Position;
  end;
  Result := True;
end;

function TPackFileEC.GetEntrySlotPosition(SlotIndex: Cardinal): Cardinal;
begin
  Result := $FFFFFFFF;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  Result := OpenSlots[SlotIndex].CurrentDataOffset - OpenSlots[SlotIndex].DataStartOffset;
end;

function TPackFileEC.GetEntrySlotSize(SlotIndex: Cardinal): Cardinal;
begin
  Result := $FFFFFFFF;
  if SlotIndex = $FFFFFFFF then
    Exit;
  if SlotIndex > High(OpenSlots) then
    raise Exception.Create(PackSlotRangeError + SysUtils.IntToStr(High(OpenSlots)) + ': ' + SysUtils.IntToStr(SlotIndex));
  if OpenSlots[SlotIndex].IsAvailable then
    Exit;
  Result := OpenSlots[SlotIndex].DataSize;
end;

constructor THsFolderEC.Create(FolderName: AnsiString);
begin
  EntryBuffer := nil;
  HeaderSize := 12;
  EntryCount := 0;
  EntryRecordSize := DiskPackEntrySize;
  Parent := nil;
  OriginalName := FolderName;
  UpperName := SysUtils.UpperCase(FolderName);
  ChangedFlag := False;
  InitializedEmptyFlag := False;
end;

constructor THsFolderEC.CreateChild(FolderName: AnsiString; Parent: THsFolderEC);
begin
  EntryBuffer := nil;
  HeaderSize := 12;
  EntryCount := 0;
  EntryRecordSize := DiskPackEntrySize;
  Self.Parent := Parent;
  OriginalName := FolderName;
  UpperName := SysUtils.UpperCase(FolderName);
  ChangedFlag := False;
  InitializedEmptyFlag := False;
end;

destructor THsFolderEC.Destroy;
begin
  Unload;
end;

function THsFolderEC.GetEntry(Index: Cardinal): PPackEntryEC;
begin
  if Index < EntryCount then
    Result := OffsetPackPointer(EntryBuffer, SizeOf(TPackEntryEC) * Index)
  else
    Result := nil;
end;

function THsFolderEC.FindEntry(EntryName: AnsiString): PPackEntryEC;
var
  i: Integer;
  Entry: PPackEntryEC;
begin
  EntryName := SysUtils.UpperCase(EntryName);
  Result := nil;
  for i := 0 to EntryCount - 1 do
  begin
    Entry := GetEntry(i);
    if Entry.Flags = 0 then
      if SysUtils.StrComp(Entry.UpperName, PAnsiChar(EntryName)) = 0 then
      begin
        Result := Entry;
        Break;
      end;
  end;
end;

procedure THsFolderEC.InitializeEmpty;
begin
  EntryCount := 0;
  EntryRecordSize := DiskPackEntrySize;
  HeaderSize := EntryRecordSize * EntryCount + 12;
  EntryBuffer := nil;
  InitializedEmptyFlag := True;
  UpdateParentEntry;
end;

function THsFolderEC.Load(FileHandle: THandle; SubtreeOffset: Cardinal): Boolean;
var
  BytesRead: Cardinal;
  DiskEntry: array[0..DiskPackEntrySize - 1] of Byte;
  Success: Boolean;
  i: Integer;
  Entry: PPackEntryEC;
  Folder: THsFolderEC;
begin
  Result := False;
  if EntryBuffer <> nil then
    Exit;
  InitializedEmptyFlag := False;
  ChangedFlag := False;
  FileSeek(FileHandle, Int64(SubtreeOffset), fsFromBeginning);
  Success := ReadPackageFile(FileHandle, HeaderSize, 12, BytesRead);
  if not Success then
    Exit;
  if BytesRead <> 12 then
    Exit;
  if EntryRecordSize <> DiskPackEntrySize then
    Exit;
  EntryBuffer := AllocMem(EntryCount * SizeOf(TPackEntryEC));
  for i := 0 to EntryCount - 1 do
  begin
    Success := ReadPackageFile(FileHandle, DiskEntry, DiskPackEntrySize, BytesRead);
    if not Success or (BytesRead <> EntryRecordSize) then
    begin
      Unload;
      Exit
    end;
    // The disk record ends in a saved 32-bit pointer, which is discarded.
    // In-memory entries have a native-sized ChildFolder and a different stride.
    Move(DiskEntry, GetEntry(i)^, DiskPackEntrySize - SizeOf(Cardinal));
  end;
  for i := 0 to EntryCount - 1 do
  begin
    Entry := GetEntry(i);
    Entry.ChildFolder := nil;
    Entry.KindCopy := Entry.Kind;
  end;
  for i := 0 to EntryCount - 1 do
  begin
    Entry := GetEntry(i);
    if (Entry.Kind = 3) and (Entry.Flags = 0) then
    begin
      Folder := THsFolderEC.CreateChild(Entry.OriginalName + '', Self);
      Entry.ChildFolder := Folder;
      Success := Folder.Load(FileHandle, Entry.TargetOffset);
      if not Success then
      begin
        Unload;
        Exit
      end;
    end;
  end;
  Result := True;
end;

procedure THsFolderEC.Unload;
var
  i: Integer;
  Entry: PPackEntryEC;
  Folder: THsFolderEC;
begin
  if EntryBuffer <> nil then
  begin
    for i := 0 to EntryCount - 1 do
    begin
      Entry := GetEntry(i);
      if (Entry.Kind = 3) and (Entry.Flags = 0) then
      begin
        Folder := Entry.ChildFolder;
        if Folder <> nil then
          Folder.Free;
        Entry.ChildFolder := nil;
      end;
    end;
    FreeMem(EntryBuffer);
    EntryBuffer := nil;
    EntryCount := 0;
    HeaderSize := EntryCount * EntryRecordSize + 12;
    ChangedFlag := True;
    UpdateParentEntry;
  end;
end;

function THsFolderEC.ResolveEntryByPath(EntryPath: AnsiString): PPackEntryEC;
var
  Head, Tail: AnsiString;
  Entry: PPackEntryEC;
  Folder: THsFolderEC;
begin
  Result := nil;
  Head := AnsiBeforeFirstDelimiter(EntryPath, '/\');
  Tail := AnsiAfterFirstDelimiter(EntryPath, '/\');
  Entry := FindEntry(Head);
  if Entry <> nil then
  begin
    if Entry.Kind = 3 then
    begin
      if Tail = '' then
        Result := Entry
      else
      begin
        Folder := Entry.ChildFolder;
        Result := Folder.ResolveEntryByPath(Tail);
      end;
    end
    else if Tail = '' then
      Result := Entry;
  end;
end;

procedure THsFolderEC.UpdateParentEntry;
var
  Entry: PPackEntryEC;
begin
  if Parent <> nil then
  begin
    Entry := Parent.FindEntry(OriginalName);
    if Entry = nil then
      raise Exception.Create('Сбой в файловой системе пакетного файла - Folder: ' + UpperName);
    if Entry.Kind <> 3 then
      raise Exception.Create('Конфликт имен файл/директория: ' + UpperName);
    Entry.StoredSize := HeaderSize;
    Entry.TargetOffset := 0;
    Parent.ChangedFlag := True;
  end;
end;

constructor TPackCollectionEC.Create;
var
  i: Integer;
begin
  NameToPackIndexHash := nil;
  UseFastNameIndex := False;
  LastPack := nil;
  FirstPack := nil;
  for i := Low(PackByIndex) to High(PackByIndex) do
    PackByIndex[i] := nil;
end;

destructor TPackCollectionEC.Destroy;
begin
  Clear(False);
end;

procedure TPackCollectionEC.Clear(FreePacks: Boolean);
var
  i: Integer;
begin
  for i := Low(PackByIndex) to High(PackByIndex) do
    PackByIndex[i] := nil;
  if NameToPackIndexHash <> nil then
  begin
    NameToPackIndexHash.Free;
    NameToPackIndexHash := nil;
  end;
  while FirstPack <> nil do
    RemovePack(FirstPack, FreePacks);
end;

procedure TPackCollectionEC.AddPackToFront(Pack: TPackFileEC);
var
  Item: TPackFileEC;
  Count, i: Integer;
begin
  for i := Low(PackByIndex) to High(PackByIndex) do
    PackByIndex[i] := nil;
  if FirstPack = nil then
  begin
    FirstPack := Pack;
    LastPack := Pack;
    Pack.NextPack := nil;
    Pack.PrevPack := nil;
    Item := FirstPack;
    Count := 0;
    while Item <> nil do
    begin
      Item.CollectionIndex := Count;
      PackByIndex[Count] := Item;
      Inc(Count);
      Item := Item.NextPack;
    end;
  end
  else
  begin
    Pack.PrevPack := nil;
    Pack.NextPack := FirstPack;
    FirstPack.PrevPack := Pack;
    FirstPack := Pack;
    Item := FirstPack;
    Count := 0;
    while Item <> nil do
    begin
      Item.CollectionIndex := Count;
      PackByIndex[Count] := Item;
      Inc(Count);
      Item := Item.NextPack;
    end;
  end;
end;

procedure TPackCollectionEC.AddPackToBack(Pack: TPackFileEC);
var
  Item: TPackFileEC;
  Count, i: Integer;
begin
  for i := Low(PackByIndex) to High(PackByIndex) do
    PackByIndex[i] := nil;
  if FirstPack = nil then
  begin
    FirstPack := Pack;
    LastPack := Pack;
    Pack.NextPack := nil;
    Pack.PrevPack := nil;
    Item := FirstPack;
    Count := 0;
    while Item <> nil do
    begin
      Item.CollectionIndex := Count;
      PackByIndex[Count] := Item;
      Inc(Count);
      Item := Item.NextPack;
    end;
  end
  else
  begin
    Pack.PrevPack := LastPack;
    Pack.NextPack := nil;
    LastPack.NextPack := Pack;
    LastPack := Pack;
    Item := FirstPack;
    Count := 0;
    while Item <> nil do
    begin
      Item.CollectionIndex := Count;
      PackByIndex[Count] := Item;
      Inc(Count);
      Item := Item.NextPack;
    end;
  end;
end;

procedure TPackCollectionEC.RemovePack(Pack: TPackFileEC; FreePack: Boolean);
var
  Item: TPackFileEC;
  Count, i: Integer;
begin
  for i := Low(PackByIndex) to High(PackByIndex) do
    PackByIndex[i] := nil;
  if Pack.PrevPack <> nil then
    Pack.PrevPack.NextPack := Pack.NextPack;
  if Pack.NextPack <> nil then
    Pack.NextPack.PrevPack := Pack.PrevPack;
  if FirstPack = Pack then
    FirstPack := Pack.NextPack;
  if LastPack = Pack then
    LastPack := Pack.PrevPack;
  if FreePack then
    Pack.Free;
  Item := FirstPack;
  Count := 0;
  while Item <> nil do
  begin
    Item.CollectionIndex := Count;
    PackByIndex[Count] := Item;
    Inc(Count);
    Item := Item.NextPack;
  end;
end;

function TPackCollectionEC.OpenAllPackages: Boolean;
var
  Pack: TPackFileEC;
begin
  Result := False;
  if UseFastNameIndex then
  begin
    if NameToPackIndexHash <> nil then
      NameToPackIndexHash.Free;
    NameToPackIndexHash := THashEC.Create;
    NameToPackIndexHash.InitializeEmptyTable(Length(NameToPackIndexHash.Slots));
  end;
  Pack := FirstPack;
  while Pack <> nil do
  begin
    if not Pack.Open then
      Break;
    Pack := Pack.NextPack;
  end;
  if Pack <> nil then
  begin
    Pack := Pack.PrevPack;
    while Pack <> nil do
    begin
      Pack.Close;
      Pack := Pack.PrevPack;
    end;
    Exit;
  end;
  Result := True;
end;

function TPackCollectionEC.CloseAllPackages: Boolean;
var
  Pack: TPackFileEC;
begin
  Pack := FirstPack;
  while Pack <> nil do
  begin
    Pack.Close;
    Pack := Pack.NextPack;
  end;
  if NameToPackIndexHash <> nil then
  begin
    NameToPackIndexHash.Free;
    NameToPackIndexHash := nil;
  end;
  Result := True;
end;

function TPackCollectionEC.GetPackByIndex(PackIndex: Integer): TPackFileEC;
var
  Pack: TPackFileEC;
begin
  Pack := FirstPack;
  while Pack <> nil do
  begin
    if PackIndex = 0 then
      Break;
    Pack := Pack.NextPack;
    Dec(PackIndex);
  end;
  Result := Pack;
end;

function TPackCollectionEC.OpenEntryByPathAcrossPackages(
    EntryPath: AnsiString;
    DesiredAccess: Cardinal;
    FirstPackageOnly: Boolean
): Integer;
var
  Pack: TPackFileEC;
  Slot, Index, HashSlot, MappedIndex: Integer;
begin
  Result := -1;
  Index := 0;
  Slot := -1;
  if UseFastNameIndex and not FirstPackageOnly then
  begin
    HashSlot := NameToPackIndexHash.FindOrInsertKeySlot(EntryPath);
    if HashSlot <> -1 then
    begin
      MappedIndex := NameToPackIndexHash.GetSlotMappedValue(HashSlot);
      if MappedIndex = -1 then
      begin
        Pack := FirstPack;
        while Pack <> nil do
        begin
          Slot := Pack.OpenEntryByPath(EntryPath, DesiredAccess);
          if Slot <> -1 then
            Break;
          Pack := Pack.NextPack;
        end;
        if Slot = -1 then
          Exit;
        MappedIndex := Pack.CollectionIndex;
        NameToPackIndexHash.SetSlotMappedValue(HashSlot, MappedIndex);
      end
      else
      begin
        Pack := PackByIndex[MappedIndex];
        Slot := Pack.OpenEntryByPath(EntryPath, DesiredAccess);
        if Slot = -1 then
          NameToPackIndexHash.NoteStaleMappedValue;
      end;
      if Slot <> -1 then
      begin
        Result := MappedIndex * PackOpenSlotCount + Slot;
        Exit;
      end;
    end;
  end;
  Pack := FirstPack;
  while Pack <> nil do
  begin
    Slot := Pack.OpenEntryByPath(EntryPath, DesiredAccess);
    if Slot <> -1 then
      Break;
    if FirstPackageOnly then
      Exit;
    Pack := Pack.NextPack;
    Inc(Index);
  end;
  if Slot <> -1 then
    Result := Index * PackOpenSlotCount + Slot;
end;

function TPackCollectionEC.CreateLooseFile(FilePath: WideString): Integer;
var
  Slot: Integer;
begin
  Result := -1;
  if FirstPack <> nil then
  begin
    Slot := FirstPack.CreateLooseFile(FilePath);
    if Slot <> -1 then
      Result := Slot;
  end;
end;

function TPackCollectionEC.CloseEntryHandle(Handle: Integer): Boolean;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := False;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.CloseEntrySlot(Handle - Index * PackOpenSlotCount);
end;

function TPackCollectionEC.ReadEntryHandle(Handle: Integer; var Buffer; ByteCount: Cardinal): Boolean;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := False;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.ReadEntrySlot(Handle - Index * PackOpenSlotCount, @Buffer, ByteCount);
end;

function TPackCollectionEC.WriteEntryHandle(Handle: Integer; var Buffer; ByteCount: Cardinal): Boolean;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := False;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.WriteEntrySlot(Handle - Index * PackOpenSlotCount, @Buffer, ByteCount);
end;

function TPackCollectionEC.SeekEntryHandle(Handle: Integer; Offset: Cardinal; Origin: Integer): Boolean;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := False;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.SeekEntrySlot(Handle - Index * PackOpenSlotCount, Offset, Origin);
end;

function TPackCollectionEC.GetEntryHandlePosition(Handle: Integer): Cardinal;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := $FFFFFFFF;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.GetEntrySlotPosition(Handle - Index * PackOpenSlotCount);
end;

function TPackCollectionEC.GetEntryHandleSize(Handle: Integer): Cardinal;
var
  Pack: TPackFileEC;
  Index: Integer;
begin
  Result := $FFFFFFFF;
  Index := Handle shr PackOpenSlotShift;
  Pack := GetPackByIndex(Index);
  if Pack <> nil then
    Result := Pack.GetEntrySlotSize(Handle - Index * PackOpenSlotCount);
end;

function MatchLookupKeySuffix(var Key: AnsiString; SuffixBytes: PAnsiChar; SuffixLength: Integer): Boolean;
var
  i, j, First, KeyLength: Integer;
begin
  KeyLength := Length(Key);
  if KeyLength > 32 then
    First := KeyLength - 31
  else
    First := 1;
  j := 0;
  Result := True;
  for i := First to KeyLength do
  begin
    if Key[i] <> SuffixBytes[j] then
    begin
      Result := False;
      Break
    end;
    Inc(j);
  end;
end;

procedure CopyLookupKeySuffix(DestSuffixBytes: PAnsiChar; SuffixLength: Integer; var Key: AnsiString);
var
  i, j, First, KeyLength: Integer;
begin
  KeyLength := Length(Key);
  if KeyLength > 32 then
    First := KeyLength - 31
  else
    First := 1;
  j := 0;
  for i := First to KeyLength do
  begin
    DestSuffixBytes[j] := Key[i];
    Inc(j);
  end;
end;

constructor THashEC.Create;
begin
  InitializeEmptyTable(Length(Slots));
end;

destructor THashEC.Destroy;
begin
  ReleaseTable;
end;

function THashEC.ComputeLookupBucketAndFullHash(var Key: AnsiString; out FullHash: Cardinal): Integer;
var
  Hash: Cardinal;
  i, First, KeyLength: Integer;
begin
  KeyLength := Length(Key);
  if KeyLength > 32 then
    First := KeyLength - 31
  else
    First := 1;
  Hash := 0;
  for i := First to KeyLength do
    Hash := Ord(Key[i]) + Hash * 2;
  FullHash := Hash;
  Result := Hash and High(Slots);
end;

function THashEC.FindOrInsertKeySlot(Key: AnsiString): Integer;
var
  Bucket, Hash, i: Cardinal;
  Found: Integer;
  Temp: THashSlotEC;
begin
  Bucket := ComputeLookupBucketAndFullHash(Key, Hash);
  Found := -1;
  for i := Bucket to Bucket + 5 do
  begin
    if Slots[i].MappedValue <> -1 then
    begin
      if (Slots[i].FullHash = Hash) and MatchLookupKeySuffix(Key, @Slots[i].KeySuffix, 32) then
      begin
        Found := i;
        Inc(Slots[i].HitCount);
        Inc(OperationCount);
        Inc(HitCount);
        Inc(HitCountCopy);
        MaybeResetStatistics;
        if (i > Bucket) and (i < Cardinal(Length(Slots))) then
          if Slots[i].HitCount > Slots[i - 1].HitCount then
          begin
            Temp := Slots[i];
            Slots[i] := Slots[i - 1];
            Slots[i - 1] := Temp;
          end;
        Break;
      end;
    end
    else
    begin
      Slots[i].FullHash := Hash;
      Slots[i].HitCount := 1;
      Slots[i].Unknown0C := 1;
      CopyLookupKeySuffix(@Slots[i].KeySuffix, 32, Key);
      Found := i;
      Inc(OperationCount);
      Inc(MissCount);
      MaybeResetStatistics;
      Break;
    end;
    if i > High(Slots) then
      Break;
  end;
  if Found = -1 then
  begin
    Inc(OperationCount);
    Inc(MissCount);
    MaybeResetStatistics;
  end;
  Result := Found;
end;

procedure THashEC.SetSlotMappedValue(SlotIndex, Value: Integer);
begin
  Slots[SlotIndex].MappedValue := Value;
end;

function THashEC.InitializeEmptyTable(BucketCount: Integer): Boolean;
var
  i: Integer;
begin
  OperationCount := 0;
  HitCount := 0;
  HitCountCopy := 0;
  StaleValueCount := 0;
  MissCount := 0;
  for i := Low(Slots) to High(Slots) do
    Slots[i].MappedValue := -1;
  Result := True;
end;

function THashEC.ReleaseTable: Boolean;
begin
  Result := True;
end;

function THashEC.GetSlotMappedValue(SlotIndex: Integer): Integer;
begin
  Result := Slots[SlotIndex].MappedValue;
end;

procedure THashEC.MaybeResetStatistics;
begin
  if (OperationCount mod 100 = 0) and (OperationCount <> 0) then
  begin
    OperationCount := 0;
    HitCount := 0;
    HitCountCopy := 0;
    StaleValueCount := 0;
    MissCount := 0;
  end;
end;

procedure THashEC.NoteStaleMappedValue;
begin
  Inc(StaleValueCount);
end;

end.
