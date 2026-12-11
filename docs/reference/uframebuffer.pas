unit uframebuffer;

{$mode objfpc}{$H+}

{
  КОМПІЛЯЦІЯ: NOT_VERIFIED
  ------------------------------------------------------------------------
  Free Pascal (fpc) у середовищі, де писався цей файл, ВІДСУТНІЙ,
  тому цей unit не компілювався і не запускався.
  Логіка — прямий переклад framebuffer_ref.py, чиї 14 тестів проходять
  (python3 framebuffer_ref.py -> "14 tests passed").
  Перед використанням: fpc -Mobjfpc uframebuffer.pas
  ------------------------------------------------------------------------

  Кадровий буфер: монохромний, 1 біт на піксель, лінійний масив байтів.
  Один байт = 8 пікселів по горизонталі, рядок вирівняний по байту
  (rowBytes = (width + 7) div 8). Старший біт байта — найлівіший піксель.

  Поточний регіон відсікання — поле буфера: список смуг (Y + інтервали X
  у піввідкритому вигляді [x1, x2)). Та сама структура, що в uregion.
  Порожній регіон (count = 0, clipWhole = False) забороняє будь-яке
  малювання. clipWhole = True означає "весь екран".

  Гарантії шару:
  * жодна процедура не падає через координати поза екраном — усе
    обрізається;
  * малювання за межами регіону не змінює жодного біта;
  * fill_span / fill_rect / invert_span працюють побайтово (маска на
    межових байтах, повні байти — однією операцією), не піксель за пікселем.
}

interface

const
  { Верхні межі структур регіону: статичні масиви, без generics
    і без динамічних списків, як у решті шарів. }
  MAX_BANDS = 64;
  MAX_SPANS = 64;

type
  { Один горизонтальний інтервал [x1, x2). }
  TSpan = record
    x1: LongInt;
    x2: LongInt;
  end;

  TSpanArray = array[0..MAX_SPANS - 1] of TSpan;

  { Смуга: рядок Y і список інтервалів X у цьому рядку. }
  TBand = record
    y: LongInt;
    count: LongInt;
    spans: TSpanArray;
  end;

  TBandArray = array[0..MAX_BANDS - 1] of TBand;

  { Регіон: список смуг. }
  TRegion = record
    count: LongInt;
    bands: TBandArray;
  end;

  { Режим зміни бітів у рядку. }
  TClipMode = (cmClear, cmSet, cmXor);

  { Кадровий буфер. data = nil, поки FBInit не викликано. }
  TFramebuffer = record
    width: LongInt;
    height: LongInt;
    rowBytes: LongInt;
    data: PByte;
    clip: TRegion;
    clipWhole: Boolean;
  end;

{ Скільки байтів займає рядок заданої ширини (вирівнювання по байту). }
function RowBytesFor(AWidth: LongInt): LongInt;

{ Маска байта для пікселів зі зсувами lo..hi-1 у байті.
  Гарантує: 0 <= lo < hi <= 8; PixelMask(0,8) = $FF, PixelMask(0,1) = $80. }
function PixelMask(lo, hi: LongInt): Byte;

{ Номер біта в байті для координати x (старший біт — лівий піксель). }
function BitForX(x: LongInt): LongInt;

{ Порожній регіон (нічого не дозволено). }
procedure RegionInit(var r: TRegion);

{ Додати інтервал [x1, x2) у рядок y; якщо смуга для y вже є — додає
  інтервал до неї. Гарантує: повертає False лише при переповненні
  MAX_BANDS / MAX_SPANS, і тоді нічого не змінює. }
function RegionAddSpan(var r: TRegion; y, x1, x2: LongInt): Boolean;

{ Чи належить піксель (x, y) регіону. }
function RegionContainsPixel(const r: TRegion; x, y: LongInt): Boolean;

{ init: створити буфер width x height, усі біти 0, регіон = весь екран.
  Гарантує: rowBytes = (width+7) div 8; data виділено під rowBytes*height. }
procedure FBInit(var fb: TFramebuffer; AWidth, AHeight: LongInt);

{ Звільнити пам'ять буфера. Повторний виклик безпечний. }
procedure FBDone(var fb: TFramebuffer);

{ set_clip: встановити регіон відсікання (копіюванням за значенням,
  тобто подальші зміни r на буфер не впливають). }
procedure FBSetClip(var fb: TFramebuffer; const r: TRegion);

{ Зняти відсікання: регіон = весь екран. }
procedure FBSetClipWhole(var fb: TFramebuffer);

{ Прочитати піксель: 0 або 1. Поза екраном — 0, без винятку. }
function FBGetPixel(const fb: TFramebuffer; x, y: LongInt): Byte;

{ Поставити піксель, ЛИШЕ якщо він у межах регіону відсікання.
  Гарантує: змінюється максимум один біт; сусіди в тому ж байті цілі. }
procedure FBPutPixel(var fb: TFramebuffer; x, y: LongInt; AOn: Boolean);

{ Заповнити горизонтальний відрізок [x1, x2) у рядку y (головна операція).
  Гарантує: заповнюються рівно пікселі з [x1,x2) ∩ [0,width) ∩ регіон;
  порожній або перевернутий відрізок і рядок поза екраном — без ефекту. }
procedure FBFillSpan(var fb: TFramebuffer; x1, x2, y: LongInt; AOn: Boolean);

{ Інвертувати (XOR) відрізок [x1, x2) у рядку y, обрізаний регіоном.
  Гарантує: два виклики поспіль відновлюють початковий стан. }
procedure FBInvertSpan(var fb: TFramebuffer; x1, x2, y: LongInt);

{ Заповнити прямокутник [x1,x2) x [y1,y2) через FBFillSpan по рядках.
  Гарантує: (x2-x1)*(y2-y1) пікселів, якщо все в межах екрана і регіону. }
procedure FBFillRect(var fb: TFramebuffer; x1, y1, x2, y2: LongInt; AOn: Boolean);

{ Обнулити весь буфер (незалежно від регіону); регіон не змінюється. }
procedure FBClear(var fb: TFramebuffer);

implementation

uses
  SysUtils;

function RowBytesFor(AWidth: LongInt): LongInt;
begin
  if AWidth <= 0 then
    Result := 0
  else
    Result := LongInt((Int64(AWidth) + 7) div 8);
end;

function PixelMask(lo, hi: LongInt): Byte;
var
  m: LongInt;
begin
  if lo < 0 then
    lo := 0;
  if lo > 8 then
    lo := 8;
  if hi < 0 then
    hi := 0;
  if hi > 8 then
    hi := 8;
  if lo >= hi then
  begin
    Result := 0;
    Exit;
  end;
  m := ((1 shl (8 - lo)) - 1) and (not ((1 shl (8 - hi)) - 1)) and $FF;
  Result := Byte(m);
end;

function BitForX(x: LongInt): LongInt;
begin
  { Pascal DIV/MOD keep the sign of a negative operand. Normalize to
    the mathematical modulo so this helper is total for every LongInt. }
  Result := 7 - ((x mod 8 + 8) mod 8);
end;

function RegionIsValid(const r: TRegion): Boolean;
var
  i: LongInt;
begin
  Result := False;
  if (r.count < 0) or (r.count > MAX_BANDS) then
    Exit;
  for i := 0 to r.count - 1 do
    if (r.bands[i].count < 0) or (r.bands[i].count > MAX_SPANS) then
      Exit;
  Result := True;
end;

{ ------------------------------------------------------------------ }
{ Регіон                                                             }
{ ------------------------------------------------------------------ }

procedure RegionInit(var r: TRegion);
begin
  r.count := 0;
end;

function RegionAddSpan(var r: TRegion; y, x1, x2: LongInt): Boolean;
var
  i: LongInt;
  b: LongInt;
begin
  Result := False;
  if (r.count < 0) or (r.count > MAX_BANDS) then
    Exit;
  { Шукаємо наявну смугу для цього рядка. }
  b := -1;
  for i := 0 to r.count - 1 do
    if r.bands[i].y = y then
    begin
      b := i;
      Break;
    end;
  if b < 0 then
  begin
    if r.count >= MAX_BANDS then
      Exit;
    b := r.count;
    r.bands[b].y := y;
    r.bands[b].count := 0;
    Inc(r.count);
  end;
  if (r.bands[b].count < 0) or (r.bands[b].count >= MAX_SPANS) then
    Exit;
  r.bands[b].spans[r.bands[b].count].x1 := x1;
  r.bands[b].spans[r.bands[b].count].x2 := x2;
  Inc(r.bands[b].count);
  Result := True;
end;

function RegionContainsPixel(const r: TRegion; x, y: LongInt): Boolean;
var
  i, k: LongInt;
begin
  Result := False;
  if not RegionIsValid(r) then
    Exit;
  for i := 0 to r.count - 1 do
    if r.bands[i].y = y then
      for k := 0 to r.bands[i].count - 1 do
        if (r.bands[i].spans[k].x1 <= x) and (x < r.bands[i].spans[k].x2) then
        begin
          Result := True;
          Exit;
        end;
end;

{ ------------------------------------------------------------------ }
{ Буфер                                                              }
{ ------------------------------------------------------------------ }

procedure FBInit(var fb: TFramebuffer; AWidth, AHeight: LongInt);
var
  size: QWord;
begin
  if AWidth < 0 then
    AWidth := 0;
  if AHeight < 0 then
    AHeight := 0;
  fb.width := AWidth;
  fb.height := AHeight;
  fb.rowBytes := RowBytesFor(AWidth);
  fb.data := nil;
  size := QWord(fb.rowBytes) * QWord(fb.height);
  { The public ABI uses LongInt dimensions and byte counts. Reject a
    product that cannot be represented before asking the allocator. }
  if size > QWord(High(LongInt)) then
    raise ERangeError.Create('розмір framebuffer перевищує межу LongInt');
  if size > 0 then
  begin
    GetMem(fb.data, PtrUInt(size));
    FillChar(fb.data^, PtrUInt(size), 0);
  end;
  RegionInit(fb.clip);
  fb.clipWhole := True;   { за замовчуванням — весь екран }
end;

procedure FBDone(var fb: TFramebuffer);
begin
  if fb.data <> nil then
    FreeMem(fb.data);
  fb.data := nil;
  fb.width := 0;
  fb.height := 0;
  fb.rowBytes := 0;
end;

procedure FBSetClip(var fb: TFramebuffer; const r: TRegion);
begin
  if not RegionIsValid(r) then
    raise ERangeError.Create('пошкоджена структура регіону відсікання');
  fb.clip := r;          { копія за значенням }
  fb.clipWhole := False;
end;

procedure FBSetClipWhole(var fb: TFramebuffer);
begin
  RegionInit(fb.clip);
  fb.clipWhole := True;
end;

function FBGetPixel(const fb: TFramebuffer; x, y: LongInt): Byte;
var
  idx, bit: LongInt;
begin
  Result := 0;
  if (x < 0) or (y < 0) or (x >= fb.width) or (y >= fb.height) then
    Exit;
  if fb.data = nil then
    Exit;
  idx := y * fb.rowBytes + (x div 8);
  bit := BitForX(x);
  Result := (fb.data[idx] shr bit) and 1;
end;

{ Внутрішнє: застосувати mode до бітів [a, b) рядка y.
  Гарантує: 0 <= a < b <= width; зачіпає тільки байти цього рядка. }
procedure FBApplyBits(var fb: TFramebuffer; y, a, b: LongInt; mode: TClipMode);
var
  base, i, first, last, lo, hi, idx: LongInt;
  mask, v: Byte;
begin
  if a >= b then
    Exit;
  if fb.data = nil then
    Exit;
  base := y * fb.rowBytes;
  first := a div 8;
  last := (b - 1) div 8;
  for i := first to last do
  begin
    lo := a - i * 8;
    if lo < 0 then
      lo := 0;
    hi := b - i * 8;
    if hi > 8 then
      hi := 8;
    mask := PixelMask(lo, hi);
    if mask <> 0 then
    begin
      idx := base + i;
      v := fb.data[idx];
      case mode of
        cmSet:   v := v or mask;
        cmClear: v := v and Byte(mask xor $FF);
        cmXor:   v := v xor mask;
      end;
      fb.data[idx] := v;
    end;
  end;
end;

{ Внутрішнє: інтервали відсікання для рядка y у координатах екрана. }
procedure AddUnionSpan(var spans: TSpanArray; var cnt: LongInt;
  x1, x2: LongInt; var overflow: Boolean);
var
  first, afterLast, i: LongInt;
begin
  if x1 >= x2 then
    Exit;

  { Keep spans sorted, disjoint and non-adjacent. Insert the new span
    into the existing union, absorbing every overlap and touching edge. }
  first := 0;
  while (first < cnt) and (spans[first].x2 < x1) do
    Inc(first);

  afterLast := first;
  while (afterLast < cnt) and (spans[afterLast].x1 <= x2) do
  begin
    if spans[afterLast].x1 < x1 then
      x1 := spans[afterLast].x1;
    if spans[afterLast].x2 > x2 then
      x2 := spans[afterLast].x2;
    Inc(afterLast);
  end;

  if afterLast > first then
  begin
    spans[first].x1 := x1;
    spans[first].x2 := x2;
    for i := afterLast to cnt - 1 do
      spans[first + 1 + i - afterLast] := spans[i];
    Dec(cnt, afterLast - first - 1);
    Exit;
  end;

  if cnt >= MAX_SPANS then
  begin
    overflow := True;
    Exit;
  end;
  for i := cnt downto first + 1 do
    spans[i] := spans[i - 1];
  spans[first].x1 := x1;
  spans[first].x2 := x2;
  Inc(cnt);
end;

procedure FBClippedSpans(var fb: TFramebuffer; y: LongInt;
  out spans: TSpanArray; out cnt: LongInt);
var
  i, k: LongInt;
  overflow: Boolean;
begin
  cnt := 0;
  if fb.clipWhole then
  begin
    spans[0].x1 := 0;
    spans[0].x2 := fb.width;
    cnt := 1;
    Exit;
  end;
  { fb is a public record; reject a corrupted in-place clip rather than
    indexing beyond its fixed arrays. }
  if not RegionIsValid(fb.clip) then
    Exit;

  overflow := False;
  for i := 0 to fb.clip.count - 1 do
    if fb.clip.bands[i].y = y then
      for k := 0 to fb.clip.bands[i].count - 1 do
      begin
        AddUnionSpan(spans, cnt,
          fb.clip.bands[i].spans[k].x1,
          fb.clip.bands[i].spans[k].x2, overflow);
        if overflow then
        begin
          { Fail closed if the union cannot fit in the bounded output. }
          cnt := 0;
          Exit;
        end;
      end;
end;

procedure FBPutPixel(var fb: TFramebuffer; x, y: LongInt; AOn: Boolean);
begin
  if (x < 0) or (y < 0) or (x >= fb.width) or (y >= fb.height) then
    Exit;
  if not fb.clipWhole then
    if not RegionContainsPixel(fb.clip, x, y) then
      Exit;
  if AOn then
    FBApplyBits(fb, y, x, x + 1, cmSet)
  else
    FBApplyBits(fb, y, x, x + 1, cmClear);
end;

procedure FBFillSpan(var fb: TFramebuffer; x1, x2, y: LongInt; AOn: Boolean);
var
  a, b, i, lo, hi, cnt: LongInt;
  spans: TSpanArray;
  mode: TClipMode;
begin
  if (y < 0) or (y >= fb.height) then
    Exit;
  a := x1;
  if a < 0 then
    a := 0;
  b := x2;
  if b > fb.width then
    b := fb.width;
  if a >= b then
    Exit;
  if AOn then
    mode := cmSet
  else
    mode := cmClear;
  FBClippedSpans(fb, y, spans, cnt);
  for i := 0 to cnt - 1 do
  begin
    lo := a;
    if spans[i].x1 > lo then
      lo := spans[i].x1;
    hi := b;
    if spans[i].x2 < hi then
      hi := spans[i].x2;
    if lo < hi then
      FBApplyBits(fb, y, lo, hi, mode);
  end;
end;

procedure FBInvertSpan(var fb: TFramebuffer; x1, x2, y: LongInt);
var
  a, b, i, lo, hi, cnt: LongInt;
  spans: TSpanArray;
begin
  if (y < 0) or (y >= fb.height) then
    Exit;
  a := x1;
  if a < 0 then
    a := 0;
  b := x2;
  if b > fb.width then
    b := fb.width;
  if a >= b then
    Exit;
  FBClippedSpans(fb, y, spans, cnt);
  for i := 0 to cnt - 1 do
  begin
    lo := a;
    if spans[i].x1 > lo then
      lo := spans[i].x1;
    hi := b;
    if spans[i].x2 < hi then
      hi := spans[i].x2;
    if lo < hi then
      FBApplyBits(fb, y, lo, hi, cmXor);
  end;
end;

procedure FBFillRect(var fb: TFramebuffer; x1, y1, x2, y2: LongInt; AOn: Boolean);
var
  top, bottom, y: LongInt;
begin
  top := y1;
  if top < 0 then
    top := 0;
  bottom := y2;
  if bottom > fb.height then
    bottom := fb.height;
  for y := top to bottom - 1 do
    FBFillSpan(fb, x1, x2, y, AOn);
end;

procedure FBClear(var fb: TFramebuffer);
var
  size: LongInt;
begin
  size := fb.rowBytes * fb.height;
  if (fb.data <> nil) and (size > 0) then
    FillChar(fb.data^, size, 0);
end;

end.
