unit uheap;
{$mode objfpc}{$H+}

(*
  uheap.pas — deterministic movable-block heap for the Lisp-machine core.

  Clients retain only positive integer handles. The master table maps each
  handle to the current byte offset; Compact moves blocks and updates that
  table without changing handles. Reads and writes always pass through the
  handle API. No block address or Pascal pointer is exported.

  This implementation depends only on the Free Pascal RTL (SysUtils).
*)

interface

uses
  SysUtils;

const
  { TCell has a 29-bit payload. Split it into stable slots and a
    non-wrapping generation; exhausted slots are retired permanently. }
  HEAP_HANDLE_SLOT_BITS = 18;
  HEAP_HANDLE_SLOT_MASK = (1 shl HEAP_HANDLE_SLOT_BITS) - 1;
  HEAP_HANDLE_MAX_SLOTS = HEAP_HANDLE_SLOT_MASK;
  HEAP_HANDLE_MAX_GENERATION = (1 shl (29 - HEAP_HANDLE_SLOT_BITS)) - 1;

type
  { Базова помилка купи. }
  EHeapError = class(Exception);

  { Handle не існує, вже звільнений або ніколи не видавався. }
  EInvalidHandle = class(EHeapError);

  { У купі немає місця навіть після Compact (аналог MemoryError у Python). }
  EHeapOverflow = class(EHeapError);

  { Опис блоку в купі.
      Offset — зсув першого байта блоку в FMem;
      Len    — довжина блоку в байтах (не змінюється після Alloc);
      Handle — handle власника, 0 якщо блок вільний;
      Free   — True, якщо блок є діркою (вільною ділянкою). }
  TBlock = record
    Offset: Integer;
    Len: Integer;
    Handle: Integer;
    Free: Boolean;
  end;

  { Master pointer: те, на що вказує Handle.
    Offset — поточний зсув блоку в купі (оновлюється при Compact);
    Used   — False, якщо handle вільний і нікуди не вказує. }
  TMasterPointer = record
    Offset: Integer;
    Generation: Word;
    Used: Boolean;
    Retired: Boolean;
  end;

  { Одне переміщення блоку, яке зробив Compact. }
  TMove = record
    Handle: Integer;
    FromOff: Integer;
    ToOff: Integer;
  end;
  TMoves = array of TMove;

  { Купа з переміщуваними блоками. }
  THeap = class
  private
    FSize: Integer;
    FMem: array of Byte;
    FBlocks: array of TBlock;
    FMaster: array of TMasterPointer;   { індекс = slot; generation входить у handle }
    FFreeHandles: array of Integer;     { стек повторно доступних slot-ів }

    function SlotOf(AHandle: Integer): Integer;
    function GenerationOf(AHandle: Integer): Word;
    function EncodeHandle(ASlot: Integer; AGeneration: Word): Integer;

    { Індекс першої дірки, що вміщає ALen байтів, або -1. }
    function FirstFit(ALen: Integer): Integer;
    { Індекс блоку, що належить AHandle. Кидає EInvalidHandle. }
    function BlockOf(AHandle: Integer): Integer;
    { Видати generation-tagged handle; покоління ніколи не обертається. }
    function NewHandle: Integer;
    { Вставити блок у позицію AIndex, зсунувши решту вправо. }
    procedure InsertBlock(AIndex: Integer; const B: TBlock);
    { Видалити блок у позиції AIndex, зсунувши решту вліво. }
    procedure DeleteBlock(AIndex: Integer);
    { Злити сусідні вільні блоки: після неї немає двох дірок підряд. }
    procedure Coalesce;
    { Скільки handle уже видано/зарезервовано (розмір таблиці master pointers без індексу 0). }
    function GetHandleCount: Integer;
  public
    { Створити купу розміром ASize байтів (уся купа — одна дірка). }
    constructor Create(ASize: Integer);

    { Виділити блок довжиною ALen байтів, повернути Handle.
      Гарантує: handle валідний, блок зайнятий, інваріанти виконані.
      Стратегія: first fit; якщо дірки немає — Compact і повторний пошук;
      якщо і після цього немає — EHeapOverflow. }
    function Alloc(ALen: Integer): Integer;

    { Звільнити блок: блок стає діркою, master pointer стирається.
      Гарантує: handle після цього недійсний; сусідні дірки злиті. }
    procedure Release(AHandle: Integer);

    { Зсунути всі зайняті блоки вниз, до початку купи.
      Гарантує: зайняті блоки йдуть підряд від offset 0 у тому самому
      порядку; оновлено КОЖЕН master pointer; вміст блоків не змінився;
      handle ті самі. Повертає список реальних переміщень. }
    function Compact: TMoves;

    { Записати байти у блок AHandle з його початку (це операція write).
      Гарантує: записано рівно Length(Data) байтів, сусідні блоки не
      зачеплені. Якщо Data довші за блок — EHeapError (без обрізання). }
    procedure WriteBytes(AHandle: Integer; const Data: array of Byte);

    { Прочитати ACount байтів блоку AHandle (це операція read).
      Гарантує: повернуто копію байтів; читання за межі блоку неможливе
      (EHeapError); після Release — EInvalidHandle. }
    function ReadBytes(AHandle: Integer; ACount: Integer): TBytes;

    { Поточний offset блоку за master pointer. Гарантує: handle валідний. }
    function OffsetOf(AHandle: Integer): Integer;

    { Скільки байтів купи вільно загалом (сума всіх дірок). }
    function FreeBytes: Integer;

    { Розмір найбільшої дірки — стільки можна виділити без Compact. }
    function LargestHole: Integer;

    { Скільки байтів купи зайнято. }
    function UsedBytes: Integer;

    { Перевірити всі інваріанти купи. Кидає EHeapError на порушенні. }
    procedure CheckInvariants;

    property Size: Integer read FSize;
    { Скільки індексів таблиці master pointers існує (без індексу 0). }
    property HandleCount: Integer read GetHandleCount;
  end;

implementation

{ ---------------------------------------------------------------------------
  THeap
  --------------------------------------------------------------------------- }

constructor THeap.Create(ASize: Integer);
begin
  inherited Create;
  if ASize <= 0 then
    raise EHeapError.Create('THeap.Create: розмір купи має бути > 0');
  FSize := ASize;
  SetLength(FMem, FSize);
  { спочатку вся купа — одна велика дірка }
  SetLength(FBlocks, 1);
  FBlocks[0].Offset := 0;
  FBlocks[0].Len := FSize;
  FBlocks[0].Handle := 0;
  FBlocks[0].Free := True;
  { індекс 0 зарезервований як "жодного handle" }
  SetLength(FMaster, 1);
  FMaster[0].Offset := 0;
  FMaster[0].Generation := 0;
  FMaster[0].Used := False;
  FMaster[0].Retired := True;
  SetLength(FFreeHandles, 0);
end;

function THeap.FirstFit(ALen: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FBlocks) do
    if FBlocks[i].Free and (FBlocks[i].Len >= ALen) then
    begin
      Result := i;
      Exit;
    end;
end;

function THeap.SlotOf(AHandle: Integer): Integer;
begin
  Result := AHandle and HEAP_HANDLE_SLOT_MASK;
end;

function THeap.GenerationOf(AHandle: Integer): Word;
begin
  Result := Word(AHandle shr HEAP_HANDLE_SLOT_BITS);
end;

function THeap.EncodeHandle(ASlot: Integer; AGeneration: Word): Integer;
begin
  if (ASlot <= 0) or (ASlot > HEAP_HANDLE_MAX_SLOTS) or
     (AGeneration = 0) or (AGeneration > HEAP_HANDLE_MAX_GENERATION) then
    raise EHeapError.Create('пара slot/generation не кодується як Lisp handle');
  Result := Integer((LongWord(AGeneration) shl HEAP_HANDLE_SLOT_BITS) or
    LongWord(ASlot));
end;

function THeap.BlockOf(AHandle: Integer): Integer;
var
  i, slot: Integer;
  generation: Word;
begin
  if AHandle <= 0 then
    raise EInvalidHandle.CreateFmt('недійсний handle: %d', [AHandle]);
  slot := SlotOf(AHandle);
  generation := GenerationOf(AHandle);
  if (slot <= 0) or (slot > High(FMaster)) or (generation = 0) then
    raise EInvalidHandle.CreateFmt('недійсний або застарілий handle: %d', [AHandle]);
  if FMaster[slot].Retired or (not FMaster[slot].Used) or
     (FMaster[slot].Generation <> generation) then
    raise EInvalidHandle.CreateFmt('недійсний або застарілий handle: %d', [AHandle]);
  for i := 0 to High(FBlocks) do
    if (not FBlocks[i].Free) and (FBlocks[i].Handle = AHandle) then
    begin
      Result := i;
      Exit;
    end;
  raise EInvalidHandle.CreateFmt('handle %d не має блоку (купа розсинхронізована)',
    [AHandle]);
end;

function THeap.NewHandle: Integer;
var
  slot: Integer;
begin
  if Length(FFreeHandles) > 0 then
  begin
    slot := FFreeHandles[High(FFreeHandles)];
    SetLength(FFreeHandles, Length(FFreeHandles) - 1);
    if (slot <= 0) or (slot > High(FMaster)) then
      raise EHeapError.Create('пошкоджений список вільних heap slot-ів');
    if FMaster[slot].Used or FMaster[slot].Retired or
       (FMaster[slot].Generation = 0) or
       (FMaster[slot].Generation > HEAP_HANDLE_MAX_GENERATION) then
      raise EHeapError.Create('пошкоджений список вільних heap slot-ів');
  end
  else
  begin
    slot := Length(FMaster);
    if slot > HEAP_HANDLE_MAX_SLOTS then
      raise EHeapOverflow.Create('вичерпано простір унікальних Lisp handle slot-ів');
    SetLength(FMaster, slot + 1);
    FMaster[slot].Generation := 1;
    FMaster[slot].Retired := False;
  end;
  FMaster[slot].Offset := 0;
  FMaster[slot].Used := False;
  Result := EncodeHandle(slot, FMaster[slot].Generation);
end;

procedure THeap.InsertBlock(AIndex: Integer; const B: TBlock);
var
  i, n: Integer;
begin
  n := Length(FBlocks);
  SetLength(FBlocks, n + 1);
  for i := n downto AIndex + 1 do
    FBlocks[i] := FBlocks[i - 1];
  FBlocks[AIndex] := B;
end;

procedure THeap.DeleteBlock(AIndex: Integer);
var
  i, n: Integer;
begin
  n := Length(FBlocks);
  for i := AIndex to n - 2 do
    FBlocks[i] := FBlocks[i + 1];
  SetLength(FBlocks, n - 1);
end;

procedure THeap.Coalesce;
var
  i: Integer;
begin
  i := 0;
  while i < High(FBlocks) do
  begin
    if FBlocks[i].Free and FBlocks[i + 1].Free then
    begin
      FBlocks[i].Len := FBlocks[i].Len + FBlocks[i + 1].Len;
      DeleteBlock(i + 1);
    end
    else
      Inc(i);
  end;
end;

function THeap.Alloc(ALen: Integer): Integer;
var
  idx: Integer;
  rest: TBlock;
  dummy: TMoves;
begin
  if ALen <= 0 then
    raise EHeapError.Create('Alloc: довжина має бути > 0');
  if ALen > FSize then
    raise EHeapOverflow.CreateFmt('Alloc(%d): блок більший за всю купу (%d)',
      [ALen, FSize]);

  idx := FirstFit(ALen);
  if idx < 0 then
  begin
    { спроба зібрати фрагментацію; результат переміщень тут не потрібен }
    dummy := Compact;
    idx := FirstFit(ALen);
    if idx < 0 then
      raise EHeapOverflow.CreateFmt('Alloc(%d): немає місця навіть після Compact',
        [ALen]);
  end;

  if FBlocks[idx].Len > ALen then
  begin
    { відрізаємо хвіст дірки в окремий вільний блок }
    rest.Offset := FBlocks[idx].Offset + ALen;
    rest.Len := FBlocks[idx].Len - ALen;
    rest.Handle := 0;
    rest.Free := True;
    FBlocks[idx].Len := ALen;
    InsertBlock(idx + 1, rest);
  end;

  Result := NewHandle;
  FBlocks[idx].Free := False;
  FBlocks[idx].Handle := Result;
  FMaster[SlotOf(Result)].Offset := FBlocks[idx].Offset;
  FMaster[SlotOf(Result)].Used := True;
end;

procedure THeap.Release(AHandle: Integer);
var
  idx, slot: Integer;
begin
  idx := BlockOf(AHandle);
  slot := SlotOf(AHandle);
  FBlocks[idx].Free := True;
  FBlocks[idx].Handle := 0;
  FMaster[slot].Used := False;
  FMaster[slot].Offset := 0;

  { Never wrap a generation: retire a slot at its final generation so
    no stale TCell can ever become valid again. }
  if FMaster[slot].Generation < HEAP_HANDLE_MAX_GENERATION then
  begin
    Inc(FMaster[slot].Generation);
    SetLength(FFreeHandles, Length(FFreeHandles) + 1);
    FFreeHandles[High(FFreeHandles)] := slot;
  end
  else
    FMaster[slot].Retired := True;
  Coalesce;
end;

function THeap.Compact: TMoves;
var
  i, j, dest, n, slot: Integer;
  tmp: array of Byte;
  nb: array of TBlock;
begin
  SetLength(Result, 0);
  dest := 0;
  n := 0;

  { фаза 1: зсунути зайняті блоки вниз і оновити кожен master pointer }
  for i := 0 to High(FBlocks) do
  begin
    if FBlocks[i].Free then
      Continue;
    if FBlocks[i].Offset <> dest then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Handle := FBlocks[i].Handle;
      Result[High(Result)].FromOff := FBlocks[i].Offset;
      Result[High(Result)].ToOff := dest;
      { копіюємо через тимчасовий буфер: dest..dest+Len може перекриватися
        з From..From+Len, тому спочатку виносимо байти назовні }
      SetLength(tmp, FBlocks[i].Len);
      for j := 0 to FBlocks[i].Len - 1 do
        tmp[j] := FMem[FBlocks[i].Offset + j];
      for j := 0 to FBlocks[i].Len - 1 do
        FMem[dest + j] := tmp[j];
      FBlocks[i].Offset := dest;
    end;
    { The block carries the complete ID; the master table is slot-indexed. }
    slot := SlotOf(FBlocks[i].Handle);
    if (slot <= 0) or (slot > High(FMaster)) then
      raise EHeapError.Create('блок має handle поза master table');
    if (not FMaster[slot].Used) or FMaster[slot].Retired or
       (FMaster[slot].Generation <> GenerationOf(FBlocks[i].Handle)) then
      raise EHeapError.Create('блок має застарілий generation під час Compact');
    FMaster[slot].Offset := dest;
    Inc(dest, FBlocks[i].Len);
    Inc(n);
  end;

  { фаза 2: перебудувати список блоків — зайняті підряд + одна дірка в кінці }
  SetLength(nb, n + 1);
  j := 0;
  for i := 0 to High(FBlocks) do
    if not FBlocks[i].Free then
    begin
      nb[j] := FBlocks[i];
      Inc(j);
    end;
  nb[n].Offset := dest;
  nb[n].Len := FSize - dest;
  nb[n].Handle := 0;
  nb[n].Free := True;
  if dest >= FSize then
    SetLength(nb, n);   { купа заповнена вщерть — дірки немає }
  FBlocks := nb;
end;

procedure THeap.WriteBytes(AHandle: Integer; const Data: array of Byte);
var
  idx, i: Integer;
begin
  idx := BlockOf(AHandle);
  if Length(Data) > FBlocks[idx].Len then
    raise EHeapError.CreateFmt('WriteBytes: %d байтів не влазить у блок %d (довжина %d)',
      [Length(Data), AHandle, FBlocks[idx].Len]);
  for i := 0 to High(Data) do
    FMem[FBlocks[idx].Offset + i] := Data[i];
end;

function THeap.ReadBytes(AHandle: Integer; ACount: Integer): TBytes;
var
  idx, i: Integer;
begin
  idx := BlockOf(AHandle);
  if ACount < 0 then
    raise EHeapError.Create('ReadBytes: від''ємна кількість байтів');
  if ACount > FBlocks[idx].Len then
    raise EHeapError.CreateFmt('ReadBytes: %d байтів поза блоком %d (довжина %d)',
      [ACount, AHandle, FBlocks[idx].Len]);
  SetLength(Result, ACount);
  for i := 0 to ACount - 1 do
    Result[i] := FMem[FBlocks[idx].Offset + i];
end;

function THeap.OffsetOf(AHandle: Integer): Integer;
var
  idx, slot: Integer;
begin
  idx := BlockOf(AHandle);
  slot := SlotOf(AHandle);
  if FMaster[slot].Offset <> FBlocks[idx].Offset then
    raise EHeapError.Create('master pointer не відповідає блоку');
  Result := FMaster[slot].Offset;
end;

function THeap.FreeBytes: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FBlocks) do
    if FBlocks[i].Free then
      Inc(Result, FBlocks[i].Len);
end;

function THeap.LargestHole: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FBlocks) do
    if FBlocks[i].Free and (FBlocks[i].Len > Result) then
      Result := FBlocks[i].Len;
end;

function THeap.UsedBytes: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FBlocks) do
    if not FBlocks[i].Free then
      Inc(Result, FBlocks[i].Len);
end;

function THeap.GetHandleCount: Integer;
begin
  Result := Length(FMaster) - 1;
end;

procedure THeap.CheckInvariants;
var
  i, pos, bi, slot: Integer;
  handle: Integer;
begin
  { 1. блоки йдуть підряд і покривають усю купу }
  pos := 0;
  for i := 0 to High(FBlocks) do
  begin
    if FBlocks[i].Offset <> pos then
      raise EHeapError.CreateFmt(
        'інваріант: блок %d на offset %d, мало бути %d',
        [i, FBlocks[i].Offset, pos]);
    if FBlocks[i].Len <= 0 then
      raise EHeapError.CreateFmt('інваріант: блок %d нульової довжини', [i]);
    Inc(pos, FBlocks[i].Len);
  end;
  if pos <> FSize then
    raise EHeapError.CreateFmt('інваріант: блоки покривають %d з %d байтів',
      [pos, FSize]);

  { 2. немає двох дірок підряд }
  for i := 0 to High(FBlocks) - 1 do
    if FBlocks[i].Free and FBlocks[i + 1].Free then
      raise EHeapError.Create('інваріант: дві дірки підряд не злиті');

  { 3. вільний блок не має handle }
  for i := 0 to High(FBlocks) do
    if FBlocks[i].Free and (FBlocks[i].Handle <> 0) then
      raise EHeapError.Create('інваріант: вільний блок має handle <> 0');

  { 4. generation state is valid; every live slot maps to exactly one block. }
  for i := 1 to High(FMaster) do
  begin
    if FMaster[i].Generation > HEAP_HANDLE_MAX_GENERATION then
      raise EHeapError.CreateFmt('інваріант: завелике generation у slot %d', [i]);
    if FMaster[i].Retired and FMaster[i].Used then
      raise EHeapError.CreateFmt('інваріант: retired slot %d ще використовується', [i]);
    if FMaster[i].Retired and
       (FMaster[i].Generation <> HEAP_HANDLE_MAX_GENERATION) then
      raise EHeapError.CreateFmt('інваріант: retired slot %d має не фінальне generation', [i]);
    if FMaster[i].Used then
    begin
      if FMaster[i].Generation = 0 then
        raise EHeapError.CreateFmt('інваріант: slot %d має нульове generation', [i]);
      handle := EncodeHandle(i, FMaster[i].Generation);
      bi := BlockOf(handle);
      if FBlocks[bi].Offset <> FMaster[i].Offset then
        raise EHeapError.CreateFmt(
          'інваріант: master pointer %d = %d, а блок лежить на %d',
          [i, FMaster[i].Offset, FBlocks[bi].Offset]);
    end;
  end;

  { 5. every occupied block must name a live matching slot/generation. }
  for i := 0 to High(FBlocks) do
    if not FBlocks[i].Free then
    begin
      slot := SlotOf(FBlocks[i].Handle);
      if (slot <= 0) or (slot > High(FMaster)) then
        raise EHeapError.CreateFmt('інваріант: блок %d має handle поза master table', [i]);
      if (not FMaster[slot].Used) or FMaster[slot].Retired or
         (FMaster[slot].Generation <> GenerationOf(FBlocks[i].Handle)) then
        raise EHeapError.CreateFmt('інваріант: блок %d має застарілий handle', [i]);
    end;
end;

end.
