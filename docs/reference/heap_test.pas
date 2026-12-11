program heap_test;
{$mode objfpc}{$H+}

(*
  heap_test.pas — набір тестів для uheap.pas (купа з переміщуваними блоками).
  Той самий набір, що в heap_ref.py (Python-еталон).

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  У середовищі, де писався цей код, компілятора fpc немає, тому програма
  НЕ компілювалася і НЕ запускалася. Очікуваний запуск:
      fpc -Mobjfpc -Sh uheap.pas heap_test.pas
      ./heap_test

  Поведінка: друкує `PASS <назва>` для кожного тесту, у кінці —
  `N tests passed`. Код виходу 1, якщо хоч один тест провалився.
*)

uses
  SysUtils, uheap;

type
  TTestProc = procedure;

var
  GPassed: Integer;
  GFailed: Integer;

{ ---------------------------------------------------------------------------
  Інфраструктура тестів
  --------------------------------------------------------------------------- }

{ Перевірка всередині тесту: якщо умова хибна — підняти виняток,
  який зловить RunTest і запише тест як FAIL. }
procedure Require(ACond: Boolean; const AMsg: string);
begin
  if not ACond then
    raise Exception.Create('перевірка не пройдена: ' + AMsg);
end;

procedure RunTest(const AName: string; AProc: TTestProc);
begin
  try
    AProc;
    Inc(GPassed);
    WriteLn('PASS ', AName);
  except
    on E: Exception do
    begin
      Inc(GFailed);
      WriteLn('FAIL ', AName, ': ', E.ClassName, ': ', E.Message);
    end;
  end;
end;

{ Чи кидає Alloc саме EHeapOverflow (переповнення)? }
function AllocOverflows(AHeap: THeap; ALen: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.Alloc(ALen);
  except
    on E: EHeapOverflow do
      Result := True;
  end;
end;

{ Чи кидає Release саме EInvalidHandle? }
function ReleaseInvalid(AHeap: THeap; AHandle: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.Release(AHandle);
  except
    on E: EInvalidHandle do
      Result := True;
  end;
end;

{ Чи кидає читання звільненого/неіснуючого handle саме EInvalidHandle? }
function ReadInvalid(AHeap: THeap; AHandle: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.ReadBytes(AHandle, 1);
  except
    on E: EInvalidHandle do
      Result := True;
  end;
end;

{ Чи кидає запис у звільнений/неіснуючий handle саме EInvalidHandle? }
function WriteInvalid(AHeap: THeap; AHandle: Integer): Boolean;
var
  b: array[0..0] of Byte;
begin
  b[0] := 1;
  Result := False;
  try
    AHeap.WriteBytes(AHandle, b);
  except
    on E: EInvalidHandle do
      Result := True;
  end;
end;

{ Чи кидає запис за межі блоку EHeapError? }
function WriteOutOfRange(AHeap: THeap; AHandle: Integer;
  const Data: array of Byte): Boolean;
begin
  Result := False;
  try
    AHeap.WriteBytes(AHandle, Data);
  except
    on E: EHeapError do
      Result := True;
  end;
end;

{ Чи кидає читання за межі блоку EHeapError? }
function ReadOutOfRange(AHeap: THeap; AHandle, ACount: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.ReadBytes(AHandle, ACount);
  except
    on E: EHeapError do
      Result := True;
  end;
end;

{ ---------------------------------------------------------------------------
  Тести
  --------------------------------------------------------------------------- }

{ 1. alloc + write + read повертає ті самі байти. }
procedure Test01AllocWriteRead;
var
  h: THeap;
  p, i: Integer;
  payload: array[0..15] of Byte;
  got: TBytes;
begin
  h := THeap.Create(64);
  try
    p := h.Alloc(16);
    for i := 0 to 15 do
      payload[i] := i;
    h.WriteBytes(p, payload);
    got := h.ReadBytes(p, 16);
    Require(Length(got) = 16, 'довжина прочитаного має бути 16');
    for i := 0 to 15 do
      Require(got[i] = payload[i], 'байт ' + IntToStr(i) + ' не збігається');
    got := h.ReadBytes(p, 4);
    Require(Length(got) = 4, 'часткове читання дало ' + IntToStr(Length(got)));
    Require((got[0] = 0) and (got[1] = 1) and (got[2] = 2) and (got[3] = 3),
      'часткове читання повернуло не ті байти');
    Require(h.OffsetOf(p) = 0, 'перший блок має бути на offset 0');
    Require(h.UsedBytes = 16, 'зайнято має бути 16 байтів');
    Require(h.FreeBytes = 48, 'вільно має бути 48 байтів');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 2. Два блоки незалежні: запис в один не зачіпає другий. }
procedure Test02TwoBlocksIndependent;
var
  h: THeap;
  a, b: Integer;
  aa, bb: array[0..7] of Byte;
  zz2: array[0..1] of Byte;
  got: TBytes;
  i: Integer;
begin
  h := THeap.Create(64);
  try
    a := h.Alloc(8);
    b := h.Alloc(8);
    Require(a <> b, 'два блоки мають мати різні handle');
    for i := 0 to 7 do
    begin
      aa[i] := Ord('A');
      bb[i] := Ord('B');
    end;
    zz2[0] := Ord('z');
    zz2[1] := Ord('z');
    h.WriteBytes(a, aa);
    h.WriteBytes(b, bb);

    got := h.ReadBytes(a, 8);
    for i := 0 to 7 do
      Require(got[i] = Ord('A'), 'блок a зіпсовано на байті ' + IntToStr(i));
    got := h.ReadBytes(b, 8);
    for i := 0 to 7 do
      Require(got[i] = Ord('B'), 'блок b зіпсовано на байті ' + IntToStr(i));

    { перезапис початку першого блоку не псує другий }
    h.WriteBytes(a, zz2);
    got := h.ReadBytes(a, 2);
    Require((got[0] = Ord('z')) and (got[1] = Ord('z')), 'перезапис a не вдався');
    got := h.ReadBytes(b, 8);
    for i := 0 to 7 do
      Require(got[i] = Ord('B'), 'блок b зіпсовано перезаписом a');

    Require(h.OffsetOf(b) >= h.OffsetOf(a) + 8, 'блоки перекриваються');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 3. Handle лишається валідним ПІСЛЯ compact: адреса змінилась, дані цілі. }
procedure Test03HandleSurvivesCompact;
var
  h: THeap;
  a, b, oldOff, newOff: Integer;
  src: array[0..7] of Byte;
  got: TBytes;
  moves: TMoves;
  i: Integer;
  found: Boolean;
begin
  h := THeap.Create(32);
  try
    a := h.Alloc(8);
    b := h.Alloc(8);
    for i := 0 to 7 do
      src[i] := 16 + i;
    h.WriteBytes(a, src);
    for i := 0 to 7 do
      src[i] := 200 + i;
    h.WriteBytes(b, src);

    oldOff := h.OffsetOf(b);
    Require(oldOff = 8, 'блок b мав бути на 8');

    h.Release(a);            { дірка на початку купи }
    moves := h.Compact;

    newOff := h.OffsetOf(b);
    Require(newOff = 0, 'блок b мав зсунутись на 0, а він на ' + IntToStr(newOff));
    Require(newOff <> oldOff, 'адреса блоку мала змінитись');

    found := False;
    for i := 0 to High(moves) do
      if (moves[i].Handle = b) and (moves[i].FromOff = oldOff) and
         (moves[i].ToOff = newOff) then
        found := True;
    Require(found, 'у списку переміщень немає запису для b');

    { handle той самий, дані ті самі }
    got := h.ReadBytes(b, 8);
    for i := 0 to 7 do
      Require(got[i] = 200 + i, 'дані блоку b зіпсовано на байті ' + IntToStr(i));
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 4. compact оновлює master pointer для ВСІХ зсунутих блоків, не лише першого. }
procedure Test04CompactUpdatesAllMasterPointers;
var
  h: THeap;
  a, b, c, d: Integer;
  one: array[0..3] of Byte;
  moves: TMoves;
  i: Integer;
  movedB, movedD, extra: Boolean;
  got: TBytes;
begin
  h := THeap.Create(32);
  try
    a := h.Alloc(4);   { 0..4 }
    b := h.Alloc(4);   { 4..8 }
    c := h.Alloc(4);   { 8..12 }
    d := h.Alloc(4);   { 12..16 }
    for i := 0 to 3 do
      one[i] := $10;
    h.WriteBytes(a, one);
    for i := 0 to 3 do
      one[i] := $11;
    h.WriteBytes(b, one);
    for i := 0 to 3 do
      one[i] := $12;
    h.WriteBytes(c, one);
    for i := 0 to 3 do
      one[i] := $13;
    h.WriteBytes(d, one);

    h.Release(a);      { дірка 0..4 }
    h.Release(c);      { дірка 8..12 }
    moves := h.Compact;

    { зсунулись саме b (4 -> 0) і d (12 -> 4), тобто два блоки, не один }
    movedB := False;
    movedD := False;
    extra := False;
    for i := 0 to High(moves) do
    begin
      if (moves[i].Handle = b) and (moves[i].FromOff = 4) and (moves[i].ToOff = 0) then
        movedB := True
      else if (moves[i].Handle = d) and (moves[i].FromOff = 12) and (moves[i].ToOff = 4) then
        movedD := True
      else
        extra := True;
    end;
    Require(movedB, 'немає переміщення b 4 -> 0');
    Require(movedD, 'немає переміщення d 12 -> 4');
    Require(not extra, 'у списку переміщень є несподівані записи');

    { master pointers усіх живих handle вказують на нові місця }
    Require(h.OffsetOf(b) = 0, 'master pointer b = ' + IntToStr(h.OffsetOf(b)) + ', мало бути 0');
    Require(h.OffsetOf(d) = 4, 'master pointer d = ' + IntToStr(h.OffsetOf(d)) + ', мало бути 4');

    { і дані поїхали разом з блоками }
    got := h.ReadBytes(b, 4);
    for i := 0 to 3 do
      Require(got[i] = $11, 'дані b зіпсовано на байті ' + IntToStr(i));
    got := h.ReadBytes(d, 4);
    for i := 0 to 3 do
      Require(got[i] = $13, 'дані d зіпсовано на байті ' + IntToStr(i));

    Require(h.LargestHole = 24, 'найбільша дірка має бути 24, є ' + IntToStr(h.LargestHole));
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 5. Фрагментація: 4 блоки по 8 у купі 32; звільнити 2-й і 4-й ->
     alloc(16) не влазить; після compact влазить. }
procedure Test05FragmentationCompactionEnablesAlloc;
var
  h: THeap;
  blocks: array[0..3] of Integer;
  i: Integer;
  moves: TMoves;
  big: Integer;
begin
  h := THeap.Create(32);
  try
    for i := 0 to 3 do
      blocks[i] := h.Alloc(8);
    for i := 0 to 3 do
      Require(h.OffsetOf(blocks[i]) = i * 8,
        'блок ' + IntToStr(i) + ' не на ' + IntToStr(i * 8));

    h.Release(blocks[1]);    { 8..16 }
    h.Release(blocks[3]);    { 24..32 }
    h.CheckInvariants;

    { вільно 16 байтів, але єдиним шматком лише 8 — 16 не влазить }
    Require(h.FreeBytes = 16, 'вільно має бути 16 байтів');
    Require(h.LargestHole = 8, 'найбільша дірка має бути 8, є ' + IntToStr(h.LargestHole));
    Require(h.LargestHole < 16, 'дірка 16 не мала б існувати до compact');

    moves := h.Compact;
    Require(Length(moves) = 1, 'мав зсунутись рівно один блок, зсунулось ' + IntToStr(Length(moves)));
    Require(h.LargestHole = 16, 'після compact найбільша дірка має бути 16');

    big := h.Alloc(16);      { тепер влазить }
    Require(h.OffsetOf(big) = 16, 'великий блок мав стати на 16');
    Require(h.FreeBytes = 0, 'вільної пам''яті не мало лишитись');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 5b. alloc сам викликає compact, якщо дірки немає. }
procedure Test05bAllocAutoCompacts;
var
  h: THeap;
  blocks: array[0..3] of Integer;
  big, i: Integer;
  got: TBytes;
begin
  h := THeap.Create(32);
  try
    for i := 0 to 3 do
      blocks[i] := h.Alloc(8);
    h.Release(blocks[1]);
    h.Release(blocks[3]);
    Require(h.LargestHole = 8, 'до alloc найбільша дірка має бути 8');

    big := h.Alloc(16);      { має пройти завдяки автоматичному compact }
    got := h.ReadBytes(big, 16);
    for i := 0 to 15 do
      Require(got[i] = 0, 'свіжий блок має бути нульовим');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 6. Переповнення -> виняток (аналог MemoryError); купа не зіпсована. }
procedure Test06OverflowRaises;
var
  h: THeap;
  p, i: Integer;
  src: array[0..23] of Byte;
  got: TBytes;
begin
  h := THeap.Create(32);
  try
    p := h.Alloc(24);
    for i := 0 to 23 do
      src[i] := Ord('x');
    h.WriteBytes(p, src);
    Require(h.LargestHole = 8, 'найбільша дірка має бути 8');

    Require(AllocOverflows(h, 16), 'alloc(16) мав кинути EHeapOverflow');
    Require(AllocOverflows(h, 33), 'alloc(33) у купі на 32 мав кинути EHeapOverflow');

    { купа після невдач не зіпсована }
    got := h.ReadBytes(p, 24);
    for i := 0 to 23 do
      Require(got[i] = Ord('x'), 'дані зіпсовано невдалим alloc на байті ' + IntToStr(i));
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 7. Дані блоків не псуються після кількох compact поспіль. }
procedure Test07DataSurvivesRepeatedCompacts;
var
  h: THeap;
  handles: array[0..7] of Integer;
  i, r, p: Integer;
  one: array[0..3] of Byte;
  got: TBytes;
  q: array[0..31] of Byte;
  v: Integer;
begin
  h := THeap.Create(64);
  try
    for i := 0 to 7 do
    begin
      handles[i] := h.Alloc(4);
      for v := 0 to 3 do
        one[v] := $A0 + i;
      h.WriteBytes(handles[i], one);
    end;
    { звільняємо кожен другий -> багато дрібних дірок }
    for i := 0 to 3 do
      h.Release(handles[i * 2]);
    h.CheckInvariants;

    for r := 1 to 3 do
    begin
      h.Compact;
      h.CheckInvariants;
      for i := 0 to 3 do
      begin
        got := h.ReadBytes(handles[i * 2 + 1], 4);
        for v := 0 to 3 do
          Require(got[v] = $A0 + (i * 2 + 1),
            'дані блоку ' + IntToStr(i * 2 + 1) + ' зіпсовано на compact #' + IntToStr(r));
      end;
      Require(h.UsedBytes = 16, 'зайнято має бути 16 байтів');
      Require(h.LargestHole = 48, 'найбільша дірка має бути 48');
      for i := 0 to 3 do
        Require(h.OffsetOf(handles[i * 2 + 1]) = i * 4,
          'блок ' + IntToStr(i * 2 + 1) + ' не на ' + IntToStr(i * 4));
    end;

    { після кількох compact купа все ще працює }
    p := h.Alloc(32);
    for v := 0 to 31 do
      q[v] := Ord('Q');
    h.WriteBytes(p, q);
    got := h.ReadBytes(p, 32);
    for v := 0 to 31 do
      Require(got[v] = Ord('Q'), 'новий блок зіпсовано на байті ' + IntToStr(v));
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 8. release неіснуючого handle -> помилка. }
procedure Test08ReleaseUnknownHandleRaises;
var
  h: THeap;
  p: Integer;
begin
  h := THeap.Create(32);
  try
    Require(ReleaseInvalid(h, 0), 'release(0) мав кинути EInvalidHandle');
    Require(ReleaseInvalid(h, 1), 'release(1) без жодного блоку мав кинути EInvalidHandle');
    Require(ReleaseInvalid(h, 999), 'release(999) мав кинути EInvalidHandle');

    { після звільнення handle стає недійсним: повторний release — помилка }
    p := h.Alloc(8);
    h.Release(p);
    Require(ReleaseInvalid(h, p), 'повторний release того самого handle мав кинути EInvalidHandle');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 9. Після release handle мертвий: read і write дають помилку. }
procedure Test09ReadWriteAfterReleaseFails;
var
  h: THeap;
  p: Integer;
begin
  h := THeap.Create(32);
  try
    p := h.Alloc(8);
    h.Release(p);
    Require(ReadInvalid(h, p), 'read звільненого handle мав кинути EInvalidHandle');
    Require(WriteInvalid(h, p), 'write у звільнений handle мав кинути EInvalidHandle');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 10. write/read за межі блоку -> помилка (без мовчазного обрізання). }
procedure Test10WriteReadBoundsChecked;
var
  h: THeap;
  p: Integer;
  tooBig: array[0..4] of Byte;
  exact: array[0..3] of Byte;
  got: TBytes;
  i: Integer;
begin
  h := THeap.Create(32);
  try
    p := h.Alloc(4);
    for i := 0 to 4 do
      tooBig[i] := Ord('1') + i;
    Require(WriteOutOfRange(h, p, tooBig), 'write 5 байтів у блок на 4 мав кинути EHeapError');
    Require(ReadOutOfRange(h, p, 5), 'read 5 байтів з блоку на 4 мав кинути EHeapError');
    Require(ReadOutOfRange(h, p, -1), 'read -1 байтів мав кинути EHeapError');

    { рівно в межах — можна }
    for i := 0 to 3 do
      exact[i] := Ord('1') + i;
    h.WriteBytes(p, exact);
    got := h.ReadBytes(p, 4);
    for i := 0 to 3 do
      Require(got[i] = exact[i], 'запис/читання в межах блоку зіпсовано');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 11. Сусідні дірки зливаються; звільнений handle перевикористовується. }
procedure Test11FreeBlocksCoalesceAndHandlesReuse;
var
  h: THeap;
  a, b, c, d, masterLenBefore: Integer;
  got: TBytes;
  i: Integer;
begin
  h := THeap.Create(32);
  try
    a := h.Alloc(8);
    b := h.Alloc(8);
    c := h.Alloc(8);
    h.Release(a);
    h.Release(b);            { a і b сусідні -> одна дірка 16 }
    h.CheckInvariants;
    Require(h.LargestHole = 16, 'сусідні дірки не злились, найбільша ' +
      IntToStr(h.LargestHole));
    { вільно 24 байти: дірка 0..16 плюс хвіст купи 24..32 (за c) }
    Require(h.FreeBytes = 24, 'вільно має бути 24 байти, є ' + IntToStr(h.FreeBytes));
    Require(h.UsedBytes = 8, 'зайнято має бути 8 байтів (блок c)');

    masterLenBefore := h.HandleCount;   { скільки індексів у таблиці master pointers }
    d := h.Alloc(16);            { має взяти дірку без compact }
    Require(h.OffsetOf(d) = 0, 'новий блок мав стати на 0');
    { handle перевикористано зі стека вільних (LIFO: останній звільнений —
      b — видається першим) }
    Require((d = a) or (d = b), 'handle мав бути перевикористаний, отримали ' + IntToStr(d));
    Require(d = b, 'очікували LIFO-перевикористання handle ' + IntToStr(b) +
      ', отримали ' + IntToStr(d));
    Require(h.HandleCount = masterLenBefore,
      'таблиця master pointers не мала вирости');

    got := h.ReadBytes(c, 8);
    for i := 0 to 7 do
      Require(got[i] = 0, 'блок c зіпсовано виділенням d');
    h.CheckInvariants;
  finally
    h.Free;
  end;
end;

{ 12. Після звільнення всіх блоків купа — одна дірка на весь розмір. }
procedure Test12EmptyHeapAfterReleaseAll;
var
  h: THeap;
  ps: array[0..3] of Integer;
  i: Integer;
  moves: TMoves;
begin
  h := THeap.Create(32);
  try
    for i := 0 to 3 do
      ps[i] := h.Alloc(8);
    for i := 0 to 3 do
      h.Release(ps[i]);
    h.CheckInvariants;
    Require(h.FreeBytes = 32, 'вільно має бути 32 байти');
    Require(h.UsedBytes = 0, 'зайнято має бути 0 байтів');
    Require(h.LargestHole = 32, 'уся купа мала стати однією діркою');
    moves := h.Compact;
    Require(Length(moves) = 0, 'compact порожньої купи не має нічого зсувати');
  finally
    h.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Головна програма
  --------------------------------------------------------------------------- }

begin
  GPassed := 0;
  GFailed := 0;

  WriteLn('heap_test: тести купи з переміщуваними блоками (Handle)');
  WriteLn('------------------------------------------------------------');

  RunTest('test_01_alloc_write_read', @Test01AllocWriteRead);
  RunTest('test_02_two_blocks_independent', @Test02TwoBlocksIndependent);
  RunTest('test_03_handle_survives_compact', @Test03HandleSurvivesCompact);
  RunTest('test_04_compact_updates_all_master_pointers', @Test04CompactUpdatesAllMasterPointers);
  RunTest('test_05_fragmentation_compaction_enables_alloc', @Test05FragmentationCompactionEnablesAlloc);
  RunTest('test_05b_alloc_auto_compacts', @Test05bAllocAutoCompacts);
  RunTest('test_06_overflow_raises', @Test06OverflowRaises);
  RunTest('test_07_data_survives_repeated_compacts', @Test07DataSurvivesRepeatedCompacts);
  RunTest('test_08_release_unknown_handle_raises', @Test08ReleaseUnknownHandleRaises);
  RunTest('test_09_read_write_after_release_fails', @Test09ReadWriteAfterReleaseFails);
  RunTest('test_10_write_read_bounds_checked', @Test10WriteReadBoundsChecked);
  RunTest('test_11_free_blocks_coalesce_and_handles_reuse', @Test11FreeBlocksCoalesceAndHandlesReuse);
  RunTest('test_12_empty_heap_after_release_all', @Test12EmptyHeapAfterReleaseAll);

  WriteLn('------------------------------------------------------------');
  if GFailed > 0 then
  begin
    WriteLn(Format('%d passed, %d FAILED', [GPassed, GFailed]));
    Halt(1);
  end;
  WriteLn(Format('%d tests passed', [GPassed]));
end.
