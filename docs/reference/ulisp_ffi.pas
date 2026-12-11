unit ulisp_ffi;
{$mode objfpc}{$H+}

{
  КОМПІЛЯЦІЯ: NOT_VERIFIED
  ------------------------------------------------------------------------
  Free Pascal (fpc) у середовищі, де писався цей файл, ВІДСУТНІЙ, тому
  ulisp_ffi.pas НЕ компілювався і НЕ запускався. Синтаксис, типи й
  відповідність сигнатурам п'яти модулів виписано вручну; семантику
  перевірено незалежною моделлю ulisp_ffi_ref.py (python3 -> 45 tests
  passed). Перед використанням:
      fpc -Mobjfpc -Sh ulisp_ffi.pas ulisp_ffi_test.pas
      ./ulisp_ffi_test

  ПРИЗНАЧЕННЯ
  -----------
  FFI-шар мови SENS над п'ятьма наявними модулями GUI та Лісп-ядра:
  uwindows (вікна), uregion (області), uframebuffer (кадр),
  umenubar (меню), uheap (купа). Перелік 27 входів — з FFI-SPEC-27.md.

  НАСКРІЗНІ ПРАВИЛА (правила репозиторію)
  ----------------------------------------
  1. Через межу FFI ходять ТІЛЬКИ цілі числа (LongInt). Жодного
     покажчика, жодної адреси купи, жодного запису за значенням.
     Вікно, регіон, ресурс меню, буфер і блок купи адресуються цілими id.
  2. Повернення: 0 — успіх, від'ємне — код помилки. Творці
     (sens_window_create, sens_region_new, sens_region_rect,
     sens_region_union/intersect/diff, sens_window_visible_region,
     sens_menu_new, sens_heap_alloc, sens_buf_new) повертають сам
     ідентифікатор. Запити sens_region_area, sens_fb_get_pixel,
     sens_menu_focus, sens_heap_compact повертають ДАНІ, а не код стану;
     код помилки в них теж від'ємний, тому розрізняється завжди.
  3. Межі таблиць перевіряються ПЕРЕД доступом до масиву: вихід за межі
     дає ERR_BAD_RANGE, а не падіння.
  4. Єдиний виняток із правила 1 — параметр Title у sens_menu_add_item:
     його вимагає сама специфікація (§Меню, вхід 20). Це керований
     Ansistring, а не сирий покажчик; якщо потрібна суворо цілочислова
     межа, Title слід замінити на id рядка в таблиці рядків.

  ГЛОБАЛЬНИЙ СТАН (один екземпляр на процес)
  ------------------------------------------
    * G_Menedzher      — ОДИН менеджер вікон (TMenedzherVikon з uwindows);
    * G_FB             — ОДИН кадровий буфер (TFramebuffer);
    * G_Heap           — ОДНА купа (THeap);
    * G_Rehiony        — таблиця регіонів, MAX_REHIONS записів TRehion;
    * G_Bufs           — таблиця буферів, MAX_BUFIV записів TBytes;
    * G_Menus          — таблиця ресурсів меню (усередині — PMenuResource);
    * G_MenuState      — стан рядка меню (TMenuBarState).
  Регіони, буфери й ресурси меню специфікацією не звільняються (входу
  «free» серед 27 немає), тому записи таблиць виділяються один раз і
  живуть до кінця роботи; вичерпання таблиці дає ERR_NO_MEMORY.

  КОНВЕРСІЯ TRehion -> TRegion (вхід 13)
  ---------------------------------------
  uregion.TRehion (динамічний масив смуг Y1..Y2-1 зі списком інтервалів)
  і uframebuffer.TRegion (статичні масиви TBandArray/TSpanArray) — РІЗНІ
  типи, вони несумісні, і пряме приведення не скомпілюється. Тому
  sens_fb_set_clip будує TRegion покроково: обхід рядків через
  RehionRamka + RehionRiadok (публічні функції uregion), кожен інтервал —
  через RegionAddSpan. Переповнення MAX_BANDS/MAX_SPANS дає ERR_NO_MEMORY.

  НАСЛІДОК ЦІЄЇ РОЗБІЖНОСТІ (обмеження, не баг FFI)
  --------------------------------------------------
  TRegion утримує не більше MAX_BANDS = 64 смуг, а смуга в ньому — один
  рядок. Отже регіон відсікання не може мати більше 64 різних рядків, і
  sens_fb_set_clip на вищому регіоні поверне ERR_NO_MEMORY, хоч uregion
  такий регіон представляє без проблем. Для екрана вище 64 рядків це
  означає, що відсікання «весь екран» треба ставити не через
  sens_fb_set_clip, а лишати кадр без відсікання (clipWhole).

  ЛІЦЕНЗІЙНА ПРИМІТКА
  ------------------
  Жодного рядка з оригінального коду Apple (QuickDraw, MacPaint,
  Inside Macintosh) тут немає: це власна реалізація за описом структури
  в FFI-SPEC-27.md і в шапках п'яти модулів.
}

interface

uses
  SysUtils, uheap, uregion, uframebuffer, uwindows, umenubar;

const
  { Коди помилок. }
  ERR_NOT_FOUND     = -1;   { такого id немає }
  ERR_BAD_RANGE     = -2;   { індекс/координата/довжина поза межами }
  ERR_DEAD_HANDLE   = -3;   { handle звільнено або ніколи не видавався }
  ERR_NO_MEMORY     = -4;   { таблиця FFI або купа вичерпана }
  ERR_BUFFER_LOCKED = -5;   { буфер зайнятий передачею байтів }
  ERR_NOT_INIT      = -6;   { кадр або купу не ініціалізовано }

  { Напрямок sens_heap_transfer. }
  DIR_TO_HEAP   = 0;        { байти буфера -> блок купи }
  DIR_FROM_HEAP = 1;        { байти блоку купи -> буфер }

  { Місткість таблиць FFI. }
  MAX_REHIONS        = 64;
  MAX_BUFIV          = 32;
  MAX_MENUIV         = 16;
  MAX_MENU_V_RESURSI = 16;

  { Стеля для LongInt (площа регіону рахується в Int64). }
  MAX_LONGINT = 2147483647;

{ ── Вікна — 4 ─────────────────────────────────────────────────────────── }

{ Створити вікно на верху стосу. Повертає id вікна (> 0) або код помилки.
  Прямокутник мусить мати площу: X2 > X1 і Y2 > Y1, інакше ERR_BAD_RANGE. }
function sens_window_create(X1, Y1, X2, Y2: LongInt): LongInt;

{ Пересунути вікно; ZOrder не змінюється. 0 або код помилки. }
function sens_window_move(Id, X1, Y1, X2, Y2: LongInt): LongInt;

{ Підняти вікно на верх стосу. 0 або код помилки. }
function sens_window_raise(Id: LongInt): LongInt;

{ Прибрати вікно. 0 або код помилки. }
function sens_window_destroy(Id: LongInt): LongInt;

{ ── Регіони — 7 ───────────────────────────────────────────────────────── }

{ Порожній регіон. Повертає id регіону (>= 0) або ERR_NO_MEMORY. }
function sens_region_new: LongInt;

{ Прямокутний регіон. Повертає id або код помилки.
  X2 < X1 або Y2 < Y1 — ERR_BAD_RANGE; X2 = X1 — порожній регіон. }
function sens_region_rect(X1, Y1, X2, Y2: LongInt): LongInt;

{ Новий регіон = Dst ∪ Src. Повертає id нового регіону або код помилки. }
function sens_region_union(Dst, Src: LongInt): LongInt;

{ Новий регіон = Dst ∩ Src. Повертає id нового регіону або код помилки. }
function sens_region_intersect(Dst, Src: LongInt): LongInt;

{ Новий регіон = Dst \ Src. Повертає id нового регіону або код помилки. }
function sens_region_diff(Dst, Src: LongInt): LongInt;

{ Площа регіону (порожній — 0, це не помилка) або код помилки. }
function sens_region_area(Id: LongInt): LongInt;

{ Видима область вікна як НОВИЙ регіон. Повертає id або код помилки. }
function sens_window_visible_region(WindowId: LongInt): LongInt;

{ ── Кадр — 7 ──────────────────────────────────────────────────────────── }

{ Створити кадровий буфер W x H. 0 або код помилки. }
function sens_fb_init(W, H: LongInt): LongInt;

{ Встановити регіон відсікання з регіону таблиці. 0 або код помилки. }
function sens_fb_set_clip(RegionId: LongInt): LongInt;

{ Заповнити відрізок [X1, X2) рядка Y. AOn <> 0 — увімкнути.
  X2 < X1 — ERR_BAD_RANGE; координати поза екраном обрізаються. }
function sens_fb_fill_span(X1, X2, Y: LongInt; AOn: LongInt): LongInt;

{ Інвертувати відрізок [X1, X2) рядка Y (XOR з регіоном відсікання). }
function sens_fb_invert_span(X1, X2, Y: LongInt): LongInt;

{ Поставити піксель. Поза екраном або поза регіоном — no-op, 0. }
function sens_fb_put_pixel(X, Y: LongInt; AOn: LongInt): LongInt;

{ Прочитати піксель: 0 або 1; поза екраном — 0 (як гарантує FBGetPixel).
  ERR_NOT_INIT, якщо кадр не створено. }
function sens_fb_get_pixel(X, Y: LongInt): LongInt;

{ Обнулити весь кадр (регіон відсікання не змінюється). }
function sens_fb_clear: LongInt;

{ ── Меню — 4 ──────────────────────────────────────────────────────────── }

{ Створити ресурс меню з заданим ResourceId. Повертає той самий id
  або код помилки (повторний ResourceId — ERR_BAD_RANGE). }
function sens_menu_new(ResourceId: LongInt): LongInt;

{ Додати пункт у кінець меню MenuIdx ресурсу Res. Якщо меню MenuIdx ще
  немає (MenuIdx = поточна кількість), воно створюється з технічним
  заголовком "Menu<N>". Title = '-' додає роздільник. 0 або код помилки. }
function sens_menu_add_item(Res, MenuIdx: LongInt; const Title: string;
  ActionId: LongInt): LongInt;

{ Передати фокус меню: 1 — вказівник на ресурс змінився (перемалювати),
  0 — той самий ресурс; від'ємне — код помилки. }
function sens_menu_focus(Res, WindowId: LongInt): LongInt;

{ Змінити доступність пункту. 0 або код помилки. }
function sens_menu_enable(Res, MenuIdx, ItemIdx: LongInt; AOn: LongInt): LongInt;

{ ── Купа — 5 ──────────────────────────────────────────────────────────── }

{ Створити купу розміром Size байтів. 0 або код помилки. }
function sens_heap_init(Size: LongInt): LongInt;

{ Виділити блок Len байтів. Повертає handle (> 0) або код помилки. }
function sens_heap_alloc(Len: LongInt): LongInt;

{ Звільнити блок. 0, ERR_DEAD_HANDLE для звільненого handle, або інший код. }
function sens_heap_release(Handle: LongInt): LongInt;

{ Стиснути купу. Повертає кількість переміщених блоків або код помилки
  (ERR_BUFFER_LOCKED, якщо триває передача байтів через буфер). }
function sens_heap_compact: LongInt;

{ Передати байти між блоком купи й буфером.
  Napriam = DIR_TO_HEAP   : буфер[0..Count) -> блок[Offset..Offset+Count)
  Napriam = DIR_FROM_HEAP : блок[Offset..Offset+Count) -> буфер[0..Count)
  0 або код помилки (ERR_BAD_RANGE, якщо вихід за межі блоку або буфера). }
function sens_heap_transfer(Handle, Offset, Count, BufId, Napriam: LongInt): LongInt;

{ ── Службові входи (ПОЗА 27; потрібні, бо специфікація згадує
      sens_buf_new у правилах, п. 4, але не включає його в таблицю) ─────── }

{ Створити буфер у пулі на Size байтів. Повертає bufId (>= 0) або помилку. }
function sens_buf_new(Size: LongInt): LongInt;

{ Покласти байт у буфер. 0 або код помилки. }
function sens_buf_put_byte(BufId, Pos, Value: LongInt): LongInt;

{ Прочитати байт із буфера: 0..255 або код помилки. }
function sens_buf_get_byte(BufId, Pos: LongInt): LongInt;

implementation

type
  { Запис таблиці ресурсів меню. Покажчик живе ТІЛЬКИ всередині цього
    unit: через межу FFI ходить лише ResId. }
  TMenuZapys = record
    Used: Boolean;
    ResId: LongInt;
    Res: PMenuResource;
  end;

var
  G_Menedzher: TMenedzherVikon;
  G_NextWindowId: LongInt;

  G_FB: TFramebuffer;
  G_FBReady: Boolean;

  G_Heap: THeap;
  G_HeapReady: Boolean;
  { Довжина блоку за handle. THeap не віддає довжину блоку назовні, а
    sens_heap_transfer мусить перевірити межі ДО звертання. 0 = handle
    невідомий або звільнений (блоків нульової довжини купа не видає). }
  G_BlockLen: array of LongInt;

  G_Rehiony: array[0..MAX_REHIONS - 1] of TRehion;
  G_RehionUsed: array[0..MAX_REHIONS - 1] of Boolean;

  G_Bufs: array[0..MAX_BUFIV - 1] of TBytes;
  G_BufUsed: array[0..MAX_BUFIV - 1] of Boolean;
  { Буфер, який зараз бере участь у передачі байтів; -1 — вільного немає.
    Поки він не -1, sens_heap_compact мусить відмовити, інакше стиснення
    пересуне байти під самою передачею. }
  G_LockedBuf: LongInt;

  G_Menus: array[0..MAX_MENUIV - 1] of TMenuZapys;
  G_MenuState: TMenuBarState;

{ ── службове ──────────────────────────────────────────────────────────── }

{ Скидання всього глобального стану. Викликається з initialization, тому
  програма завжди стартує з чистих таблиць. }
procedure FFIReset;
var
  I: LongInt;
begin
  G_Menedzher := MenedzherNovyi;
  G_NextWindowId := 1;

  G_FBReady := False;

  G_Heap := nil;
  G_HeapReady := False;
  SetLength(G_BlockLen, 0);

  for I := 0 to MAX_REHIONS - 1 do
  begin
    G_RehionUsed[I] := False;
    G_Rehiony[I] := RehionPorozhnii;
  end;

  for I := 0 to MAX_BUFIV - 1 do
  begin
    G_BufUsed[I] := False;
    G_Bufs[I] := nil;
  end;
  G_LockedBuf := -1;

  for I := 0 to MAX_MENUIV - 1 do
  begin
    G_Menus[I].Used := False;
    G_Menus[I].ResId := 0;
    G_Menus[I].Res := nil;
  end;
  G_MenuState := NewMenuBarState;
end;

{ Запам'ятати довжину блоку за handle. }
procedure ZapysatyDovzhynu(Handle, Len: LongInt);
begin
  if Handle < 0 then
    Exit;
  if Handle > High(G_BlockLen) then
    SetLength(G_BlockLen, Handle + 1);   { нові записи нульові }
  G_BlockLen[Handle] := Len;
end;

{ Довжина блоку за handle; 0 означає «невідомий або звільнений». }
function DovzhynaBloku(Handle: LongInt): LongInt;
begin
  if (Handle < 0) or (Handle > High(G_BlockLen)) then
    Exit(0);
  Result := G_BlockLen[Handle];
end;

{ ── таблиця регіонів ──────────────────────────────────────────────────── }

function VilnyiSlotRehionu: LongInt;
var
  I: LongInt;
begin
  for I := 0 to MAX_REHIONS - 1 do
    if not G_RehionUsed[I] then
      Exit(I);
  Result := -1;
end;

{ Дістати регіон за id. 0 — успіх (R заповнено), інакше код помилки.
  Межі перевіряються ДО індексації масиву. }
function VzialtyRehion(Id: LongInt; out R: TRehion): LongInt;
begin
  if (Id < 0) or (Id >= MAX_REHIONS) then
    Exit(ERR_BAD_RANGE);
  if not G_RehionUsed[Id] then
    Exit(ERR_NOT_FOUND);
  R := G_Rehiony[Id];
  Result := 0;
end;

{ Покласти регіон у таблицю, повернути новий id або ERR_NO_MEMORY. }
function ZberegtyRehion(const R: TRehion): LongInt;
var
  Slot: LongInt;
begin
  Slot := VilnyiSlotRehionu;
  if Slot < 0 then
    Exit(ERR_NO_MEMORY);
  G_Rehiony[Slot] := R;
  G_RehionUsed[Slot] := True;
  Result := Slot;
end;

{ ── конверсія TRehion -> TRegion ──────────────────────────────────────── }

{ Побудувати uframebuffer.TRegion із uregion.TRehion.
  Типи різні, тому йдемо рядок за рядком через публічні RehionRamka і
  RehionRiadok, а інтервали додаємо RegionAddSpan. False — не вмістилося
  в MAX_BANDS/MAX_SPANS або рамка абсурдно велика. }
function RehionDoFBRegion(const R: TRehion; out FR: TRegion): Boolean;
var
  B: TRect;
  Riady: TIntervalArray;
  Y, K, VsimRiadkiv: LongInt;
begin
  RegionInit(FR);
  Result := True;

  if RehionPorozhniiE(R) then
    Exit;                        { порожній регіон -> порожній TRegion }

  if not RehionRamka(R, B) then
    Exit;

  VsimRiadkiv := RehionKilkyistRiadkiv(R);
  if VsimRiadkiv <= 0 then
    Exit;

  { У TRegion не більше MAX_BANDS смуг, і кожна смуга — один рядок.
    Якщо рядків більше, конверсія все одно не вміститься: не ганяємо
    цикл на тисячі рядків, а відразу кажемо «не влізло». }
  if (B.Y2 - B.Y1) > MAX_BANDS then
    Exit(False);

  for Y := B.Y1 to B.Y2 - 1 do
  begin
    Riady := RehionRiadok(R, Y);
    for K := 0 to High(Riady) do
      if not RegionAddSpan(FR, Y, Riady[K].X1, Riady[K].X2) then
        Exit(False);
  end;
end;

{ ── вікна ─────────────────────────────────────────────────────────────── }

function sens_window_create(X1, Y1, X2, Y2: LongInt): LongInt;
var
  Id: LongInt;
begin
  if (X2 <= X1) or (Y2 <= Y1) then
    Exit(ERR_BAD_RANGE);
  Id := G_NextWindowId;
  if Id <= 0 then
    Exit(ERR_NO_MEMORY);         { лічильник переповнився }
  Inc(G_NextWindowId);
  if not ViknoDodaty(G_Menedzher, Id, X1, Y1, X2, Y2) then
    Exit(ERR_BAD_RANGE);
  Result := Id;
end;

function sens_window_move(Id, X1, Y1, X2, Y2: LongInt): LongInt;
begin
  if not ViknoMaie(G_Menedzher, Id) then
    Exit(ERR_NOT_FOUND);
  if (X2 <= X1) or (Y2 <= Y1) then
    Exit(ERR_BAD_RANGE);
  if not ViknoPerehnuty(G_Menedzher, Id, X1, Y1, X2, Y2) then
    Exit(ERR_NOT_FOUND);
  Result := 0;
end;

function sens_window_raise(Id: LongInt): LongInt;
begin
  if not ViknoPidniato(G_Menedzher, Id) then
    Exit(ERR_NOT_FOUND);
  Result := 0;
end;

function sens_window_destroy(Id: LongInt): LongInt;
begin
  if not ViknoZniaty(G_Menedzher, Id) then
    Exit(ERR_NOT_FOUND);
  Result := 0;
end;

{ ── регіони ───────────────────────────────────────────────────────────── }

function sens_region_new: LongInt;
begin
  Result := ZberegtyRehion(RehionPorozhnii);
end;

function sens_region_rect(X1, Y1, X2, Y2: LongInt): LongInt;
begin
  if (X2 < X1) or (Y2 < Y1) then
    Exit(ERR_BAD_RANGE);
  Result := ZberegtyRehion(RehionPriamokutnyk(X1, Y1, X2, Y2));
end;

function sens_region_union(Dst, Src: LongInt): LongInt;
var
  A, B: TRehion;
  RC: LongInt;
begin
  RC := VzialtyRehion(Dst, A);
  if RC <> 0 then
    Exit(RC);
  RC := VzialtyRehion(Src, B);
  if RC <> 0 then
    Exit(RC);
  Result := ZberegtyRehion(RehionObiednannia(A, B));
end;

function sens_region_intersect(Dst, Src: LongInt): LongInt;
var
  A, B: TRehion;
  RC: LongInt;
begin
  RC := VzialtyRehion(Dst, A);
  if RC <> 0 then
    Exit(RC);
  RC := VzialtyRehion(Src, B);
  if RC <> 0 then
    Exit(RC);
  Result := ZberegtyRehion(RehionPeretyn(A, B));
end;

function sens_region_diff(Dst, Src: LongInt): LongInt;
var
  A, B: TRehion;
  RC: LongInt;
begin
  RC := VzialtyRehion(Dst, A);
  if RC <> 0 then
    Exit(RC);
  RC := VzialtyRehion(Src, B);
  if RC <> 0 then
    Exit(RC);
  Result := ZberegtyRehion(RehionRiznytsia(A, B));
end;

function sens_region_area(Id: LongInt): LongInt;
var
  R: TRehion;
  RC: LongInt;
  Ploshcha: Int64;
begin
  RC := VzialtyRehion(Id, R);
  if RC <> 0 then
    Exit(RC);
  Ploshcha := RehionPloshcha(R);
  { Порожній регіон дає 0 — це площа, а не помилка. }
  if Ploshcha > MAX_LONGINT then
    Result := MAX_LONGINT
  else
    Result := LongInt(Ploshcha);
end;

function sens_window_visible_region(WindowId: LongInt): LongInt;
begin
  if not ViknoMaie(G_Menedzher, WindowId) then
    Exit(ERR_NOT_FOUND);
  Result := ZberegtyRehion(VydymaOblast(G_Menedzher, WindowId));
end;

{ ── кадр ──────────────────────────────────────────────────────────────── }

function sens_fb_init(W, H: LongInt): LongInt;
begin
  if (W <= 0) or (H <= 0) then
    Exit(ERR_BAD_RANGE);
  if G_FBReady then
  begin
    FBDone(G_FB);
    G_FBReady := False;
  end;
  try
    FBInit(G_FB, W, H);
  except
    on EOutOfMemory do
      Exit(ERR_NO_MEMORY);
  end;
  G_FBReady := True;
  Result := 0;
end;

function sens_fb_set_clip(RegionId: LongInt): LongInt;
var
  R: TRehion;
  FR: TRegion;
  RC: LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  RC := VzialtyRehion(RegionId, R);
  if RC <> 0 then
    Exit(RC);
  if not RehionDoFBRegion(R, FR) then
    Exit(ERR_NO_MEMORY);         { не влізло в MAX_BANDS/MAX_SPANS }
  FBSetClip(G_FB, FR);
  Result := 0;
end;

function sens_fb_fill_span(X1, X2, Y: LongInt; AOn: LongInt): LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  if X2 < X1 then
    Exit(ERR_BAD_RANGE);
  FBFillSpan(G_FB, X1, X2, Y, AOn <> 0);
  Result := 0;
end;

function sens_fb_invert_span(X1, X2, Y: LongInt): LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  if X2 < X1 then
    Exit(ERR_BAD_RANGE);
  FBInvertSpan(G_FB, X1, X2, Y);
  Result := 0;
end;

function sens_fb_put_pixel(X, Y: LongInt; AOn: LongInt): LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  FBPutPixel(G_FB, X, Y, AOn <> 0);
  Result := 0;
end;

function sens_fb_get_pixel(X, Y: LongInt): LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  { Поза екраном FBGetPixel повертає 0 без винятку — так і лишаємо. }
  Result := FBGetPixel(G_FB, X, Y);
end;

function sens_fb_clear: LongInt;
begin
  if not G_FBReady then
    Exit(ERR_NOT_INIT);
  FBClear(G_FB);
  Result := 0;
end;

{ ── меню ──────────────────────────────────────────────────────────────── }

function ZnajtyMenu(ResId: LongInt; out Index: LongInt): Boolean;
var
  I: LongInt;
begin
  Index := -1;
  for I := 0 to MAX_MENUIV - 1 do
    if G_Menus[I].Used and (G_Menus[I].ResId = ResId) then
    begin
      Index := I;
      Exit(True);
    end;
  Result := False;
end;

function sens_menu_new(ResourceId: LongInt): LongInt;
var
  I, Index: LongInt;
begin
  if ResourceId < 0 then
    Exit(ERR_BAD_RANGE);
  if ZnajtyMenu(ResourceId, Index) then
    Exit(ERR_BAD_RANGE);         { такий ресурс уже є }
  for I := 0 to MAX_MENUIV - 1 do
    if not G_Menus[I].Used then
    begin
      G_Menus[I].Used := True;
      G_Menus[I].ResId := ResourceId;
      G_Menus[I].Res := NewResource(ResourceId);
      Exit(ResourceId);
    end;
  Result := ERR_NO_MEMORY;
end;

function sens_menu_add_item(Res, MenuIdx: LongInt; const Title: string;
  ActionId: LongInt): LongInt;
var
  Index, Kilkist: LongInt;
  PRes: PMenuResource;
  M: PMenu;
begin
  if not ZnajtyMenu(Res, Index) then
    Exit(ERR_NOT_FOUND);
  if (MenuIdx < 0) or (MenuIdx >= MAX_MENU_V_RESURSI) then
    Exit(ERR_BAD_RANGE);
  PRes := G_Menus[Index].Res;
  if PRes = nil then
    Exit(ERR_NOT_FOUND);

  Kilkist := Length(PRes^.Menus);
  if MenuIdx > Kilkist then
    Exit(ERR_BAD_RANGE);         { перескочити меню не можна }
  if MenuIdx = Kilkist then
  begin
    { Меню створює сам FFI: специфікація не має входу для заголовка меню. }
    M := NewMenu('Menu' + IntToStr(MenuIdx));
    ResourceAddMenu(PRes, M);
  end;

  M := PMenu(@PRes^.Menus[MenuIdx]);
  if Title = SEPARATOR_TITLE then
    MenuAddItem(M, MakeSeparator)
  else
    MenuAddItem(M, MakeItem(Title, ActionId, True));
  Result := 0;
end;

function sens_menu_focus(Res, WindowId: LongInt): LongInt;
var
  Index: LongInt;
  Zminylos: Boolean;
begin
  if not ZnajtyMenu(Res, Index) then
    Exit(ERR_NOT_FOUND);
  try
    Zminylos := SetFocus(G_MenuState, WindowId, G_Menus[Index].Res);
  except
    on E: Exception do
      Exit(ERR_NOT_FOUND);       { SetFocus кидає лише на nil-ресурсі }
  end;
  if Zminylos then
    Result := 1
  else
    Result := 0;
end;

function sens_menu_enable(Res, MenuIdx, ItemIdx: LongInt; AOn: LongInt): LongInt;
var
  Index: LongInt;
begin
  if not ZnajtyMenu(Res, Index) then
    Exit(ERR_NOT_FOUND);
  try
    { EnableItem кидає виняток на поганому індексі меню/пункту. }
    EnableItem(G_Menus[Index].Res, MenuIdx, ItemIdx, AOn <> 0);
  except
    on E: Exception do
      Exit(ERR_BAD_RANGE);
  end;
  Result := 0;
end;

{ ── купа ──────────────────────────────────────────────────────────────── }

function sens_heap_init(Size: LongInt): LongInt;
begin
  if Size <= 0 then
    Exit(ERR_BAD_RANGE);
  if G_HeapReady then
  begin
    G_Heap.Free;
    G_Heap := nil;
    G_HeapReady := False;
  end;
  try
    G_Heap := THeap.Create(Size);
  except
    on EHeapError do
      Exit(ERR_BAD_RANGE);
    on EOutOfMemory do
      Exit(ERR_NO_MEMORY);
  end;
  G_HeapReady := True;
  SetLength(G_BlockLen, 0);
  G_LockedBuf := -1;
  Result := 0;
end;

function sens_heap_alloc(Len: LongInt): LongInt;
var
  H: LongInt;
begin
  if not G_HeapReady then
    Exit(ERR_NOT_INIT);
  if Len <= 0 then
    Exit(ERR_BAD_RANGE);
  try
    H := G_Heap.Alloc(Len);
  except
    on EHeapOverflow do
      Exit(ERR_NO_MEMORY);
    on EHeapError do
      Exit(ERR_BAD_RANGE);
    on EOutOfMemory do
      Exit(ERR_NO_MEMORY);
  end;
  ZapysatyDovzhynu(H, Len);
  Result := H;
end;

function sens_heap_release(Handle: LongInt): LongInt;
begin
  if not G_HeapReady then
    Exit(ERR_NOT_INIT);
  try
    G_Heap.Release(Handle);
  except
    on EInvalidHandle do
      Exit(ERR_DEAD_HANDLE);
    on EHeapError do
      Exit(ERR_BAD_RANGE);
  end;
  ZapysatyDovzhynu(Handle, 0);
  Result := 0;
end;

function sens_heap_compact: LongInt;
var
  Peremishchennia: TMoves;
begin
  if not G_HeapReady then
    Exit(ERR_NOT_INIT);
  if G_LockedBuf >= 0 then
    Exit(ERR_BUFFER_LOCKED);
  try
    Peremishchennia := G_Heap.Compact;
    Result := Length(Peremishchennia);
  except
    on EHeapError do
      Result := ERR_BAD_RANGE;
  end;
end;

function sens_heap_transfer(Handle, Offset, Count, BufId, Napriam: LongInt): LongInt;
var
  Len: LongInt;
  Dani, Povny: TBytes;
  I: LongInt;
begin
  if not G_HeapReady then
    Exit(ERR_NOT_INIT);
  if (BufId < 0) or (BufId >= MAX_BUFIV) or (not G_BufUsed[BufId]) then
    Exit(ERR_BAD_RANGE);
  if (Offset < 0) or (Count < 0) then
    Exit(ERR_BAD_RANGE);

  Len := DovzhynaBloku(Handle);
  if Len <= 0 then
    Exit(ERR_DEAD_HANDLE);       { звільнений або ніколи не виданий }
  if (Offset > Len) or (Count > Len - Offset) then
    Exit(ERR_BAD_RANGE);
  if Count > Length(G_Bufs[BufId]) then
    Exit(ERR_BAD_RANGE);
  if (Napriam <> DIR_TO_HEAP) and (Napriam <> DIR_FROM_HEAP) then
    Exit(ERR_BAD_RANGE);
  if G_LockedBuf >= 0 then
    Exit(ERR_BUFFER_LOCKED);

  G_LockedBuf := BufId;
  try
    try
      if Napriam = DIR_TO_HEAP then
      begin
        SetLength(Dani, Count);
        for I := 0 to Count - 1 do
          Dani[I] := G_Bufs[BufId][I];
        if Offset = 0 then
          { WriteBytes пише з початку блоку — цього досить }
          G_Heap.WriteBytes(Handle, Dani)
        else
        begin
          { Зсуву запису WriteBytes не має, тому читаємо блок, підміняємо
            вікно байтів і пишемо назад. }
          Povny := G_Heap.ReadBytes(Handle, Len);
          for I := 0 to Count - 1 do
            Povny[Offset + I] := Dani[I];
          G_Heap.WriteBytes(Handle, Povny);
        end;
      end
      else
      begin
        Povny := G_Heap.ReadBytes(Handle, Len);
        for I := 0 to Count - 1 do
          G_Bufs[BufId][I] := Povny[Offset + I];
      end;
      Result := 0;
    except
      on EInvalidHandle do
        Result := ERR_DEAD_HANDLE;
      on EHeapOverflow do
        Result := ERR_NO_MEMORY;
      on EHeapError do
        Result := ERR_BAD_RANGE;
      on EOutOfMemory do
        Result := ERR_NO_MEMORY;
    end;
  finally
    G_LockedBuf := -1;
  end;
end;

{ ── службові входи для буферів ────────────────────────────────────────── }

function sens_buf_new(Size: LongInt): LongInt;
var
  I: LongInt;
begin
  if Size <= 0 then
    Exit(ERR_BAD_RANGE);
  for I := 0 to MAX_BUFIV - 1 do
    if not G_BufUsed[I] then
    begin
      SetLength(G_Bufs[I], Size);
      G_BufUsed[I] := True;
      Exit(I);
    end;
  Result := ERR_NO_MEMORY;
end;

function sens_buf_put_byte(BufId, Pos, Value: LongInt): LongInt;
begin
  if (BufId < 0) or (BufId >= MAX_BUFIV) or (not G_BufUsed[BufId]) then
    Exit(ERR_BAD_RANGE);
  if (Pos < 0) or (Pos >= Length(G_Bufs[BufId])) then
    Exit(ERR_BAD_RANGE);
  if (Value < 0) or (Value > 255) then
    Exit(ERR_BAD_RANGE);
  G_Bufs[BufId][Pos] := Byte(Value);
  Result := 0;
end;

function sens_buf_get_byte(BufId, Pos: LongInt): LongInt;
begin
  if (BufId < 0) or (BufId >= MAX_BUFIV) or (not G_BufUsed[BufId]) then
    Exit(ERR_BAD_RANGE);
  if (Pos < 0) or (Pos >= Length(G_Bufs[BufId])) then
    Exit(ERR_BAD_RANGE);
  Result := G_Bufs[BufId][Pos];
end;

initialization
  FFIReset;

finalization
  if G_HeapReady then
  begin
    G_Heap.Free;
    G_Heap := nil;
    G_HeapReady := False;
  end;
  if G_FBReady then
  begin
    FBDone(G_FB);
    G_FBReady := False;
  end;

end.
