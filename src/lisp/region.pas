unit Region;
{ Обчислення регіонів для GUI-шару wsm-os-lisp.

  Регіон — множина пікселів, подана набором горизонтальних відрізків.
  Це дозволяє описувати невипуклі форми (вікно з вирізаними кутами від
  вікон, що лежать вище) без бітової маски на весь екран.

  Представлення канонічне: відрізки відсортовані за (Y, X1), на одному
  рядку не перетинаються й не торкаються. Порожні відрізки не зберігаються.
  X2 трактується як виключна межа, Y — як конкретний рядок.

  Реалізація незалежна: жодного рядка з оригінальних джерел Apple. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils;   { IntToStr у повідомленнях самоперевірки }

type
  TWsmRect = record
    X, Y, W, H: Integer;
  end;

  TWsmRun = record
    Y, X1, X2: Integer;
  end;

  TWsmRuns = array of TWsmRun;

  TWsmRegion = record
    BBox: TWsmRect;      { обмежувальний прямокутник; W=0 означає порожній }
    Runs: TWsmRuns;
  end;

  TWsmRegionOp = (roIntersect, roUnion, roDiff, roXor);

{ Порожній регіон. }
function EmptyRegion: TWsmRegion;

{ Прямокутник як регіон. W або H <= 0 дають порожній регіон. }
function RectRegion(X, Y, W, H: Integer): TWsmRegion;

{ Приводить довільний набір відрізків до канонічного вигляду. }
function Normalize(const Src: TWsmRuns): TWsmRegion;

{ Теоретико-множинна операція над двома регіонами. }
function Combine(const A, B: TWsmRegion; Op: TWsmRegionOp): TWsmRegion;

{ Зсув регіону. }
function OffsetRegion(const A: TWsmRegion; DX, DY: Integer): TWsmRegion;

{ Чи належить точка регіону. }
function ContainsPoint(const A: TWsmRegion; X, Y: Integer): Boolean;

{ Площа в пікселях. Int64, бо 4K-екран дає понад 8 млн. }
function RegionArea(const A: TWsmRegion): Int64;

{ Чи порожній регіон. }
function IsEmpty(const A: TWsmRegion): Boolean;

{ Самоперевірка. Повертає порожній рядок, якщо все гаразд, інакше — опис
  першої невдачі. Викликати з тестів, не з робочого циклу. }
function SelfTest: string;

implementation

function EmptyRegion: TWsmRegion;
begin
  Result.BBox.X := 0;
  Result.BBox.Y := 0;
  Result.BBox.W := 0;
  Result.BBox.H := 0;
  SetLength(Result.Runs, 0);
end;

function IsEmpty(const A: TWsmRegion): Boolean;
begin
  Result := (A.BBox.W <= 0) or (A.BBox.H <= 0) or (Length(A.Runs) = 0);
end;

function RectRegion(X, Y, W, H: Integer): TWsmRegion;
var
  I: Integer;
begin
  Result := EmptyRegion;
  if (W <= 0) or (H <= 0) then
    Exit;
  SetLength(Result.Runs, H);
  for I := 0 to H - 1 do
  begin
    Result.Runs[I].Y := Y + I;
    Result.Runs[I].X1 := X;
    Result.Runs[I].X2 := X + W;
  end;
  Result.BBox.X := X;
  Result.BBox.Y := Y;
  Result.BBox.W := W;
  Result.BBox.H := H;
end;

{ Вставляє відрізок у масив, зберігаючи порядок за (Y, X1).
  Сортування вставками: масиви малі, а стабільність і простота важливіші
  за асимптотику. }
procedure InsertRun(var Dst: TWsmRuns; N: Integer; const R: TWsmRun);
var
  I: Integer;
begin
  I := N;
  while (I > 0) and ((Dst[I - 1].Y > R.Y) or
        ((Dst[I - 1].Y = R.Y) and (Dst[I - 1].X1 > R.X1))) do
  begin
    Dst[I] := Dst[I - 1];
    Dec(I);
  end;
  Dst[I] := R;
end;

function Normalize(const Src: TWsmRuns): TWsmRegion;
var
  Sorted: TWsmRuns;
  N, I: Integer;
  R: TWsmRun;
begin
  Result := EmptyRegion;
  N := 0;
  SetLength(Sorted, Length(Src));
  for I := 0 to High(Src) do
    if Src[I].X1 < Src[I].X2 then
    begin
      InsertRun(Sorted, N, Src[I]);
      Inc(N);
    end;
  if N = 0 then
    Exit;

  { Злиття дотичних і перекривних відрізків на одному рядку. }
  SetLength(Result.Runs, N);
  R := Sorted[0];
  N := 0;
  for I := 1 to High(Sorted) do
  begin
    if (Sorted[I].Y = R.Y) and (Sorted[I].X1 <= R.X2) then
    begin
      if Sorted[I].X2 > R.X2 then
        R.X2 := Sorted[I].X2;
    end
    else
    begin
      Result.Runs[N] := R;
      Inc(N);
      R := Sorted[I];
    end;
  end;
  Result.Runs[N] := R;
  Inc(N);
  SetLength(Result.Runs, N);

  { Обмежувальний прямокутник. }
  Result.BBox.X := Result.Runs[0].X1;
  Result.BBox.Y := Result.Runs[0].Y;
  Result.BBox.W := Result.Runs[0].X2 - Result.Runs[0].X1;
  Result.BBox.H := 1;
  for I := 1 to N - 1 do
  begin
    if Result.Runs[I].X1 < Result.BBox.X then
      Result.BBox.X := Result.Runs[I].X1;
    if Result.Runs[I].X2 > Result.BBox.X + Result.BBox.W then
      Result.BBox.W := Result.Runs[I].X2 - Result.BBox.X;
    if Result.Runs[I].Y < Result.BBox.Y then
      Result.BBox.Y := Result.Runs[I].Y;
    if Result.Runs[I].Y - Result.BBox.Y + 1 > Result.BBox.H then
      Result.BBox.H := Result.Runs[I].Y - Result.BBox.Y + 1;
  end;
end;

{ Чи належить точка X набору відрізків одного рядка. }
function RowHas(const Row: TWsmRuns; N: Integer; X: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to N - 1 do
    if (Row[I].X1 <= X) and (X < Row[I].X2) then
      Exit(True);
  Result := False;
end;

{ Вибирає з двох рядків усі граничні X, сортує, прибирає дублі. }
procedure CollectCuts(const RA, RB: TWsmRuns; NA, NB: Integer;
  var Cuts: TWsmRuns; var NC: Integer);
var
  I, J: Integer;
  Tmp: TWsmRun;
begin
  NC := 0;
  SetLength(Cuts, 2 * (NA + NB) + 2);
  for I := 0 to NA - 1 do
  begin
    Cuts[NC].X1 := RA[I].X1; Inc(NC);
    Cuts[NC].X1 := RA[I].X2; Inc(NC);
  end;
  for I := 0 to NB - 1 do
  begin
    Cuts[NC].X1 := RB[I].X1; Inc(NC);
    Cuts[NC].X1 := RB[I].X2; Inc(NC);
  end;
  { сортування вставками за X1 }
  for I := 1 to NC - 1 do
  begin
    Tmp := Cuts[I];
    J := I - 1;
    while (J >= 0) and (Cuts[J].X1 > Tmp.X1) do
    begin
      Cuts[J + 1] := Cuts[J];
      Dec(J);
    end;
    Cuts[J + 1] := Tmp;
  end;
  { прибрати дублі }
  J := 0;
  for I := 0 to NC - 1 do
  begin
    if (J = 0) or (Cuts[J - 1].X1 <> Cuts[I].X1) then
    begin
      Cuts[J] := Cuts[I];
      Inc(J);
    end;
  end;
  NC := J;
end;

function ApplyOp(Op: TWsmRegionOp; A, B: Boolean): Boolean;
begin
  case Op of
    roIntersect: Result := A and B;
    roUnion:     Result := A or B;
    roDiff:      Result := A and not B;
  else
    Result := A <> B;
  end;
end;

function Combine(const A, B: TWsmRegion; Op: TWsmRegionOp): TWsmRegion;
var
  RA, RB: TWsmRuns;
  NA, NB, I, K: Integer;
  Cuts: TWsmRuns;
  NC: Integer;
  Y, MinY, MaxY: Integer;
  Acc: TWsmRuns;
  NAcc: Integer;
  InA, InB: Boolean;
  R: TWsmRun;
begin
  Result := EmptyRegion;
  { Тотожності з порожнім регіоном. Об'єднання й xor з порожнім дають
    другий операнд, а не порожній результат — це легко проґавити. }
  if IsEmpty(A) and IsEmpty(B) then
    Exit;
  if IsEmpty(A) then
  begin
    if (Op = roUnion) or (Op = roXor) then
      Exit(B);
    Exit;
  end;
  if IsEmpty(B) then
  begin
    if (Op = roUnion) or (Op = roDiff) or (Op = roXor) then
      Exit(A);
    Exit;
  end;

  { Швидка відмова за обмежувальними прямокутниками. }
  case Op of
    roIntersect:
      if (A.BBox.X + A.BBox.W <= B.BBox.X) or (B.BBox.X + B.BBox.W <= A.BBox.X) or
         (A.BBox.Y + A.BBox.H <= B.BBox.Y) or (B.BBox.Y + B.BBox.H <= A.BBox.Y) then
        Exit;
    roDiff:
      if (A.BBox.X + A.BBox.W <= B.BBox.X) or (B.BBox.X + B.BBox.W <= A.BBox.X) or
         (A.BBox.Y + A.BBox.H <= B.BBox.Y) or (B.BBox.Y + B.BBox.H <= A.BBox.Y) then
        Exit(A);
  end;

  MinY := A.BBox.Y;
  if B.BBox.Y < MinY then MinY := B.BBox.Y;
  MaxY := A.BBox.Y + A.BBox.H - 1;
  if B.BBox.Y + B.BBox.H - 1 > MaxY then MaxY := B.BBox.Y + B.BBox.H - 1;

  SetLength(Acc, 0);
  NAcc := 0;

  for Y := MinY to MaxY do
  begin
    { Відрізки обох регіонів саме на цьому рядку. }
    NA := 0; NB := 0;
    SetLength(RA, Length(A.Runs));
    SetLength(RB, Length(B.Runs));
    for I := 0 to High(A.Runs) do
      if A.Runs[I].Y = Y then
      begin RA[NA] := A.Runs[I]; Inc(NA); end;
    for I := 0 to High(B.Runs) do
      if B.Runs[I].Y = Y then
      begin RB[NB] := B.Runs[I]; Inc(NB); end;
    if (NA = 0) and (NB = 0) then
      Continue;

    CollectCuts(RA, RB, NA, NB, Cuts, NC);
    for K := 0 to NC - 2 do
    begin
      if Cuts[K].X1 >= Cuts[K + 1].X1 then
        Continue;
      { Ліва межа належить відрізку, тож перевіряємо саме її. }
      InA := RowHas(RA, NA, Cuts[K].X1);
      InB := RowHas(RB, NB, Cuts[K].X1);
      if ApplyOp(Op, InA, InB) then
      begin
        R.Y := Y;
        R.X1 := Cuts[K].X1;
        R.X2 := Cuts[K + 1].X1;
        if NAcc >= Length(Acc) then
          SetLength(Acc, NAcc + 16);
        Acc[NAcc] := R;
        Inc(NAcc);
      end;
    end;
  end;
  SetLength(Acc, NAcc);
  Result := Normalize(Acc);
end;

function OffsetRegion(const A: TWsmRegion; DX, DY: Integer): TWsmRegion;
var
  I: Integer;
  Tmp: TWsmRuns;
begin
  Result := EmptyRegion;
  if IsEmpty(A) then
    Exit;
  SetLength(Tmp, Length(A.Runs));
  for I := 0 to High(A.Runs) do
  begin
    Tmp[I].Y := A.Runs[I].Y + DY;
    Tmp[I].X1 := A.Runs[I].X1 + DX;
    Tmp[I].X2 := A.Runs[I].X2 + DX;
  end;
  Result := Normalize(Tmp);
end;

function ContainsPoint(const A: TWsmRegion; X, Y: Integer): Boolean;
var
  I: Integer;
begin
  if IsEmpty(A) then
    Exit(False);
  if (X < A.BBox.X) or (X >= A.BBox.X + A.BBox.W) or
     (Y < A.BBox.Y) or (Y >= A.BBox.Y + A.BBox.H) then
    Exit(False);
  for I := 0 to High(A.Runs) do
    if (A.Runs[I].Y = Y) and (A.Runs[I].X1 <= X) and (X < A.Runs[I].X2) then
      Exit(True);
  Result := False;
end;

function RegionArea(const A: TWsmRegion): Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(A.Runs) do
    Inc(Result, A.Runs[I].X2 - A.Runs[I].X1);
end;

function SelfTest: string;

  procedure Check(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;

var
  A, B, C: TWsmRegion;
  TmpRuns: TWsmRuns;
begin
  Result := '';

  A := RectRegion(0, 0, 10, 4);
  B := RectRegion(5, 2, 10, 4);
  Check('площа A', RegionArea(A), 40);
  Check('площа B', RegionArea(B), 40);
  Check('перетин', RegionArea(Combine(A, B, roIntersect)), 10);
  Check('об''єднання', RegionArea(Combine(A, B, roUnion)), 70);
  Check('різниця', RegionArea(Combine(A, B, roDiff)), 30);
  Check('xor', RegionArea(Combine(A, B, roXor)), 60);
  { Тотожність включення-виключення. }
  Check('тотожність',
    RegionArea(Combine(A, B, roUnion)),
    RegionArea(A) + RegionArea(B) - RegionArea(Combine(A, B, roIntersect)));

  { Дотичні відрізки зливаються в один. }
  SetLength(TmpRuns, 2);
  TmpRuns[0].Y := 0; TmpRuns[0].X1 := 0; TmpRuns[0].X2 := 5;
  TmpRuns[1].Y := 0; TmpRuns[1].X1 := 5; TmpRuns[1].X2 := 10;
  C := Normalize(TmpRuns);
  Check('злиття дотичних', Length(C.Runs), 1);
  Check('площа після злиття', RegionArea(C), 10);

  { Порожні операції. }
  Check('перетин з порожнім', RegionArea(Combine(A, EmptyRegion, roIntersect)), 0);
  Check('різниця з порожнім', RegionArea(Combine(A, EmptyRegion, roDiff)), 40);
  Check('об''єднання з порожнім', RegionArea(Combine(A, EmptyRegion, roUnion)), 40);

  { Точки. }
  Check('точка всередині', Ord(ContainsPoint(A, 5, 2)), 1);
  Check('точка поза', Ord(ContainsPoint(A, 15, 2)), 0);
  Check('межа X2 виключна', Ord(ContainsPoint(A, 10, 2)), 0);

  { Зсув. }
  Check('площа після зсуву', RegionArea(OffsetRegion(A, 3, 5)), 40);
  Check('bbox після зсуву X', OffsetRegion(A, 3, 5).BBox.X, 3);
  Check('bbox після зсуву Y', OffsetRegion(A, 3, 5).BBox.Y, 5);

  { Невипукла форма: вікно з вирізаною серединою. }
  C := Combine(RectRegion(0, 0, 10, 10), RectRegion(3, 3, 4, 4), roDiff);
  Check('площа з отвором', RegionArea(C), 100 - 16);
  Check('точка в отворі', Ord(ContainsPoint(C, 4, 4)), 0);
  Check('точка поза отвором', Ord(ContainsPoint(C, 1, 1)), 1);
end;

end.
