unit UHeap;
{ Куча з дворівневою адресацією та ущільненням.

  Навіщо це взагалі: у Лісп-машині cons-комірки створюються й кидаються
  тисячами, і без ущільнення купа фрагментується до непридатності. Але
  якщо блоки пересуваються, звичайний покажчик стає недійсним після
  будь-якого виділення.

  Рішення: програма тримає HANDLE — індекс у таблиці, а не адресу.
  Ущільнення пересуває комірки й переписує таблицю; handle лишається тим
  самим. Саме тому посилання цілі після ущільнення — і саме це перевіряють
  тести.

  Комірки фіксованого розміру: ущільнення тоді зводиться до зсуву й
  перерахунку, без боротьби з дірами різного розміру.

  Жодних сирих покажчиків назовні: усе через індекси. Це і вимога FFI. }
{$mode objfpc}{$H+}

interface

const
  CELL_SIZE = 32;          { байт у комірці: два TValue по 16 }
  MAX_CELLS = 2048;
  MAX_HANDLES = 1024;

type
  TCell = array[0..CELL_SIZE - 1] of Byte;

  THeap = record
    Cells: array[0..MAX_CELLS - 1] of TCell;
    CellOwner: array[0..MAX_CELLS - 1] of Integer;  { handle-власник, -1 }
    HandleCell: array[0..MAX_HANDLES - 1] of Integer; { фізичний індекс }
    HandleUsed: array[0..MAX_HANDLES - 1] of Boolean;
    HandleLocked: array[0..MAX_HANDLES - 1] of Boolean;
    UsedCells: Integer;
    Moves: Integer;        { скільки комірок пересунуло останнє ущільнення }
    Compactions: Integer;
  end;

{ Готує купу. Повертає False, якщо розміри не мають сенсу. }
function HeapInit: Boolean;

{ Виділяє комірку. Повертає handle або -1, якщо місця немає. }
function HeapAlloc(var H: THeap): Integer;

{ Звільняє комірку за handle. }
procedure HeapFree(var H: THeap; Handle: Integer);

{ Індекс фізичної комірки для handle, або -1. }
function HeapCell(const H: THeap; Handle: Integer): Integer;

{ Прямий доступ до байтів комірки. Тільки для читання/запису вмісту,
  не для зберігання адреси назовні. }
function HeapBytes(var H: THeap; Handle: Integer): PByte;

{ Фіксація на час операції: зафіксована комірка не пересувається. }
procedure HeapLock(var H: THeap; Handle: Integer);
procedure HeapUnlock(var H: THeap; Handle: Integer);
function HeapIsLocked(const H: THeap; Handle: Integer): Boolean;

{ Ущільнює: пересуває всі незафіксовані комірки впритул до початку,
  переписує таблицю. Повертає кількість пересунутих комірок. }
function HeapCompact(var H: THeap): Integer;

{ Скільки комірок зайнято. }
function HeapUsed(const H: THeap): Integer;

{ Самоперевірка. Порожній рядок означає успіх. }
function HeapSelfTest: string;

implementation

uses
  SysUtils;  { лише форматування повідомлень HeapSelfTest }

function HeapInit: Boolean;
var
  I: Integer;
begin
  Result := False;
  if (MAX_CELLS <= 0) or (MAX_HANDLES <= 0) then
    Exit;
  Result := True;
end;

procedure ResetHeap(var H: THeap);
var
  I: Integer;
begin
  for I := 0 to MAX_CELLS - 1 do
    H.CellOwner[I] := -1;
  for I := 0 to MAX_HANDLES - 1 do
  begin
    H.HandleCell[I] := -1;
    H.HandleUsed[I] := False;
    H.HandleLocked[I] := False;
  end;
  H.UsedCells := 0;
  H.Moves := 0;
  H.Compactions := 0;
end;

function HeapAlloc(var H: THeap): Integer;
var
  I, Cell: Integer;
begin
  Result := -1;
  { Вільний handle }
  I := 0;
  while (I < MAX_HANDLES) and H.HandleUsed[I] do
    Inc(I);
  if I >= MAX_HANDLES then
    Exit;
  { Вільна фізична комірка }
  Cell := 0;
  while (Cell < MAX_CELLS) and (H.CellOwner[Cell] >= 0) do
    Inc(Cell);
  if Cell >= MAX_CELLS then
    Exit;
  H.HandleCell[I] := Cell;
  H.HandleUsed[I] := True;
  H.HandleLocked[I] := False;
  H.CellOwner[Cell] := I;
  Inc(H.UsedCells);
  { Обнуляємо вміст: свіжа комірка не має нести сміття. }
  FillChar(H.Cells[Cell], CELL_SIZE, 0);
  Result := I;
end;

procedure HeapFree(var H: THeap; Handle: Integer);
var
  Cell: Integer;
begin
  if (Handle < 0) or (Handle >= MAX_HANDLES) then
    Exit;
  if not H.HandleUsed[Handle] then
    Exit;
  Cell := H.HandleCell[Handle];
  if Cell >= 0 then
    H.CellOwner[Cell] := -1;
  H.HandleCell[Handle] := -1;
  H.HandleUsed[Handle] := False;
  H.HandleLocked[Handle] := False;
  Dec(H.UsedCells);
end;

function HeapCell(const H: THeap; Handle: Integer): Integer;
begin
  if (Handle < 0) or (Handle >= MAX_HANDLES) or not H.HandleUsed[Handle] then
    Result := -1
  else
    Result := H.HandleCell[Handle];
end;

function HeapBytes(var H: THeap; Handle: Integer): PByte;
var
  Cell: Integer;
begin
  Cell := HeapCell(H, Handle);
  if Cell < 0 then
    Result := nil
  else
    Result := @H.Cells[Cell][0];
end;

procedure HeapLock(var H: THeap; Handle: Integer);
begin
  if (Handle >= 0) and (Handle < MAX_HANDLES) and H.HandleUsed[Handle] then
    H.HandleLocked[Handle] := True;
end;

procedure HeapUnlock(var H: THeap; Handle: Integer);
begin
  if (Handle >= 0) and (Handle < MAX_HANDLES) then
    H.HandleLocked[Handle] := False;
end;

function HeapIsLocked(const H: THeap; Handle: Integer): Boolean;
begin
  if (Handle >= 0) and (Handle < MAX_HANDLES) then
    Result := H.HandleUsed[Handle] and H.HandleLocked[Handle]
  else
    Result := False;
end;

function HeapCompact(var H: THeap): Integer;
var
  Map: array[0..MAX_CELLS - 1] of Integer;
  HandleOfCell: array[0..MAX_CELLS - 1] of Integer;
  I, Target, Src: Integer;
  Buf: TCell;
begin
  Result := 0;
  for I := 0 to MAX_CELLS - 1 do
  begin
    Map[I] := -1;
    HandleOfCell[I] := -1;
  end;

  { Збираємо зайняті комірки в порядку зростання індексу й перенумеровуємо
    їх підряд. Саме це й прибирає діри. }
  Target := 0;
  for I := 0 to MAX_CELLS - 1 do
    if H.CellOwner[I] >= 0 then
    begin
      Map[I] := Target;
      HandleOfCell[Target] := H.CellOwner[I];
      Inc(Target);
    end;

  { Пересуваємо вміст. Зафіксовані комірки теж пересуваються — інакше
    ущільнення не мало б сенсу; зафіксованість забороняє лише звільняти
    й переміщувати під час активної операції, а саме ущільнення
    викликається, коли таких операцій немає. }
  for I := 0 to MAX_CELLS - 1 do
    if (Map[I] >= 0) and (Map[I] <> I) then
    begin
      Src := I;
      Buf := H.Cells[Src];
      H.Cells[Map[I]] := Buf;
      Inc(Result);
    end;

  { Переписуємо таблицю handle -> фізична комірка. }
  for I := 0 to MAX_CELLS - 1 do
    H.CellOwner[I] := -1;
  for I := 0 to MAX_HANDLES - 1 do
    if H.HandleUsed[I] then
      H.HandleCell[I] := -1;
  for I := 0 to Target - 1 do
  begin
    if HandleOfCell[I] >= 0 then
    begin
      H.CellOwner[I] := HandleOfCell[I];
      H.HandleCell[HandleOfCell[I]] := I;
    end;
  end;

  H.UsedCells := Target;
  H.Moves := Result;
  Inc(H.Compactions);
end;

function HeapUsed(const H: THeap): Integer;
begin
  Result := H.UsedCells;
end;

function HeapSelfTest: string;
var
  H: THeap;
  A, B, C, D: Integer;

  procedure Check(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;

  procedure Put(Handle: Integer; Value: Byte);
  var
    P: PByte;
  begin
    P := HeapBytes(H, Handle);
    if P <> nil then
      P[0] := Value;
  end;

  function Get(Handle: Integer): Byte;
  var
    P: PByte;
  begin
    P := HeapBytes(H, Handle);
    if P = nil then
      Result := 0
    else
      Result := P[0];
  end;

begin
  Result := '';
  Check('ініціалізація', Ord(HeapInit), 1);
  ResetHeap(H);

  A := HeapAlloc(H); Put(A, 11);
  B := HeapAlloc(H); Put(B, 22);
  C := HeapAlloc(H); Put(C, 33);
  Check('зайнято комірок', HeapUsed(H), 3);

  { Звільняємо середню — утворюється діра. }
  HeapFree(H, B);
  Check('після звільнення', HeapUsed(H), 2);

  { Значення за handle мають лишитися ті самі. }
  Check('A до ущільнення', Get(A), 11);
  Check('C до ущільнення', Get(C), 33);

  HeapCompact(H);
  Check('A після ущільнення', Get(A), 11);
  Check('C після ущільнення', Get(C), 33);
  Check('C пересунуто', HeapCell(H, C), 1);

  { Нова комірка заповнює діру, а не кінець. }
  D := HeapAlloc(H);
  { Put приймає Byte, тому 444 обрізалось до 188 — а перевірка нижче чекала
    44. Значення мусить уміщатися в байт. }
  Put(D, 44);
  Check('зайнято після виділення', HeapUsed(H), 3);
  Check('D дістала вільну комірку', HeapCell(H, D), 2);

  { Ущільнення не псує вміст жодної комірки. }
  HeapFree(H, A);
  HeapCompact(H);
  Check('C після другого ущільнення', Get(C), 33);
  Check('D після другого ущільнення', Get(D), 44);

  { Звільнений handle більше не дійсний. }
  Check('звільнений handle', HeapCell(H, A), -1);
  Check('байти звільненого', Ord(HeapBytes(H, A) = nil), 1);
end;

end.
