# FFI-MAPPING-VERIFY — перевірка 27 входів `FFI-SPEC-27.md` проти реальних сигнатур

Рецензія незалежна: код не змінювався, патчів не пропонується. Джерела — тільки шість
прикріплених модулів (`uregion.pas`, `uframebuffer.pas`, `uwindows.pas`, `umenubar.pas`,
`uheap.pas`, `ulisp_core.pas`) і сам `FFI-SPEC-27.md`. Номери рядків — з цих файлів.

## Метод і позначення

Для кожного входу взято назву зі стовпця «Обгортка», знайдено її в модулі (з урахуванням
регістру) і порівняно з описом у стовпці «Сигнатура».

Провідний параметр стану (`var M: TMenedzherVikon`, `var fb: TFramebuffer`,
`var State: TMenuBarState`) у порівнянні арності **не враховується**: специфікація сама
вимагає, щоб стан жив у модулі (Ризик 2), і жодна з цих функцій не є винятком. Тому
«арність» нижче — це кількість параметрів, видимих для FFI.

Оцінка в стовпці «Сигнатура збігається?»:

- **так** — усі FFI-видимі параметри цілі, результат цілий, арність і порядок збігаються.
- **частково** — арність і порядок збігаються, але результат не цілий (запис, покажчик,
  або його немає) — потрібна id-таблиця або синтез коду повернення.
- **ні** — інша арність, інший порядок/роль параметрів або серед параметрів є не-ціле.

**Підсумок за 27 входами: «так» — 0, «частково» — 20, «ні» — 7.**
Усі 27 назв обгорток у коді **існують**; вигаданих назв немає (єдиний вхід без названої
обгортки — № 18, і відповідна процедура в модулі є).

---

## 1. Таблиця 27 входів

| № | FFI | Обгортка | Знайдено? | Сигнатура збігається? | Примітка (реальна сигнатура) |
| ---: | :--- | :--- | :--- | :--- | :--- |
| 1 | `sens_window_create` | `ViknoDodaty` | так, `uwindows.pas:70` | **ні** | `function ViknoDodaty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;` — 5 FFI-параметрів проти 4 у специфікації: `Id` **вхідний**, його задає виклик, функція його не генерує й не повертає. Результат — `Boolean`, не id. |
| 2 | `sens_window_move` | `ViknoPerehnuty` | так, `uwindows.pas:80` | частково | `function ViknoPerehnuty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;` — арність і порядок збігаються; результат `Boolean`, не `0 \| err`. |
| 3 | `sens_window_raise` | `ViknoPidniato` | так, `uwindows.pas:84` | частково | `function ViknoPidniato(var M: TMenedzherVikon; Id: LongInt): Boolean;` — арність збігається; результат `Boolean`. |
| 4 | `sens_window_destroy` | `ViknoZniaty` | так, `uwindows.pas:74` | частково | `function ViknoZniaty(var M: TMenedzherVikon; Id: LongInt): Boolean;` — арність збігається; результат `Boolean`. |
| 5 | `sens_region_new` | `RehionPorozhnii` | так, `uregion.pas:42` | частково | `function RehionPorozhnii: TRehion;` — параметрів немає, як і в специфікації; результат — запис `TRehion`, не id. |
| 6 | `sens_region_rect` | `RehionPriamokutnyk` | так, `uregion.pas:43` | частково | `function RehionPriamokutnyk(X1, Y1, X2, Y2: LongInt): TRehion;` — 4 цілі параметри збігаються; результат — запис. |
| 7 | `sens_region_union` | `RehionObiednannia` | так, `uregion.pas:52` | **ні** | `function RehionObiednannia(const A, B: TRehion): TRehion;` — немає `dst`: обидва входи `const`, результат — **новий** регіон. Специфікація описує зміну першого аргументу. |
| 8 | `sens_region_intersect` | `RehionPeretyn` | так, `uregion.pas:53` | **ні** | `function RehionPeretyn(const A, B: TRehion): TRehion;` — те саме: без `dst`, чиста функція. |
| 9 | `sens_region_diff` | `RehionRiznytsia` | так, `uregion.pas:54` | **ні** | `function RehionRiznytsia(const A, B: TRehion): TRehion;` — те саме. |
| 10 | `sens_region_area` | `RehionPloshcha` | так, `uregion.pas:47` | частково | `function RehionPloshcha(const R: TRehion): Int64;` — семантика збігається (справді площа), але `Int64`, не `LongInt` (Ризик 3). |
| 11 | `sens_window_visible_region` | `VydymaOblast` | так, **`uwindows.pas:117`** (не `uregion`) | частково | `function VydymaOblast(const M: TMenedzherVikon; Id: LongInt): TRehion;` — семантика збігається (видима область вікна); результат — `TRehion`, не `regionId`. |
| 12 | `sens_fb_init` | `FBInit` | так, `uframebuffer.pas:100` | частково | `procedure FBInit(var fb: TFramebuffer; AWidth, AHeight: LongInt);` — 2 параметри збігаються; **процедура, результату немає**. |
| 13 | `sens_fb_set_clip` | `FBSetClip` | так, `uframebuffer.pas:107` | частково | `procedure FBSetClip(var fb: TFramebuffer; const r: TRegion);` — 1 параметр, але це запис `TRegion`, а не `regionId`; результату немає. Тут стик Ризику 1. |
| 14 | `sens_fb_fill_span` | `FBFillSpan` | так, `uframebuffer.pas:122` | частково | `procedure FBFillSpan(var fb: TFramebuffer; x1, x2, y: LongInt; AOn: Boolean);` — порядок `x1,x2,y,on` збігається; процедура. |
| 15 | `sens_fb_invert_span` | `FBInvertSpan` | так, `uframebuffer.pas:126` | частково | `procedure FBInvertSpan(var fb: TFramebuffer; x1, x2, y: LongInt);` — 3 параметри збігаються; процедура. |
| 16 | `sens_fb_put_pixel` | `FBPutPixel` | так, `uframebuffer.pas:117` | частково | `procedure FBPutPixel(var fb: TFramebuffer; x, y: LongInt; AOn: Boolean);` — 3 параметри збігаються; процедура. |
| 17 | `sens_fb_get_pixel` | `FBGetPixel` | так, `uframebuffer.pas:113` | частково | `function FBGetPixel(const fb: TFramebuffer; x, y: LongInt): Byte;` — значення 0 або 1, як обіцяно, але тип `Byte`, не `LongInt`. |
| 18 | `sens_fb_clear` | **не названа** в специфікації (стовпець: «заповнення всього кадру») | так — `FBClear`, `uframebuffer.pas:133` | частково | `procedure FBClear(var fb: TFramebuffer);` — арність 0 збігається; процедура. Семантика вужча: `FillChar(..., 0)` — тільки обнулення, залити одиницями неможливо (`uframebuffer.pas:437-444`). |
| 19 | `sens_menu_new` | `NewResource` | так, `umenubar.pas:136` | частково | `function NewResource(ResourceId: Integer): PMenuResource;` — 1 цілий параметр збігається; результат — **сирий покажчик**, не id. |
| 20 | `sens_menu_add_item` | `MenuAddItem` | так, `umenubar.pas:139` | **ні** | `procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);` — 2 параметри проти 4: немає `menuIdx`, немає `title`/`actionId` як цілих; замість них — запис `TMenuItem` з полем `Title: string` (`umenubar.pas:72`). |
| 21 | `sens_menu_focus` | `SetFocus` | так, `umenubar.pas:203` | **ні** | `function SetFocus(var State: TMenuBarState; WindowId: Integer; Resource: PMenuResource): Boolean;` — порядок **обернений** до специфікації (`res` стоїть третім, а не першим), `Resource` — покажчик. |
| 22 | `sens_menu_enable` | `EnableItem` | так, `umenubar.pas:164` | частково | `function EnableItem(Resource: PMenuResource; MenuIndex, ItemIndex: Integer; Enabled: Boolean): Boolean;` — арність 4 і порядок збігаються; перший параметр — покажчик; результат `Boolean` означає «значення змінилося», не «успіх». |
| 23 | `sens_heap_init` | `THeap.Create` | так, `uheap.pas:109` | частково | `constructor Create(ASize: Integer);` — 1 параметр збігається; результат — екземпляр об'єкта (`THeap = class`, `uheap.pas:85`), не `0 \| err`; при `ASize <= 0` кидає `EHeapError` (`uheap.pas:166-167`). |
| 24 | `sens_heap_alloc` | `Alloc` | так, `uheap.pas:115` | частково | `function Alloc(ALen: Integer): Integer;` — handle цілий, як і обіцяно; каналу від'ємного коду немає — помилка це виняток `EHeapOverflow`. |
| 25 | `sens_heap_release` | `Release` | так, `uheap.pas:119` | частково | `procedure Release(AHandle: Integer);` — 1 параметр збігається; **результату немає взагалі**. |
| 26 | `sens_heap_compact` | `Compact` | так, `uheap.pas:125` | частково | `function Compact: TMoves;` — параметрів немає, як і в специфікації; результат — `array of TMove` (записи `Handle/FromOff/ToOff`), не «кількість переміщень». |
| 27 | `sens_heap_transfer` | `ReadBytes` / `WriteBytes` | так, `uheap.pas:135` і `uheap.pas:130` | **ні** | `function ReadBytes(AHandle: Integer; ACount: Integer): TBytes;` і `procedure WriteBytes(AHandle: Integer; const Data: array of Byte);` — **немає `offset`** (читання й запис завжди з початку блоку), **немає `bufId`**, **немає `dir`**. Замість 5 параметрів — 2. |

---

## 2. Розбіжності

Кожна окремо, з точним рядком, де видно проблему.

### 2.1. `sens_window_create` не створює id — його вимагає на вході

```
uwindows.pas:70   function ViknoDodaty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;
uwindows.pas:279  if ViknoIndex(M, Id) >= 0 then
uwindows.pas:280    Exit(False);
```

Специфікація: `(x1,y1,x2,y2) -> id | err`. Реально `Id` — **четвертий за рахунком вхідний
цілочисловий параметр**, а результат — `Boolean`. Генератора id у `uwindows.pas` немає:
єдине джерело `Id` — сам виклик. Отже `sens_window_create` не може «повернути id», бо його
нізвідки взяти; і не може виявити повтор (`ViknoDodaty` на повторний `Id` просто повертає
`False`, не код помилки).

### 2.2. Алгебра регіонів не має `dst`

```
uregion.pas:52   function RehionObiednannia(const A, B: TRehion): TRehion;
uregion.pas:53   function RehionPeretyn(const A, B: TRehion): TRehion;
uregion.pas:54   function RehionRiznytsia(const A, B: TRehion): TRehion;
```

Специфікація: `(dst,src) -> id` для всіх трьох (входи 7, 8, 9). Реально перший параметр —
`const A`, тобто **вхід, а не вихід**; результат — новий `TRehion`. Це не «та сама функція з
іншим типом результату», а інша модель: щоб відтворити `dst`, FFI-шар мусить сам тримати
таблицю «id → TRehion» і переприсвоювати запис після виклику. Таблиці немає ні в `uregion.pas`,
ні в жодному іншому модулі.

### 2.3. `sens_fb_set_clip` приймає `TRegion`, а джерело дає `TRehion`

```
uframebuffer.pas:107  procedure FBSetClip(var fb: TFramebuffer; const r: TRegion);
uwindows.pas:117      function VydymaOblast(const M: TMenedzherVikon; Id: LongInt): TRehion;
```

Два різні типи в двох різних юнітах; див. Ризик 1.

### 2.4. Вісім входів обіцяють код повернення, а обгортки — процедури

```
uframebuffer.pas:100  procedure FBInit(var fb: TFramebuffer; AWidth, AHeight: LongInt);
uframebuffer.pas:107  procedure FBSetClip(var fb: TFramebuffer; const r: TRegion);
uframebuffer.pas:117  procedure FBPutPixel(var fb: TFramebuffer; x, y: LongInt; AOn: Boolean);
uframebuffer.pas:122  procedure FBFillSpan(var fb: TFramebuffer; x1, x2, y: LongInt; AOn: Boolean);
uframebuffer.pas:126  procedure FBInvertSpan(var fb: TFramebuffer; x1, x2, y: LongInt);
uframebuffer.pas:133  procedure FBClear(var fb: TFramebuffer);
umenubar.pas:139      procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);
uheap.pas:119         procedure Release(AHandle: Integer);
```

Специфікація обіцяє `0 | err` для № 12–16, 18, 20, 25. Реально ці вісім не повертають
**нічого**, тож `0 | err` доведеться синтезувати в обгортці. Джерела для коду помилки при
цьому немає: процедури мовчки обрізають аргументи (див. 2.5).

### 2.5. `sens_fb_fill_span` при `x2 < x1` не повертає `err_bad_range` — він мовчить

```
uframebuffer.pas:368  a := x1;
uframebuffer.pas:369  if a < 0 then
uframebuffer.pas:370    a := 0;
uframebuffer.pas:374  if a >= b then
uframebuffer.pas:375    Exit;
```

Специфікація (рядок 92): «`sens_fb_fill_span` з `x2 < x1` → `err_bad_range`». Реально
`FBFillSpan` у цьому разі робить `Exit` без жодного сліду — ні винятку, ні коду. Те саме
в `FBInvertSpan` (`uframebuffer.pas:407-408`). Розрізнити «помилку діапазону» від «порожнього
відрізку» на межі неможливо.

### 2.6. `sens_heap_compact` повертає масив переміщень, а не їх кількість

```
uheap.pas:125  function Compact: TMoves;
uheap.pas:77-81  TMove = record Handle: Integer; FromOff: Integer; ToOff: Integer; end;
```

Специфікація: `() -> кількість переміщень`. Реально — динамічний масив записів. Кількість
можна дістати лише як `Length(Result)` у Pascal, тобто обгортці потрібна змінна; сам масив
через FFI не проходить.

Зауваження: метод із назвою `Compact` і результатом-кількістю існує, але **в іншому юніті**:

```
ulisp_core.pas:180   function Compact: LongInt;
ulisp_core.pas:1198  function TLisp.Compact: LongInt;
ulisp_core.pas:1205    Result := Length(Moves);
```

Це `TLisp.Compact`, а не `THeap.Compact`. Стовпець «Обгортка» посилається на `uheap`, тому
збіг випадковий, а не справжній.

### 2.7. `sens_heap_transfer` не має ні `offset`, ні `bufId`

```
uheap.pas:130  procedure WriteBytes(AHandle: Integer; const Data: array of Byte);
uheap.pas:135  function ReadBytes(AHandle: Integer; ACount: Integer): TBytes;
```

Специфікація: `(handle,offset,count,bufId,dir) -> 0 | err`. Реально `WriteBytes` пише **з
початку блоку** (`uheap.pas:384-385`, `FMem[FBlocks[idx].Offset + i] := Data[i]`), а
`ReadBytes` читає **з початку** (`uheap.pas:399-400`). Зсуву немає в жодній з двох. Поняття
`bufId` у `uheap.pas` не існує взагалі.

Найближчий за формою API — знову не той модуль:

```
ulisp_core.pas:1124  procedure HandleBufWrite(ABuffer: TCell; AOffset: LongInt; const AData: array of Byte);
ulisp_core.pas:1155  function HandleBufRead(ABuffer: TCell; AOffset, ACount: LongInt): TBytes;
```

Тут `AOffset` є, але це методи `TLisp`, вони не експонують `uheap` і не входять до 27 входів.

### 2.8. `sens_menu_new` повертає сирий покажчик

```
umenubar.pas:136  function NewResource(ResourceId: Integer): PMenuResource;
umenubar.pas:278-283  New(Result); ... SetLength(Result^.Menus, 0);
```

Специфікація (рядки 24–26): «Жодного покажчика... ресурс меню адресується цілим id». Реально
`NewResource` виділяє об'єкт через `New` і повертає `PMenuResource`. Реєстру «id → ресурс»
немає; `ResourceId: Integer` — це **поле всередині** запису (`umenubar.pas:93`), а не ключ
доступу. До того ж ресурси ніколи не звільняються — це задокументовано як задум
(`umenubar.pas:30-31`), що для довгоживучого FFI-хоста означає накопичення.

### 2.9. `sens_menu_add_item` не має ні `menuIdx`, ні цілих `title`/`actionId`

```
umenubar.pas:139  procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);
umenubar.pas:72   Title: string;      { підпис пункту }
umenubar.pas:75   ActionId: Integer;  { ідентифікатор дії; ACT_NONE = немає дії }
```

Специфікація: `(res,menuIdx,title,actionId) -> 0`. Реально: 2 параметри, перший — покажчик на
меню (не ресурс + індекс), другий — цілий запис, у якому `Title` є `string`, тобто
керованим типом Pascal, який через FFI не передається. Пункт треба спершу побудувати
`MakeItem` (`umenubar.pas:126`), і тільки потім додати. Індексу меню в сигнатурі немає:
меню адресується покажчиком, а не парою (ресурс, індекс).

### 2.10. `sens_menu_focus` — обернений порядок аргументів

```
umenubar.pas:203  function SetFocus(var State: TMenuBarState; WindowId: Integer; Resource: PMenuResource): Boolean;
```

Специфікація: `(res,windowId) -> 1 | 0`. Реально порядок — `State, WindowId, Resource`:
`res` стоїть **третім**, а не першим, і це покажчик. Семантика повернення при цьому справді
збігається — див. 4.1.

### 2.11. `sens_menu_enable` повертає «змінилося», а не «успіх», і кидає виняток

```
umenubar.pas:164  function EnableItem(Resource: PMenuResource; MenuIndex, ItemIndex: Integer; Enabled: Boolean): Boolean;
umenubar.pas:353-354  if (Resource = nil) or (MenuIndex < 0) or (MenuIndex > High(Resource^.Menus)) then
                        raise Exception.CreateFmt('EnableItem: немає меню з індексом %d', [MenuIndex]);
umenubar.pas:367-373  if Item^.Enabled = Enabled then Result := False else ... Result := True;
```

Специфікація: `(res,menuIdx,itemIdx,on) -> 0`. Реально `Boolean` означає «значення справді
змінилося» — тобто `False` тут не помилка, а «нічого робити». Гірше: некоректний індекс не
кодується, а **кидає виняток**, який через FFI-межу не проходить узагалі.

### 2.12. Купа сигналізує помилки винятками, а не кодами

```
uheap.pas:166-167  if ASize <= 0 then raise EHeapError.Create('THeap.Create: розмір купи має бути > 0');
uheap.pas:200-201  if (AHandle <= 0) or (AHandle > High(FMaster)) or (not FMaster[AHandle].Used) then
                     raise EInvalidHandle.CreateFmt('недійсний handle: %d', [AHandle]);
uheap.pas:395-397  if ACount > FBlocks[idx].Len then raise EHeapError.CreateFmt('ReadBytes: %d байтів поза блоком %d ...');
```

Усі чотири негативні випадки купи зі специфікації (`err_dead_handle`, `err_bad_range`,
`err_buffer_locked`, `err`) у коді є **винятками** `EHeapError` / `EInvalidHandle` /
`EHeapOverflow`. Жодна функція `uheap.pas` не повертає від'ємного коду. Виняток, що вилітає
крізь FFI-межу, — це аварія процесу, а не `err`.

### 2.13. `err_buffer_locked` не існує, і `Compact` викликається всередині `Alloc`

```
uheap.pas:283  dummy := Compact;      { спроба зібрати структуру; результат переміщень тут не потрібен }
```

Специфікація (рядок 95): «`sens_heap_compact` при живому `bufId` з `sens_heap_transfer` →
`err_buffer_locked`». У `uheap.pas` немає ні `bufId`, ні блокувань, ні такої перевірки. Понад
те, `Alloc` сам викликає `Compact`, коли не знаходить дірки (`uheap.pas:280-284`), тобто
переміщення блоків може статися **без жодного виклику** `sens_heap_compact`. Заборона
компакції «при живому bufId» суперечила б самій будові модуля.

### 2.14. `ulisp_core.pas` не бере участі в жодному з 27 входів

`ulisp_core.pas` — повноцінний модуль (1217 рядків, власна купа `TLisp`, власні буфери
`MakeHandleBuf` / `HandleBufRead` / `HandleBufWrite`), але жоден рядок специфікації на нього
не посилається, і жодна з 27 обгорток у ньому не оголошена. Файл прикріплений, але для
відображення 27 входів він не використовується. Це не розбіжність у сигнатурах, а факт про
обсяг перевірки.

---

## 3. Три ризики

### Ризик 1 — два типи регіонів. Висновок: **блокує** (для перенесення форми без втрат)

Точні оголошення.

```
uregion.pas:21-23   TInterval = record X1, X2: LongInt; end;
uregion.pas:25-28   TSmuga = record Y1, Y2: LongInt; Intervaly: array of TInterval; end;
uregion.pas:30-32   TRehion = record Smuhy: array of TSmuga; end;
```

```
uframebuffer.pas:42-45   TSpan = record x1: LongInt; x2: LongInt; end;
uframebuffer.pas:47      TSpanArray = array[0..MAX_SPANS - 1] of TSpan;
uframebuffer.pas:50-54   TBand = record y: LongInt; count: LongInt; spans: TSpanArray; end;
uframebuffer.pas:56      TBandArray = array[0..MAX_BANDS - 1] of TBand;
uframebuffer.pas:59-62   TRegion = record count: LongInt; bands: TBandArray; end;
uframebuffer.pas:37-38   MAX_BANDS = 64;  MAX_SPANS = 64;
```

**Передати один в інший без конвертації не можна.** Це не питання приведення типів: це два
різні записи з різним розкладом пам'яті (динамічний масив проти статичного, поле `Smuhy`
проти `count`+`bands`, `X1` проти `x1`). У Pascal присвоєння між різними типами записів не
компілюється, і спільного предка в них немає.

Відмінність не лише в типах, а й у **моделі**:

1. Смуга `TRehion` покриває **діапазон рядків** `Y1 .. Y2-1` (`uregion.pas:26`).
   Смуга `TRegion` — **рівно один рядок** `y`. Одна смуга `TRehion` розгортається в
   `Y2 - Y1` смуг `TRegion`.
2. `TRegion` має жорсткі стелі: 64 смуги й 64 інтервали в кожній. Оскільки смуга = рядок,
   регіон вищий за **64 рядки** в `TRegion` не вміщається взагалі.
3. Переповнення не сигналізується — воно тихо відкидає дані:

```
uframebuffer.pas:192-193  if r.count >= MAX_BANDS then Exit;      { Result лишається False }
uframebuffer.pas:199-200  if r.bands[b].count >= MAX_SPANS then Exit;
```

Тобто накопичувальна конвертація зупиняється на 64-й смузі й повертає `False`, залишивши
**частково заповнений** регіон. Для відсікання це означає неправильні пікселі, а не помилку.

**Які функції потрібні для перетворення і чи їх досить.** Готової конвертації немає ні в
`uregion.pas`, ні в `uframebuffer.pas`. Наявні лише будівельні блоки:

```
uregion.pas:60        function RehionKilkyistRiadkiv(const R: TRehion): LongInt;      { скільки рядків усього }
uregion.pas:61        function RehionRiadok(const R: TRehion; Y: LongInt): TIntervalArray;  { інтервали одного рядка }
uregion.pas:48        function RehionRamka(const R: TRehion; out B: TRect): Boolean;  { рамка, лише для оцінки }
uframebuffer.pas:88   procedure RegionInit(var r: TRegion);
uframebuffer.pas:93   function RegionAddSpan(var r: TRegion; y, x1, x2: LongInt): Boolean;
```

Цикл «`RehionKilkyistRiadkiv` → для кожного рядка `RehionRiadok` → `RegionAddSpan`» технічно
можливий, але **його недостатньо для повного перенесення форми**: стеля 64 рядки
(`MAX_BANDS`) обрізає будь-який регіон вищий за 64 рядки, і `RegionAddSpan` при цьому не
повідомляє про втрату нічим, крім `False`, який легко проґавити. Крім того `TRegion` не має
аналога прапорця `clipWhole` (`uframebuffer.pas:74`): «весь екран» доведеться матеріалізувати
явними смугами, що знову впирається в ті самі 64.

Підсумок: типи несумісні, конвертера немає, а наявні примітиви дають лише часткове
перенесення з тихою втратою даних вище 64 рядків. Це блокує головний шлях даних
«видима область вікна → відсікання кадру» (входи 11 і 13).

### Ризик 2 — `const` проти `var`, і нові об'єкти замість зміни наявних. Висновок: **потребує роботи**

Спочатку добра новина: там, де стан справді мусить жити в модулі, він передається через
`var` — послідовно й без винятків.

```
uwindows.pas:70,74,80,84   function ... (var M: TMenedzherVikon; ...): Boolean;      { усі мутатори — var }
uframebuffer.pas:100,107,117,122,126,133  (var fb: TFramebuffer; ...)                { усі мутатори — var }
umenubar.pas:203           function SetFocus(var State: TMenuBarState; ...)          { стан рядка — var }
```

Запити при цьому коректно позначені `const`:

```
uwindows.pas:117  function VydymaOblast(const M: TMenedzherVikon; Id: LongInt): TRehion;
uframebuffer.pas:113  function FBGetPixel(const fb: TFramebuffer; x, y: LongInt): Byte;
```

Отже «стан у стеку виклику» не є проблемою для вікон, кадру й рядка меню. Проблеми інші,
і їх три.

**(а) Алгебра регіонів не приймає стан ані через `var`, ані через `const`-вихід.** Усі
чотири операції — чисті функції з `const`-входами й новим результатом:

```
uregion.pas:52  function RehionObiednannia(const A, B: TRehion): TRehion;
uregion.pas:53  function RehionPeretyn(const A, B: TRehion): TRehion;
uregion.pas:54  function RehionRiznytsia(const A, B: TRehion): TRehion;
uregion.pas:57  function RehionZsunuty(const R: TRehion; DX, DY: LongInt): TRehion;
```

Це рівно той випадок, про який попереджає завдання: **функція повертає новий об'єкт замість
зміни наявного**. `dst` не існує в сигнатурі — специфікація його вигадала (входи 7, 8, 9).
Для FFI це означає: модуль мусить тримати таблицю «regionId → TRehion» і після кожного
виклику переприсвоювати елемент таблиці результатом. Таблиці немає.

**(б) Ресурси меню й купа — це покажчики/об'єкти, а не `var`-стан.** `NewResource` повертає
`PMenuResource` (`umenubar.pas:136`), `THeap` — клас (`uheap.pas:85`), методи якого змінюють
`Self` через неявний покажчик. Ні те, ні те не є ні `var`-параметром, ні `const`-параметром:
стан живе на купі, і FFI-шар мусить сам його втримати й перевести в цілий id. Такого шару
немає.

**(в) Нові об'єкти, що ніколи не звільняються.**

```
umenubar.pas:270-276  function NewMenu(const Title: string): PMenu;  begin New(Result); ...
umenubar.pas:30-31    * ресурси й меню, створені через NewResource/NewMenu, живуть до кінця
                        роботи програми (у навчальному коді їх не звільняємо);
uheap.pas:109         constructor Create(ASize: Integer);
```

Кожен `sens_menu_new` — це новий об'єкт, якого ніщо не звільнить. Для одноразового тесту
прийнятно, для довгоживучого FFI-хоста — витік.

**(г) Дрібниця, але з тим самим наслідком:** `Compact` повертає масив, а не кількість
(`uheap.pas:125`), а `ViknoZabratyBrudne` повертає регіон і заразом чистить поле
(`uwindows.pas:396-406`) — тобто має побічний ефект при читанні. Для FFI, де все мусить бути
`LongInt`, обидва випадки вимагають перехідного буфера в модулі.

Підсумок: для вікон, кадру й рядка меню `var`-дисципліна витримана, і Ризик 2 там
подолано. Він **не подолано** для регіонів (немає `dst`, є нові об'єкти) і для меню/купи
(стан у покажчиках, а не в `var`). Потрібна таблиця ідентифікаторів у модулі — її немає.

### Ризик 3 — типи результату. Висновок: **потребує роботи**, з одним небезпечним місцем

**`Boolean` (безпечно, але з втратою розрізнення).** `ViknoDodaty`, `ViknoZniaty`,
`ViknoPerehnuty`, `ViknoPidniato` (`uwindows.pas:70,74,80,84`), `SetFocus` (`umenubar.pas:203`),
`EnableItem` (`umenubar.pas:164`), `RegionAddSpan` (`uframebuffer.pas:93`),
`RegionContainsPixel` (`uframebuffer.pas:96`), `RehionPorozhniiE` (`uregion.pas:46`),
`RehionRamka` (`uregion.pas:48`), `RehionRivni` (`uregion.pas:49`).
Перетворення `Boolean → LongInt` безпечне (`Ord()` дає 0/1). Але семантика `False` несе
більше, ніж один сенс, і код помилки з нього не виводиться:

```
uwindows.pas:323-325  if I < 0 then Exit(False);          { вікна немає }
uwindows.pas:326-328  if (Ramka збігається) then Exit(True);  { не помилка }
uwindows.pas:437-438  if M.Vikna[I].Stan <> svPereTiahuvannia then Exit(False);  { стан не той }
```

`ViknoPerehnuty` повертає `False` і для «невідомий id», і `ViknoPereTiahnutyDo` — ще й для
«не в режимі перетягування». Специфікація хоче `err_not_found` для першого випадку
(рядок 90); відрізнити його від інших на межі неможливо без додаткового запиту
`ViknoMaie` (`uwindows.pas:120`).

**`Int64` — єдине справді небезпечне перетворення.**

```
uregion.pas:47    function RehionPloshcha(const R: TRehion): Int64;
uregion.pas:245   W: Int64;
uregion.pas:252   Inc(W, R.Smuhy[I].Intervaly[J].X2 - R.Smuhy[I].Intervaly[J].X1);
uregion.pas:253   Inc(Result, W * (R.Smuhy[I].Y2 - R.Smuhy[I].Y1));
```

`LongInt` у Free Pascal — **завжди 32-бітний** (на відміну від C `long`), максимум
2 147 483 647. Акумулятор `W` і `Result` навмисно розширені до `Int64` саме тому, що
`LongInt` для площі не вистачає. Звуження `Int64 → LongInt` на межі FFI:
безпечне лише за гарантії «площа < 2^31»; інакше — **тихе переповнення** (FPC не перевіряє
переповнення без `{$Q+}`, а в жодному з модулів цього перемикача немає). Приклад: регіон
65536 × 65536 пікселів дає 4 294 967 296, що не вміщається. Для типових екранів
(до ~2000 × 2000 = 4 · 10^6) переповнення недосяжне, але типова гарантія відсутня.

**`Byte` (безпечно).** `FBGetPixel` повертає `Byte` (`uframebuffer.pas:113`), значення
строго 0 або 1 (`uframebuffer.pas:281`, `(fb.data[idx] shr bit) and 1`). Розширення до
`LongInt` безпечне й без втрат.

**Записи й масиви (потребують id-таблиці).** `TRehion` (входи 5, 6, 7, 8, 9, 11), `TRegion`
(вхід 13), `TMoves` (вхід 26), `TBytes` (вхід 27), `PMenuResource` (входи 19, 21, 22).
Жоден із цих типів не стає `LongInt` без реєстру в модулі, і жодного реєстру в жодному з
модулів немає.

**Процедури без результату (8 входів).** `FBInit`, `FBSetClip`, `FBPutPixel`, `FBFillSpan`,
`FBInvertSpan`, `FBClear`, `MenuAddItem`, `Release`. `0 | err` тут треба синтезувати, і
джерела для `err` немає — функції обрізають аргументи мовчки (див. 2.5).

**Винятки (поза типами, але вбиває межу).** `uheap.pas` кидає `EHeapError` /
`EInvalidHandle` / `EHeapOverflow` (`uheap.pas:48-54`), `umenubar.pas` — `Exception`
(`umenubar.pas:290,310,320,354,356`), `ulisp_core.pas` — `ELispError`. Виняток не можна
передати як `LongInt`; він або аварійно завершує процес, або вимагає `try/except` у кожній
обгортці.

Підсумок: `Boolean` і `Byte` перетворюються безпечно; `Int64` — безпечно лише з перевіркою
межі, якої немає; записи, масиви й покажчики вимагають реєстру ідентифікаторів, якого немає;
вісім процедур не мають що повертати; помилки купи й меню — винятки, а не коди.

---

## 4. Що специфікація твердить хибно

### 4.1. Що специфікація твердить **правильно** (щоб не шукати проблем там, де їх немає)

Ці три твердження перевірені й **збігаються з кодом**:

1. **`sens_menu_focus` повертає `1`, якщо вказівник справді змінився** (рядки 73–74
   специфікації). Реально:
   `umenubar.pas:483  Result := Resource <> State.Current;` — саме порівняння вказівників,
   і `NeedsRedraw` виставляється лише разом із `True` (`umenubar.pas:487-488`).
2. **`sens_region_area` з порожнім регіоном дає `0`, а не помилку** (рядок 91). Реально
   `RehionPloshcha` починає з `Result := 0` (`uregion.pas:247`) і на порожньому `Smuhy`
   повертає 0 без винятку.
3. **Усі 27 назв обгорток існують** і написані точно так, як у специфікації, з урахуванням
   регістру — включно з `RehionPriamokutnyk`, `VydymaOblast`, `ViknoPidniato`. Вигаданих
   назв немає.

### 4.2. Хибні твердження

1. **«Кожен вхід відображено на реальну функцію... жодної вигаданої назви чи сигнатури»**
   (рядки 3–4). Назви — так. Сигнатури — ні: **жоден із 27** описів у стовпці «Сигнатура»
   не збігається з кодом повністю. Сім із них розходяться вже за арністю або типами
   параметрів (входи 1, 7, 8, 9, 20, 21, 27); вісім обіцяють код повернення там, де обгортка
   є процедурою (12–16, 18, 20, 25); вхід 19 повертає покажчик замість id; решта (5, 6, 10,
   11, 13, 17, 22, 23, 24, 26) має інший тип результату, ніж заявлено.

2. **«Тільки цілі числа через межу. Жодного покажчика, жодної адреси купи»** (рядок 24).
   Хибно для п'яти входів:
   ```
   umenubar.pas:136  function NewResource(ResourceId: Integer): PMenuResource;
   umenubar.pas:139  procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);
   umenubar.pas:203  function SetFocus(var State: TMenuBarState; WindowId: Integer; Resource: PMenuResource): Boolean;
   umenubar.pas:164  function EnableItem(Resource: PMenuResource; ...): Boolean;
   uheap.pas:85,109  THeap = class ... constructor Create(ASize: Integer);
   ```
   Чотири з них приймають або повертають `PMenuResource`/`PMenu`, п'яте — екземпляр класу.
   Це покажчики за типом, і жодного id-перетворення в модулях немає.

3. **«Ідентифікатори, не адреси... ресурс меню адресується цілим id»** (рядки 25–26).
   Хибно: `ResourceId` — це **поле в записі** (`umenubar.pas:93 ResourceId: Integer;`), а
   доступ до ресурсу йде покажчиком. Один і той самий `ResourceId` може належати двом різним
   об'єктам: `BuildStandardResource(ResourceId)` і `BuildReadonlyResource(ResourceId)`
   (`umenubar.pas:231,234`) приймають однаковий id і створюють різні ресурси. Як ключ
   ідентифікації `ResourceId` не працює.

4. **«Буфери через `bufId`. `sens_buf_new` виділяє буфер у пулі»** (рядки 28–29).
   `sens_buf_new` **немає серед 27 входів** і немає в жодному з шести модулів. Поняття
   `bufId` у `uheap.pas` відсутнє. Найближче — `TLisp.MakeHandleBuf`
   (`ulisp_core.pas:1101`), але це інший модуль, інший тип (`TCell`) і не вхід FFI.

5. **«`sens_heap_transfer` з `count` за межами блоку → `err_bad_range`»** (рядок 94).
   Реально — виняток `EHeapError` (`uheap.pas:395-397`), і параметра `offset` у функції
   немає взагалі, тож «за межами блоку» зі зсувом неможливо виразити.

6. **«`sens_heap_release` зі звільненим handle → `err_dead_handle`»** (рядок 93).
   Коду `err_dead_handle` не існує; `Release` не повертає нічого (`uheap.pas:119`), а
   недійсний handle дає виняток `EInvalidHandle` з `BlockOf` (`uheap.pas:200-201`).

7. **«`sens_heap_compact` при живому `bufId` → `err_buffer_locked`»** (рядок 95).
   Такої перевірки немає ніде. Гірше: `Alloc` викликає `Compact` сам
   (`uheap.pas:283  dummy := Compact;`), тому блокування компакції суперечило б будові
   модуля — компакція відбувається і без виклику `sens_heap_compact`.

8. **«`sens_fb_fill_span` з `x2 < x1` → `err_bad_range`»** (рядок 92). Реально
   `uframebuffer.pas:374-375  if a >= b then Exit;` — мовчазний вихід, без коду.

9. **«`sens_region_union` `(dst,src) -> id`», і те саме для `intersect`/`diff`**
   (рядки 46–48). Параметра `dst` не існує: `const A, B` — обидва входи, результат новий
   (`uregion.pas:52-54`).

10. **«`sens_window_create` `(x1,y1,x2,y2) -> id | err`»** (рядок 35). `Id` — вхідний
    параметр (`uwindows.pas:70`); функція не генерує id і повертає `Boolean`.

11. **«`sens_fb_clear` `() -> 0`»** (рядок 62). Потрібен `var fb` (`uframebuffer.pas:133`),
    і результату немає. Крім того, «заповнення всього кадру» вужче, ніж звучить:
    `FBClear` лише обнуляє (`FillChar(fb.data^, size, 0)`, `uframebuffer.pas:443`), залити
    кадр одиницями цією процедурою неможливо.

12. **«`sens_heap_compact` `() -> кількість переміщень`»** (рядок 83). `uheap.Compact`
    повертає `TMoves` (`uheap.pas:125`), а не кількість. Метод, що повертає кількість, —
    `TLisp.Compact` (`ulisp_core.pas:1198`), інший юніт.

13. **«27 виведено з публічних API **п'яти** реалізованих модулів»** (рядок 10) при таблиці
    з **шести** рядків (рядки 12–19). Формально п'ять різних юнітів, бо `uwindows.pas`
    розбито на два рядки — але тоді прикріплений шостий модуль `ulisp_core.pas` не
    використано зовсім (див. 2.14). Рахунок у таблиці арифметично правильний:
    4 + 1 + 6 + 7 + 4 + 5 = 27.

14. **Не перевіряється за наданими файлами:** твердження, що
    `docs/reference/ulisp_ffi.pas` відсутній у дереві й що файл «ніколи не створювався»
    (рядки 8–10). У прикріплених файлах репозиторію немає, лише шість `.pas` і сама
    специфікація, тому підтвердити або опровергнути це неможливо.

### 4.3. Застереження про достовірність самих модулів

П'ять із шести модулів явно позначені як **не скомпільовані**:

```
uframebuffer.pas:6    КОМПІЛЯЦІЯ: NOT_VERIFIED
uwindows.pas:5        КОМПІЛЯЦІЯ: NOT_VERIFIED
umenubar.pas:6        КОМПІЛЯЦІЯ: NOT_VERIFIED
uheap.pas:9           КОМПІЛЯЦІЯ: NOT_VERIFIED
ulisp_core.pas        (коментар у шапці: "Deliberate Step 1 boundary: no ... FFI")
```

`uregion.pas` такого маркера не має, хоча теж посилається на тести в іншому середовищі
(`uregion.pas:13-14`). Отже все вищесказане — про **текст** сигнатур, а не про перевірену
поведінку скомпільованого коду. Якщо модулі не компілюються, питання відповідності
специфікації стає другорядним.

---

## 5. Стислий підсумок

- Назви: **27 з 27** існують, регістр збігається, вигаданих немає.
- Сигнатури: **0 з 27** збігаються повністю. **20** мають правильну арність і порядок, але
  нецілий результат (запис, покажчик) або взагалі жодного результату. **7** розходяться
  суттєво — інша арність, інший порядок/роль параметрів або не-цілі параметри:
  № 1 (`ViknoDodaty`), 7, 8, 9 (алгебра регіонів без `dst`), 20 (`MenuAddItem`),
  21 (`SetFocus`), 27 (`ReadBytes`/`WriteBytes` без `offset`).
- Семантика: збігається для `RehionPloshcha`, `VydymaOblast`, `SetFocus`, `RehionPorozhniiE`;
  розходиться для `sens_window_create` (id — вхід, не вихід) і для алгебри регіонів
  (новий об'єкт замість зміни `dst`).
- Три ризики: **Ризик 1 — блокує** (типи несумісні, конвертера немає, стеля 64 рядки тихо
  ріже дані); **Ризик 2 — потребує роботи** (`var`-дисципліна витримана для вікон/кадру/меню,
  але регіони не мають `dst`, а меню й купа живуть у покажчиках; таблиці id немає);
  **Ризик 3 — потребує роботи** (`Boolean`/`Byte` безпечні; `Int64 → LongInt` безпечний лише
  з перевіркою межі, якої немає; записи/масиви/покажчики вимагають реєстру; 8 процедур не
  мають результату; помилки — винятки).
