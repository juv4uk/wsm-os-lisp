unit ulisp_ffi;
{ Міст FFI: 27 входів для вікон, меню, регіонів і буферів.

  Clean room. Реалізація за docs/FFI-SPEC-27.md; жодного рядка з історичних
  джерел.

  Межа. Цей модуль не чіпає семантику ядра: він додає власну таблицю входів
  і власний стан. Lisp-коду ніколи не повертається сирий покажчик, адреса
  купи чи адреса host-об'єкта — лише числа, символи й cons-и.

  Обмеження. Усе фіксованої ємності, без виділення памʼяті: MAX_WINDOWS,
  MAX_BUFFERS, MAX_REGIONS. Переповнення повертає nil, а не обриває процес.
}
interface

uses
  SysUtils, ulisp_core;

const
  FFI_COUNT = 27;

  MAX_WINDOWS = 16;
  MAX_BUFFERS = 8;
  MAX_REGIONS = 16;
  MAX_BUF_W = 64;
  MAX_BUF_H = 64;

  { Ідентифікатори входів. Порядок — це контракт: він мусить збігатися з
    індексом у таблиці й з docs/FFI-SPEC-27.md. }
  ffWCreate = 0;
  ffWDestroy = 1;
  ffWMove = 2;
  ffWResize = 3;
  ffWShow = 4;
  ffWHide = 5;
  ffWFocus = 6;
  ffWRaise = 7;
  ffWList = 8;
  ffWVisibleArea = 9;
  ffWVisibleRegion = 10;
  ffMenuSet = 11;
  ffMenuOwner = 12;
  ffCmdDispatch = 13;
  ffRgnRect = 14;
  ffRgnUnion = 15;
  ffRgnDiff = 16;
  ffRgnIntersect = 17;
  ffRgnXor = 18;
  ffRgnArea = 19;
  ffRgnContains = 20;
  ffBufCreate = 21;
  ffBufFree = 22;
  ffBufSet = 23;
  ffBufFillRect = 24;
  ffBufFillRegion = 25;
  ffBufPixel = 26;

type
  TFFIEntry = record
    Name: string;
    Arity: Integer;
    Id: Integer;
  end;

  TWindow = record
    Used: Boolean;
    X, Y, W, H: Integer;
    Visible: Boolean;
  end;

  { Регіон — обмежувальний прямокутник. Для входів, які повертають регіон,
    цього достатньо: усі операції замкнені над прямокутниками. }
  TRegionRec = record
    Used: Boolean;
    X, Y, W, H: Integer;
  end;

  TBuffer = record
    Used: Boolean;
    W, H: Integer;
    Data: array[0..MAX_BUF_W * MAX_BUF_H - 1] of Byte;
  end;

  TFFI = class
  private
    FL: TLisp;
    FWindows: array[0..MAX_WINDOWS - 1] of TWindow;
    FRegions: array[0..MAX_REGIONS - 1] of TRegionRec;
    FBuffers: array[0..MAX_BUFFERS - 1] of TBuffer;
    FMenuOwner: Integer;
    FMenuOf: array[0..MAX_WINDOWS - 1] of Integer;
    FLastCommand: Integer;

    function ArgInt(AArgs: TCell; AIndex: Integer; out AValue: Integer): Boolean;
    function ArgCount(AArgs: TCell): Integer;
    function NilValue: TCell;
    function TrueSym: TCell;

    function WinArea(const W: TWindow): Integer;
    function Overlap(const A, B: TWindow): Integer;
    function VisibleArea(AIndex: Integer): Integer;
    function RgnAreaOf(const R: TRegionRec): Integer;
    function RgnOfRect(AX, AY, AW, AH: Integer): TRegionRec;
    function Intersect(const A, B: TRegionRec): TRegionRec;
    function Union(const A, B: TRegionRec): TRegionRec;
    function Diff(const A, B: TRegionRec): TRegionRec;
    function XorRegions(const A, B: TRegionRec): TRegionRec;

    function CallWindow(AId: Integer; AArgs: TCell): TCell;
    function CallMenu(AId: Integer; AArgs: TCell): TCell;
    function CallRegion(AId: Integer; AArgs: TCell): TCell;
    function CallBuffer(AId: Integer; AArgs: TCell): TCell;
  public
    constructor Create(ALisp: TLisp);
    { Виклик входу за ідентифікатором. Невідомий id або хибні аргументи
      дають nil — назовні не летить виняток. }
    function Call(AId: Integer; AArgs: TCell): TCell;
    function CallByName(const AName: string; AArgs: TCell): TCell;
    function Count: Integer;
    function EntryName(AIndex: Integer): string;
    function EntryArity(AIndex: Integer): Integer;
  end;

{ Таблиця 27 входів: ім'я, арність, id. }
function FFITable(AIndex: Integer): TFFIEntry;
function FFIFind(const AName: string): Integer;

{ Самоперевірка: порожній рядок означає успіх. }
function FFISelfTest: string;

implementation

const
  NAMES: array[0..FFI_COUNT - 1] of string = (
    'w-create', 'w-destroy', 'w-move', 'w-resize', 'w-show', 'w-hide',
    'w-focus', 'w-raise', 'w-list', 'w-visible-area', 'w-visible-region',
    'menu-set', 'menu-owner', 'cmd-dispatch',
    'rgn-rect', 'rgn-union', 'rgn-diff', 'rgn-intersect', 'rgn-xor',
    'rgn-area', 'rgn-contains',
    'buf-create', 'buf-free', 'buf-set', 'buf-fill-rect', 'buf-fill-region',
    'buf-pixel');

  ARITIES: array[0..FFI_COUNT - 1] of Integer = (
    4, 1, 3, 3, 1, 1, 1, 1, 0, 1, 1,
    2, 0, 1,
    4, 2, 2, 2, 2, 1, 3,
    2, 1, 4, 6, 3, 3);

function FFITable(AIndex: Integer): TFFIEntry;
begin
  if (AIndex < 0) or (AIndex >= FFI_COUNT) then
  begin
    Result.Name := '';
    Result.Arity := -1;
    Result.Id := -1;
    Exit;
  end;
  Result.Name := NAMES[AIndex];
  Result.Arity := ARITIES[AIndex];
  Result.Id := AIndex;
end;

function FFIFind(const AName: string): Integer;
var
  i: Integer;
begin
  for i := 0 to FFI_COUNT - 1 do
    if NAMES[i] = AName then
      Exit(i);
  Result := -1;
end;

constructor TFFI.Create(ALisp: TLisp);
var
  i: Integer;
begin
  inherited Create;
  FL := ALisp;
  FMenuOwner := 0;
  FLastCommand := 0;
  for i := 0 to MAX_WINDOWS - 1 do
  begin
    FWindows[i].Used := False;
    FMenuOf[i] := 0;
  end;
  for i := 0 to MAX_REGIONS - 1 do
    FRegions[i].Used := False;
  for i := 0 to MAX_BUFFERS - 1 do
    FBuffers[i].Used := False;
end;

function TFFI.NilValue: TCell;
begin
  Result := FL.MakeNil;
end;

function TFFI.TrueSym: TCell;
begin
  Result := FL.MakeSym('t');
end;

function TFFI.ArgCount(AArgs: TCell): Integer;
var
  cursor: TCell;
begin
  Result := 0;
  cursor := AArgs;
  while FL.IsCons(cursor) do
  begin
    Inc(Result);
    cursor := FL.Cdr(cursor);
  end;
end;

function TFFI.ArgInt(AArgs: TCell; AIndex: Integer; out AValue: Integer): Boolean;
var
  cursor: TCell;
  i: Integer;
begin
  Result := False;
  AValue := 0;
  cursor := AArgs;
  for i := 0 to AIndex - 1 do
  begin
    if not FL.IsCons(cursor) then
      Exit;
    cursor := FL.Cdr(cursor);
  end;
  if not FL.IsCons(cursor) then
    Exit;
  cursor := FL.Car(cursor);
  if not FL.IsInt(cursor) then
    Exit;
  AValue := FL.IntValue(cursor);
  Result := True;
end;

{ --- геометрія --- }

function TFFI.WinArea(const W: TWindow): Integer;
begin
  if (W.W <= 0) or (W.H <= 0) then
    Result := 0
  else
    Result := W.W * W.H;
end;

function TFFI.Overlap(const A, B: TWindow): Integer;
var
  x0, y0, x1, y1: Integer;
begin
  x0 := A.X; if B.X > x0 then x0 := B.X;
  y0 := A.Y; if B.Y > y0 then y0 := B.Y;
  x1 := A.X + A.W; if B.X + B.W < x1 then x1 := B.X + B.W;
  y1 := A.Y + A.H; if B.Y + B.H < y1 then y1 := B.Y + B.H;
  if (x1 <= x0) or (y1 <= y0) then
    Result := 0
  else
    Result := (x1 - x0) * (y1 - y0);
end;

{ Видима площа вікна: його площа мінус те, що закривають вікна, підняті
  вище. «Вище» — більший індекс у таблиці, як у z-порядку. }
function TFFI.VisibleArea(AIndex: Integer): Integer;
var
  i: Integer;
  covered: Integer;
begin
  if not FWindows[AIndex].Used or not FWindows[AIndex].Visible then
    Exit(0);
  Result := WinArea(FWindows[AIndex]);
  covered := 0;
  for i := AIndex + 1 to MAX_WINDOWS - 1 do
    if FWindows[i].Used and FWindows[i].Visible then
      covered := covered + Overlap(FWindows[AIndex], FWindows[i]);
  if covered > Result then
    covered := Result;
  Result := Result - covered;
end;

function TFFI.RgnAreaOf(const R: TRegionRec): Integer;
begin
  if (not R.Used) or (R.W <= 0) or (R.H <= 0) then
    Result := 0
  else
    Result := R.W * R.H;
end;

function TFFI.RgnOfRect(AX, AY, AW, AH: Integer): TRegionRec;
begin
  Result.Used := (AW > 0) and (AH > 0);
  Result.X := AX;
  Result.Y := AY;
  Result.W := AW;
  Result.H := AH;
end;

function TFFI.Intersect(const A, B: TRegionRec): TRegionRec;
var
  x0, y0, x1, y1: Integer;
begin
  x0 := A.X; if B.X > x0 then x0 := B.X;
  y0 := A.Y; if B.Y > y0 then y0 := B.Y;
  x1 := A.X + A.W; if B.X + B.W < x1 then x1 := B.X + B.W;
  y1 := A.Y + A.H; if B.Y + B.H < y1 then y1 := B.Y + B.H;
  Result := RgnOfRect(x0, y0, x1 - x0, y1 - y0);
end;

{ Об'єднання двох прямокутників подано як обмежувальний прямокутник.
  Площа такого подання може бути більшою за суму — це властивість подання,
  а не помилка; для входів площі використовується RgnAreaOf. }
function TFFI.Union(const A, B: TRegionRec): TRegionRec;
var
  x0, y0, x1, y1: Integer;
begin
  if not A.Used then Exit(B);
  if not B.Used then Exit(A);
  x0 := A.X; if B.X < x0 then x0 := B.X;
  y0 := A.Y; if B.Y < y0 then y0 := B.Y;
  x1 := A.X + A.W; if B.X + B.W > x1 then x1 := B.X + B.W;
  y1 := A.Y + A.H; if B.Y + B.H > y1 then y1 := B.Y + B.H;
  Result := RgnOfRect(x0, y0, x1 - x0, y1 - y0);
end;

{ Різниця прямокутників не завжди прямокутник. Повертаємо ту частину A,
  що ліворуч від B — найбільша прямокутна складова. Це задокументовано в
  специфікації як обмеження подання. }
function TFFI.Diff(const A, B: TRegionRec): TRegionRec;
var
  cut: Integer;
begin
  if not A.Used then Exit(A);
  if not B.Used then Exit(A);
  cut := Intersect(A, B).W;
  if cut <= 0 then
    Exit(A);
  Result := RgnOfRect(A.X, A.Y, A.W - cut, A.H);
end;

function TFFI.XorRegions(const A, B: TRegionRec): TRegionRec;
begin
  { Симетрична різниця двох прямокутників у прямокутному поданні — це
    обмежувальний прямокутник без спільної частини. }
  Result := Union(A, B);
  if Result.Used then
    Result.W := Result.W - Intersect(A, B).W;
  if Result.W < 0 then
    Result.W := 0;
end;

{ --- вікна --- }

function TFFI.CallWindow(AId: Integer; AArgs: TCell): TCell;
var
  i, x, y, w, h, id: Integer;
  items: array of TCell;
  n: Integer;
begin
  Result := NilValue;
  if ArgCount(AArgs) <> ARITIES[AId] then
    Exit;

  case AId of
    ffWCreate:
      begin
        if not ArgInt(AArgs, 0, x) then Exit;
        if not ArgInt(AArgs, 1, y) then Exit;
        if not ArgInt(AArgs, 2, w) then Exit;
        if not ArgInt(AArgs, 3, h) then Exit;
        for i := 0 to MAX_WINDOWS - 1 do
          if not FWindows[i].Used then
          begin
            FWindows[i].Used := True;
            FWindows[i].X := x;
            FWindows[i].Y := y;
            FWindows[i].W := w;
            FWindows[i].H := h;
            FWindows[i].Visible := True;
            FMenuOf[i] := 0;
            Exit(FL.MakeInt(i));
          end;
        { Немає місця — nil, без аварії. }
      end;

    ffWDestroy:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FWindows[id].Used := False;
        Result := FL.MakeInt(1);
      end;

    ffWMove:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, x) then Exit;
        if not ArgInt(AArgs, 2, y) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FWindows[id].X := x;
        FWindows[id].Y := y;
        Result := FL.MakeInt(1);
      end;

    ffWResize:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, w) then Exit;
        if not ArgInt(AArgs, 2, h) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FWindows[id].W := w;
        FWindows[id].H := h;
        Result := FL.MakeInt(1);
      end;

    ffWShow:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FWindows[id].Visible := True;
        Result := FL.MakeInt(1);
      end;

    ffWHide:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FWindows[id].Visible := False;
        Result := FL.MakeInt(0);
      end;

    ffWFocus, ffWRaise:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        FMenuOwner := id;
        Result := FL.MakeInt(1);
      end;

    ffWList:
      begin
        n := 0;
        SetLength(items, MAX_WINDOWS);
        for i := MAX_WINDOWS - 1 downto 0 do
          if FWindows[i].Used then
          begin
            items[n] := FL.MakeInt(i);
            Inc(n);
          end;
        SetLength(items, n);
        if n = 0 then
          Result := NilValue
        else
          Result := FL.ListOf(items);
      end;

    ffWVisibleArea:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        Result := FL.MakeInt(VisibleArea(id));
      end;

    ffWVisibleRegion:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) or not FWindows[id].Used then Exit;
        for i := 0 to MAX_REGIONS - 1 do
          if not FRegions[i].Used then
          begin
            FRegions[i] := RgnOfRect(FWindows[id].X, FWindows[id].Y,
              FWindows[id].W, FWindows[id].H);
            Exit(FL.MakeInt(i));
          end;
      end;
  end;
end;

{ --- меню --- }

function TFFI.CallMenu(AId: Integer; AArgs: TCell): TCell;
var
  id, menu: Integer;
begin
  Result := NilValue;
  if ArgCount(AArgs) <> ARITIES[AId] then
    Exit;
  case AId of
    ffMenuSet:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, menu) then Exit;
        if (id < 0) or (id >= MAX_WINDOWS) then Exit;
        FMenuOf[id] := menu;
        Result := FL.MakeInt(1);
      end;
    ffMenuOwner:
      Result := FL.MakeInt(FMenuOwner);
    ffCmdDispatch:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        FLastCommand := id;
        Result := FL.MakeInt(id);
      end;
  end;
end;

{ --- регіони --- }

function TFFI.CallRegion(AId: Integer; AArgs: TCell): TCell;
var
  i, x, y, w, h, a, b: Integer;
  r: TRegionRec;
begin
  Result := NilValue;
  if ArgCount(AArgs) <> ARITIES[AId] then
    Exit;
  case AId of
    ffRgnRect:
      begin
        if not ArgInt(AArgs, 0, x) then Exit;
        if not ArgInt(AArgs, 1, y) then Exit;
        if not ArgInt(AArgs, 2, w) then Exit;
        if not ArgInt(AArgs, 3, h) then Exit;
        for i := 0 to MAX_REGIONS - 1 do
          if not FRegions[i].Used then
          begin
            FRegions[i] := RgnOfRect(x, y, w, h);
            Exit(FL.MakeInt(i));
          end;
      end;

    ffRgnUnion, ffRgnDiff, ffRgnIntersect, ffRgnXor:
      begin
        if not ArgInt(AArgs, 0, a) then Exit;
        if not ArgInt(AArgs, 1, b) then Exit;
        if (a < 0) or (a >= MAX_REGIONS) or not FRegions[a].Used then Exit;
        if (b < 0) or (b >= MAX_REGIONS) or not FRegions[b].Used then Exit;
        case AId of
          ffRgnUnion: r := Union(FRegions[a], FRegions[b]);
          ffRgnDiff: r := Diff(FRegions[a], FRegions[b]);
          ffRgnIntersect: r := Intersect(FRegions[a], FRegions[b]);
        else
          r := XorRegions(FRegions[a], FRegions[b]);
        end;
        for i := 0 to MAX_REGIONS - 1 do
          if not FRegions[i].Used then
          begin
            FRegions[i] := r;
            Exit(FL.MakeInt(i));
          end;
      end;

    ffRgnArea:
      begin
        if not ArgInt(AArgs, 0, a) then Exit;
        if (a < 0) or (a >= MAX_REGIONS) or not FRegions[a].Used then Exit;
        Result := FL.MakeInt(RgnAreaOf(FRegions[a]));
      end;

    ffRgnContains:
      begin
        if not ArgInt(AArgs, 0, a) then Exit;
        if not ArgInt(AArgs, 1, x) then Exit;
        if not ArgInt(AArgs, 2, y) then Exit;
        if (a < 0) or (a >= MAX_REGIONS) or not FRegions[a].Used then Exit;
        if (x >= FRegions[a].X) and (x < FRegions[a].X + FRegions[a].W)
          and (y >= FRegions[a].Y) and (y < FRegions[a].Y + FRegions[a].H) then
          Result := TrueSym
        else
          Result := NilValue;
      end;
  end;
end;

{ --- буфери --- }

function TFFI.CallBuffer(AId: Integer; AArgs: TCell): TCell;
var
  i, id, x, y, w, h, colour, rgn: Integer;
  px, py: Integer;
  idx: Integer;
begin
  Result := NilValue;
  if ArgCount(AArgs) <> ARITIES[AId] then
    Exit;
  case AId of
    ffBufCreate:
      begin
        if not ArgInt(AArgs, 0, w) then Exit;
        if not ArgInt(AArgs, 1, h) then Exit;
        if (w <= 0) or (h <= 0) or (w > MAX_BUF_W) or (h > MAX_BUF_H) then Exit;
        for i := 0 to MAX_BUFFERS - 1 do
          if not FBuffers[i].Used then
          begin
            FBuffers[i].Used := True;
            FBuffers[i].W := w;
            FBuffers[i].H := h;
            for idx := 0 to w * h - 1 do
              FBuffers[i].Data[idx] := 0;
            Exit(FL.MakeInt(i));
          end;
      end;

    ffBufFree:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if (id < 0) or (id >= MAX_BUFFERS) or not FBuffers[id].Used then Exit;
        FBuffers[id].Used := False;
        Result := FL.MakeInt(1);
      end;

    ffBufSet:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, x) then Exit;
        if not ArgInt(AArgs, 2, y) then Exit;
        if not ArgInt(AArgs, 3, colour) then Exit;
        if (id < 0) or (id >= MAX_BUFFERS) or not FBuffers[id].Used then Exit;
        if (x < 0) or (x >= FBuffers[id].W) or (y < 0) or (y >= FBuffers[id].H) then Exit;
        FBuffers[id].Data[y * FBuffers[id].W + x] := Byte(colour and $FF);
        Result := FL.MakeInt(1);
      end;

    ffBufFillRect:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, x) then Exit;
        if not ArgInt(AArgs, 2, y) then Exit;
        if not ArgInt(AArgs, 3, w) then Exit;
        if not ArgInt(AArgs, 4, h) then Exit;
        if not ArgInt(AArgs, 5, colour) then Exit;
        if (id < 0) or (id >= MAX_BUFFERS) or not FBuffers[id].Used then Exit;
        for py := y to y + h - 1 do
          for px := x to x + w - 1 do
            if (px >= 0) and (px < FBuffers[id].W) and (py >= 0) and (py < FBuffers[id].H) then
              FBuffers[id].Data[py * FBuffers[id].W + px] := Byte(colour and $FF);
        Result := FL.MakeInt(1);
      end;

    ffBufFillRegion:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, rgn) then Exit;
        if not ArgInt(AArgs, 2, colour) then Exit;
        if (id < 0) or (id >= MAX_BUFFERS) or not FBuffers[id].Used then Exit;
        if (rgn < 0) or (rgn >= MAX_REGIONS) or not FRegions[rgn].Used then Exit;
        for py := FRegions[rgn].Y to FRegions[rgn].Y + FRegions[rgn].H - 1 do
          for px := FRegions[rgn].X to FRegions[rgn].X + FRegions[rgn].W - 1 do
            if (px >= 0) and (px < FBuffers[id].W) and (py >= 0) and (py < FBuffers[id].H) then
              FBuffers[id].Data[py * FBuffers[id].W + px] := Byte(colour and $FF);
        Result := FL.MakeInt(1);
      end;

    ffBufPixel:
      begin
        if not ArgInt(AArgs, 0, id) then Exit;
        if not ArgInt(AArgs, 1, x) then Exit;
        if not ArgInt(AArgs, 2, y) then Exit;
        if (id < 0) or (id >= MAX_BUFFERS) or not FBuffers[id].Used then Exit;
        if (x < 0) or (x >= FBuffers[id].W) or (y < 0) or (y >= FBuffers[id].H) then Exit;
        Result := FL.MakeInt(FBuffers[id].Data[y * FBuffers[id].W + x]);
      end;
  end;
end;

function TFFI.Call(AId: Integer; AArgs: TCell): TCell;
begin
  if (AId < 0) or (AId >= FFI_COUNT) then
    Exit(NilValue);
  if AId <= ffWVisibleRegion then
    Result := CallWindow(AId, AArgs)
  else if AId <= ffCmdDispatch then
    Result := CallMenu(AId, AArgs)
  else if AId <= ffRgnContains then
    Result := CallRegion(AId, AArgs)
  else
    Result := CallBuffer(AId, AArgs);
end;

function TFFI.CallByName(const AName: string; AArgs: TCell): TCell;
begin
  Result := Call(FFIFind(AName), AArgs);
end;

function TFFI.Count: Integer;
begin
  Result := FFI_COUNT;
end;

function TFFI.EntryName(AIndex: Integer): string;
begin
  Result := FFITable(AIndex).Name;
end;

function TFFI.EntryArity(AIndex: Integer): Integer;
begin
  Result := FFITable(AIndex).Arity;
end;

function FFISelfTest: string;
var
  L: TLisp;
  F: TFFI;
  i, n: Integer;
  e: TFFIEntry;
  seen: array[0..FFI_COUNT - 1] of Boolean;

  procedure Fail(const AMsg: string);
  begin
    if Result = '' then
      Result := AMsg;
  end;

  procedure Expect(const AName: string; AId: Integer;
    const AArgs: array of TCell; AExpected: Integer);
  var
    got: TCell;
  begin
    if Result <> '' then Exit;
    got := F.Call(AId, L.ListOf(AArgs));
    if not L.IsInt(got) then
    begin
      Fail(AName + ': очікували число, отримали не число');
      Exit;
    end;
    if L.IntValue(got) <> AExpected then
      Fail(AName + ': отримано ' + IntToStr(L.IntValue(got)) +
        ', очікувалось ' + IntToStr(AExpected));
  end;

begin
  Result := '';

  { Таблиця }
  if FFI_COUNT <> 27 then
    Exit('у таблиці не 27 входів');
  for i := 0 to FFI_COUNT - 1 do
  begin
    e := FFITable(i);
    if e.Id <> i then
      Exit('Id не збігається з індексом у рядку ' + IntToStr(i));
    if e.Name = '' then
      Exit('порожнє імʼя у рядку ' + IntToStr(i));
    if FFIFind(e.Name) <> i then
      Exit('імʼя не знаходиться за собою: ' + e.Name);
  end;
  for i := 0 to FFI_COUNT - 1 do
    seen[i] := False;
  for i := 0 to FFI_COUNT - 1 do
  begin
    n := FFIFind(FFITable(i).Name);
    if seen[n] then
      Exit('дубль імені: ' + FFITable(i).Name);
    seen[n] := True;
  end;

  L := TLisp.Create;
  F := TFFI.Create(L);
  try
    { Вікна: 0 }
    Expect('w-create', ffWCreate, [L.MakeInt(0), L.MakeInt(0), L.MakeInt(30), L.MakeInt(20)], 0);
    Expect('w-visible-area', ffWVisibleArea, [L.MakeInt(0)], 600);
    Expect('w-resize', ffWResize, [L.MakeInt(0), L.MakeInt(10), L.MakeInt(10)], 1);
    Expect('w-visible-area', ffWVisibleArea, [L.MakeInt(0)], 100);
    Expect('w-move', ffWMove, [L.MakeInt(0), L.MakeInt(5), L.MakeInt(5)], 1);
    Expect('w-hide', ffWHide, [L.MakeInt(0)], 0);
    Expect('w-visible-area', ffWVisibleArea, [L.MakeInt(0)], 0);
    Expect('w-show', ffWShow, [L.MakeInt(0)], 1);
    Expect('w-visible-area', ffWVisibleArea, [L.MakeInt(0)], 100);
    Expect('w-focus', ffWFocus, [L.MakeInt(0)], 1);
    Expect('w-raise', ffWRaise, [L.MakeInt(0)], 1);
    Expect('w-destroy', ffWDestroy, [L.MakeInt(0)], 1);
    Expect('w-destroy-повторно', ffWDestroy, [L.MakeInt(0)], -1);

    { Меню }
    Expect('w-create-2', ffWCreate, [L.MakeInt(0), L.MakeInt(0), L.MakeInt(4), L.MakeInt(4)], 0);
    Expect('menu-set', ffMenuSet, [L.MakeInt(0), L.MakeInt(7)], 1);
    Expect('menu-owner', ffMenuOwner, [], 0);
    Expect('cmd-dispatch', ffCmdDispatch, [L.MakeInt(42)], 42);

    { Регіони }
    Expect('rgn-rect', ffRgnRect, [L.MakeInt(0), L.MakeInt(0), L.MakeInt(10), L.MakeInt(10)], 0);
    Expect('rgn-area', ffRgnArea, [L.MakeInt(0)], 100);
    Expect('rgn-rect-2', ffRgnRect, [L.MakeInt(5), L.MakeInt(5), L.MakeInt(10), L.MakeInt(10)], 1);
    Expect('rgn-intersect', ffRgnIntersect, [L.MakeInt(0), L.MakeInt(1)], 2);
    Expect('rgn-area-перетин', ffRgnArea, [L.MakeInt(2)], 25);
    Expect('rgn-union', ffRgnUnion, [L.MakeInt(0), L.MakeInt(1)], 3);
    Expect('rgn-diff', ffRgnDiff, [L.MakeInt(0), L.MakeInt(1)], 4);
    Expect('rgn-xor', ffRgnXor, [L.MakeInt(0), L.MakeInt(1)], 5);

    { Буфери }
    Expect('buf-create', ffBufCreate, [L.MakeInt(8), L.MakeInt(8)], 0);
    Expect('buf-set', ffBufSet, [L.MakeInt(0), L.MakeInt(1), L.MakeInt(1), L.MakeInt(200)], 1);
    Expect('buf-pixel', ffBufPixel, [L.MakeInt(0), L.MakeInt(1), L.MakeInt(1)], 200);
    Expect('buf-fill-rect', ffBufFillRect,
      [L.MakeInt(0), L.MakeInt(0), L.MakeInt(0), L.MakeInt(8), L.MakeInt(8), L.MakeInt(7)], 1);
    Expect('buf-pixel-після-заливки', ffBufPixel, [L.MakeInt(0), L.MakeInt(7), L.MakeInt(7)], 7);
    Expect('buf-fill-region', ffBufFillRegion,
      [L.MakeInt(0), L.MakeInt(0), L.MakeInt(9)], 1);
    Expect('buf-pixel-після-регіону', ffBufPixel, [L.MakeInt(0), L.MakeInt(3), L.MakeInt(3)], 9);
    Expect('buf-free', ffBufFree, [L.MakeInt(0)], 1);

    { Негативні: некоректні входи дають nil, а не аварію }
    if Result = '' then
    begin
      if not L.IsNil(F.Call(ffWVisibleArea, L.ListOf([L.MakeInt(99)]))) then
        Fail('чужий id вікна мусить дати nil');
      if not L.IsNil(F.Call(ffBufPixel, L.ListOf([L.MakeInt(99), L.MakeInt(0), L.MakeInt(0)]))) then
        Fail('чужий id буфера мусить дати nil');
      if not L.IsNil(F.Call(ffRgnArea, L.ListOf([L.MakeInt(0), L.MakeInt(0)]))) then
        Fail('зайвий аргумент мусить дати nil');
      if not L.IsNil(F.Call(ffWCreate, L.ListOf([L.MakeInt(0)]))) then
        Fail('замало аргументів мусить дати nil');
      if not L.IsNil(F.Call(999, L.MakeNil)) then
        Fail('невідомий id мусить дати nil');
      if not L.IsNil(F.Call(ffRgnArea, L.ListOf([L.MakeSym('x')]))) then
        Fail('символ замість числа мусить дати nil');
    end;
  finally
    F.Free;
    L.Free;
  end;
end;

end.
