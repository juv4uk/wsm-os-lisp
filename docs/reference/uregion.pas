unit uregion;

{ Області відсікання для GUI Lisp-машини — ЄДИНИЙ тип регіону для проєкту.

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  ------------------------------------------------------------------------
  Free Pascal (fpc) у середовищі, де писався цей файл, ВІДСУТНІЙ.
  Логіку продубльовано на Python (region_bridge_ref.py) і прогнано:
  60 перевірок проходять, тобто очікування тестів правильні.
  Перед використанням: fpc -Mobjfpc uregion.pas
  ------------------------------------------------------------------------

  Структура: набір горизонтальних смуг, кожна — діапазон рядків Y1..Y2-1
  зі списком інтервалів X у піввідкритому вигляді [X1, X2).

  Цей модуль замінює тип TRegion з uframebuffer.pas. Щоб заміна була
  справді рівноцінною, тут є все, що вмів старий тип:
    * RegionInit            -> RehionOchystyty / RehionPorozhnii
    * RegionAddSpan         -> RehionDodatyVidrizok
    * RegionContainsPixel   -> RehionMistytPiksel
    * «весь екран»          -> RehionVstanovytyVes
    * читання одного рядка  -> RehionRiadok / RehionOtrymatyRiadok

  ГОЛОВНА ВІДМІННІСТЬ ВІД СТАРОГО КОДУ — ЖОДНОГО ТИХОГО ОБРІЗАННЯ.
  RegionAddSpan у uframebuffer.pas при переповненні повертав False, але
  лишав регіон частково заповненим: вікно вище 64 рядків мовчки
  обрізалося і давало неправильні пікселі. Тут навпаки:
    * функції, що повертають Boolean, при переповненні повертають False
      і НЕ ЗМІНЮЮТЬ регіон (уся робота йде на повній копії, результат
      застосовується лише при успіху);
    * функції алгебри, які не мають каналу Boolean (вони повертають
      TRehion), у разі переповнення повертають ПОРОЖНІЙ регіон і
      встановлюють прапорець RehionOstanniaPomylka = True.

  ВАЖЛИВО ПРО КОПІЮВАННЯ. TRehion містить динамічні масиви, тому
  звичайне присвоєння (B := A) копіює ЛИШЕ ПОСИЛАННЯ: зміна B змінить A.
  Старий TRegion зі статичними масивами копіювався за значенням. Кому
  потрібна семантика «копія за значенням» (як у FBSetClip) — хай кличе
  RehionKopiia.

  Це власна реалізація за описом структури (див. docs/GUI-REGIONS-UK.md).
  Жодного рядка з оригінального коду Apple тут немає: він поширюється за
  Apple Academic License, яка забороняє розповсюдження.

  Еталонна логіка перевірена 14 тестами в docs/reference/region_ref.py.
  Цей модуль — перенесення тієї самої логіки; ті самі тести в region_test.pas. }

{$mode objfpc}{$H+}

interface

const
  { Ліміти структури. Свідомо більші за старі MAX_BANDS = 64 /
    MAX_SPANS = 64 з uframebuffer.pas: 64 смуги обрізали будь-яке вікно,
    вище за 64 рядки, а 64 інтервали в рядку — будь-яку складну фігуру. }
  MAX_SMUG = 4096;         { максимум смуг (діапазонів рядків) у регіоні }
  MAX_INTERVALIV = 512;    { максимум інтервалів X в одній смузі }
  MAX_RIADKIV = 262144;    { максимум рядків, які регіон покриває сумарно }

type
  TInterval = record
    X1, X2: LongInt;              { піввідкритий інтервал [X1, X2) }
  end;

  TSmuga = record
    Y1, Y2: LongInt;              { діапазон рядків: Y1 .. Y2-1 }
    Intervaly: array of TInterval;
  end;

  TRehion = record
    Smuhy: array of TSmuga;       { відсортовані за Y1, не перетинаються }
  end;

  TRect = record
    X1, Y1, X2, Y2: LongInt;
  end;

  TIntervalArray = array of TInterval;
  TLongIntArray = array of LongInt;

var
  { True, якщо остання операція алгебри не змогла вкластися в ліміти.
    У такому разі її результат — порожній регіон, а не обрізаний. }
  RehionOstanniaPomylka: Boolean;

{ Побудова }
function RehionPorozhnii: TRehion;
function RehionPriamokutnyk(X1, Y1, X2, Y2: LongInt): TRehion;
procedure RehionOchystyty(var R: TRehion);
procedure RehionVstanovytyVes(var R: TRehion; X1, Y1, X2, Y2: LongInt);
function RehionDodatyVidrizok(var R: TRehion; Y, X1, X2: LongInt): Boolean;

{ Копіювання }
function RehionKopiia(const R: TRehion): TRehion;

{ Властивості }
function RehionPorozhniiE(const R: TRehion): Boolean;
function RehionPloshcha(const R: TRehion): Int64;
function RehionRamka(const R: TRehion; out B: TRect): Boolean;
function RehionRivni(const A, B: TRehion): Boolean;
function RehionMistytPiksel(const R: TRehion; X, Y: LongInt): Boolean;
function RehionVmistytetsia(const R: TRehion): Boolean;

{ Алгебра }
function RehionObiednannia(const A, B: TRehion): TRehion;
function RehionPeretyn(const A, B: TRehion): TRehion;
function RehionRiznytsia(const A, B: TRehion): TRehion;
function RehionZsunuty(const R: TRehion; DX, DY: LongInt): TRehion;

{ Розгортання у рядки — для малювання }
function RehionKilkyistRiadkiv(const R: TRehion): LongInt;
function RehionRiadok(const R: TRehion; Y: LongInt): TIntervalArray;
function RehionOtrymatyRiadok(const R: TRehion; Y: LongInt;
  var X1, X2: LongInt; out Count: LongInt): Boolean;
function RehionOtrymatyRiadokVsi(const R: TRehion; Y: LongInt;
  out Intervaly: TIntervalArray): LongInt;

implementation

{ ── внутрішнє ─────────────────────────────────────────────────────────── }

{ Сортує, зливає перекриття, викидає порожні. Без цього список росте
  необмежено і малювання деградує. }
function Normalizuvaty(const Source: array of TInterval): TIntervalArray;
var
  I, J, N: LongInt;
  Tmp: TInterval;
begin
  SetLength(Result, 0);
  N := 0;
  for I := 0 to High(Source) do
    if Source[I].X1 < Source[I].X2 then
    begin
      SetLength(Result, N + 1);
      Result[N] := Source[I];
      Inc(N);
    end;

  { сортування вставками — списки короткі, цього досить }
  for I := 1 to N - 1 do
  begin
    Tmp := Result[I];
    J := I - 1;
    while (J >= 0) and (Result[J].X1 > Tmp.X1) do
    begin
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    Result[J + 1] := Tmp;
  end;

  { злиття }
  N := 0;
  for I := 0 to High(Result) do
  begin
    if (N > 0) and (Result[I].X1 <= Result[N - 1].X2) then
    begin
      if Result[I].X2 > Result[N - 1].X2 then
        Result[N - 1].X2 := Result[I].X2;
    end
    else
    begin
      Result[N] := Result[I];
      Inc(N);
    end;
  end;
  SetLength(Result, N);
end;

{ Склеює сусідні Y з однаковими інтервалами. Вікно 1000 рядків мусить
  стати ОДНИМ записом, інакше структура роздувається. }
function Skleity(const R: TRehion): TRehion;
var
  I, N, K: LongInt;
  Same: Boolean;
begin
  SetLength(Result.Smuhy, 0);
  N := 0;
  for I := 0 to High(R.Smuhy) do
  begin
    if Length(R.Smuhy[I].Intervaly) = 0 then
      Continue;
    if (N > 0) and (Result.Smuhy[N - 1].Y2 = R.Smuhy[I].Y1) then
    begin
      Same := Length(Result.Smuhy[N - 1].Intervaly) = Length(R.Smuhy[I].Intervaly);
      if Same then
        for K := 0 to High(R.Smuhy[I].Intervaly) do
          if (Result.Smuhy[N - 1].Intervaly[K].X1 <> R.Smuhy[I].Intervaly[K].X1)
             or (Result.Smuhy[N - 1].Intervaly[K].X2 <> R.Smuhy[I].Intervaly[K].X2) then
          begin
            Same := False;
            Break;
          end;
      if Same then
      begin
        Result.Smuhy[N - 1].Y2 := R.Smuhy[I].Y2;
        Continue;
      end;
    end;
    SetLength(Result.Smuhy, N + 1);
    Result.Smuhy[N] := R.Smuhy[I];
    Inc(N);
  end;
end;

function IntervalyRivni(const A, B: TIntervalArray): Boolean;
var
  I: LongInt;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 0 to High(A) do
    if (A[I].X1 <> B[I].X1) or (A[I].X2 <> B[I].X2) then
      Exit;
  Result := True;
end;

{ Копіює список інтервалів і додає ще один у кінець (ще не нормалізований). }
function Dolyty(const A: TIntervalArray; X1, X2: LongInt): TIntervalArray;
var
  I, N: LongInt;
begin
  N := Length(A);
  SetLength(Result, N + 1);
  for I := 0 to N - 1 do
    Result[I] := A[I];
  Result[N].X1 := X1;
  Result[N].X2 := X2;
end;

function OdynInterval(X1, X2: LongInt): TIntervalArray;
begin
  SetLength(Result, 1);
  Result[0].X1 := X1;
  Result[0].X2 := X2;
end;

function ZrobytySmugu(AY1, AY2: LongInt; const AIv: TIntervalArray): TSmuga;
begin
  Result.Y1 := AY1;
  Result.Y2 := AY2;
  Result.Intervaly := AIv;
end;

{ Повна (глибока) копія. Присвоєння запису копіює лише посилання на
  динамічні масиви, тому для «не змінювати оригінал» потрібна саме вона. }
function HlybokaKopiia(const R: TRehion): TRehion;
var
  I: LongInt;
begin
  SetLength(Result.Smuhy, Length(R.Smuhy));
  for I := 0 to High(R.Smuhy) do
  begin
    Result.Smuhy[I].Y1 := R.Smuhy[I].Y1;
    Result.Smuhy[I].Y2 := R.Smuhy[I].Y2;
    Result.Smuhy[I].Intervaly := Copy(R.Smuhy[I].Intervaly, 0,
      Length(R.Smuhy[I].Intervaly));
  end;
end;

{ Чи вкладається регіон у ліміти. Порожні смуги та вироджені інтервали
  вважаються недопустимими: канонічний регіон їх не містить. }
function Vmistytetsia(const R: TRehion): Boolean;
var
  I, J, Rows: LongInt;
begin
  Result := False;
  if Length(R.Smuhy) > MAX_SMUG then
    Exit;
  Rows := 0;
  for I := 0 to High(R.Smuhy) do
  begin
    if Length(R.Smuhy[I].Intervaly) = 0 then
      Exit;
    if Length(R.Smuhy[I].Intervaly) > MAX_INTERVALIV then
      Exit;
    if R.Smuhy[I].Y2 <= R.Smuhy[I].Y1 then
      Exit;
    Inc(Rows, R.Smuhy[I].Y2 - R.Smuhy[I].Y1);
    if Rows > MAX_RIADKIV then
      Exit;
    for J := 0 to High(R.Smuhy[I].Intervaly) do
      if R.Smuhy[I].Intervaly[J].X1 >= R.Smuhy[I].Intervaly[J].X2 then
        Exit;
  end;
  Result := True;
end;

{ Усі рядки, які згадує хоч одна з двох областей, за зростанням.
  Два курсори замість сортування: області вже відсортовані, а рядків
  буває до MAX_RIADKIV — квадратичне сортування тут неприпустиме. }
function ZibratyRiadky(const A, B: TRehion): TLongIntArray;
var
  IA, IB, YA, YB, N, Y: LongInt;
  DoneA, DoneB: Boolean;
begin
  SetLength(Result, 0);
  N := 0;
  IA := 0;
  IB := 0;
  YA := 0;
  YB := 0;
  DoneA := Length(A.Smuhy) = 0;
  DoneB := Length(B.Smuhy) = 0;
  if not DoneA then
    YA := A.Smuhy[0].Y1;
  if not DoneB then
    YB := B.Smuhy[0].Y1;

  while (not DoneA) or (not DoneB) do
  begin
    if DoneA then
      Y := YB
    else if DoneB then
      Y := YA
    else if YA <= YB then
      Y := YA
    else
      Y := YB;

    if (N = 0) or (Result[N - 1] <> Y) then
    begin
      SetLength(Result, N + 1);
      Result[N] := Y;
      Inc(N);
    end;

    while (not DoneA) and (YA = Y) do
    begin
      if YA + 1 < A.Smuhy[IA].Y2 then
        Inc(YA)
      else
      begin
        Inc(IA);
        if IA > High(A.Smuhy) then
          DoneA := True
        else
          YA := A.Smuhy[IA].Y1;
      end;
    end;

    while (not DoneB) and (YB = Y) do
    begin
      if YB + 1 < B.Smuhy[IB].Y2 then
        Inc(YB)
      else
      begin
        Inc(IB);
        if IB > High(B.Smuhy) then
          DoneB := True
        else
          YB := B.Smuhy[IB].Y1;
      end;
    end;
  end;
end;

function RiadokOb(const R: TRehion; Y: LongInt): TIntervalArray;
var
  I: LongInt;
begin
  SetLength(Result, 0);
  for I := 0 to High(R.Smuhy) do
    if (R.Smuhy[I].Y1 <= Y) and (Y < R.Smuhy[I].Y2) then
      Exit(R.Smuhy[I].Intervaly);
end;

{ Будує регіон із рядків. Повертає False, якщо результат не вклався
  в ліміти — тоді R стає порожнім (виклик бачить помилку за прапорцем). }
function ZRiadkiv(const Riadky: array of LongInt;
  const Dani: array of TIntervalArray; out R: TRehion): Boolean;
var
  I, N: LongInt;
  Temp: TRehion;
  Iv: TIntervalArray;
begin
  Result := False;
  SetLength(Temp.Smuhy, 0);
  N := 0;
  for I := 0 to High(Riadky) do
  begin
    Iv := Normalizuvaty(Dani[I]);
    if Length(Iv) = 0 then
      Continue;
    SetLength(Temp.Smuhy, N + 1);
    Temp.Smuhy[N] := ZrobytySmugu(Riadky[I], Riadky[I] + 1, Iv);
    Inc(N);
  end;
  Temp := Skleity(Temp);
  if not Vmistytetsia(Temp) then
  begin
    R := RehionPorozhnii;
    Exit;
  end;
  R := Temp;
  Result := True;
end;

{ ── публічне ──────────────────────────────────────────────────────────── }

function RehionPorozhnii: TRehion;
begin
  SetLength(Result.Smuhy, 0);
end;

function RehionPriamokutnyk(X1, Y1, X2, Y2: LongInt): TRehion;
begin
  if (X1 >= X2) or (Y1 >= Y2) then
    Exit(RehionPorozhnii);
  SetLength(Result.Smuhy, 1);
  Result.Smuhy[0].Y1 := Y1;
  Result.Smuhy[0].Y2 := Y2;
  SetLength(Result.Smuhy[0].Intervaly, 1);
  Result.Smuhy[0].Intervaly[0].X1 := X1;
  Result.Smuhy[0].Intervaly[0].X2 := X2;
end;

procedure RehionOchystyty(var R: TRehion);
begin
  SetLength(R.Smuhy, 0);
end;

{ Весь екран — це один прямокутник, тобто одна смуга й один інтервал.
  Переповнення тут неможливе за побудовою, тому й немає каналу Boolean. }
procedure RehionVstanovytyVes(var R: TRehion; X1, Y1, X2, Y2: LongInt);
begin
  R := RehionPriamokutnyk(X1, Y1, X2, Y2);
end;

{ Додає горизонтальний відрізок [X1, X2) у рядок Y, зливаючи з сусідніми
  інтервалами та з сусідніми рядками.

  Гарантії:
    * False — ЛИШЕ переповнення лімітів, і тоді R не змінено взагалі;
    * X1 >= X2 — це не помилка, а порожній відрізок: True, без змін;
    * відрізок, який уже покритий, регіон не змінює (True). }
function RehionDodatyVidrizok(var R: TRehion; Y, X1, X2: LongInt): Boolean;
var
  Temp: TRehion;
  Novi: array of TSmuga;
  Stara, Nova: TIntervalArray;
  I, K, B, N: LongInt;
  Vstavleno: Boolean;
begin
  Result := False;
  if X1 >= X2 then
  begin
    Result := True;
    Exit;
  end;

  { уся робота — на глибокій копії; R чіпаємо лише в кінці }
  Temp := HlybokaKopiia(R);

  B := -1;
  for I := 0 to High(Temp.Smuhy) do
    if (Temp.Smuhy[I].Y1 <= Y) and (Y < Temp.Smuhy[I].Y2) then
    begin
      B := I;
      Break;
    end;

  if B < 0 then
  begin
    { рядка немає — вставляємо нову однорядкову смугу за порядком }
    SetLength(Novi, Length(Temp.Smuhy) + 1);
    K := 0;
    Vstavleno := False;
    for I := 0 to High(Temp.Smuhy) do
    begin
      if (not Vstavleno) and (Temp.Smuhy[I].Y1 > Y) then
      begin
        Novi[K] := ZrobytySmugu(Y, Y + 1, Normalizuvaty(OdynInterval(X1, X2)));
        Inc(K);
        Vstavleno := True;
      end;
      Novi[K] := Temp.Smuhy[I];
      Inc(K);
    end;
    if not Vstavleno then
    begin
      Novi[K] := ZrobytySmugu(Y, Y + 1, Normalizuvaty(OdynInterval(X1, X2)));
      Inc(K);
    end;
    SetLength(Novi, K);
  end
  else
  begin
    { рядок є: смуга розпадається на «до рядка», «рядок», «після рядка» }
    Stara := Temp.Smuhy[B].Intervaly;
    Nova := Normalizuvaty(Dolyty(Stara, X1, X2));
    if IntervalyRivni(Stara, Nova) then
    begin
      Result := True;      { цей відрізок уже покритий — нічого не змінюємо }
      Exit;
    end;

    N := Length(Temp.Smuhy);
    SetLength(Novi, N + 2);
    K := 0;
    for I := 0 to B - 1 do
    begin
      Novi[K] := Temp.Smuhy[I];
      Inc(K);
    end;
    if Temp.Smuhy[B].Y1 < Y then
    begin
      { копія, а не посилання: дві смуги не повинні ділити один масив }
      Novi[K] := ZrobytySmugu(Temp.Smuhy[B].Y1, Y,
        Copy(Stara, 0, Length(Stara)));
      Inc(K);
    end;
    Novi[K] := ZrobytySmugu(Y, Y + 1, Nova);
    Inc(K);
    if Y + 1 < Temp.Smuhy[B].Y2 then
    begin
      Novi[K] := ZrobytySmugu(Y + 1, Temp.Smuhy[B].Y2,
        Copy(Stara, 0, Length(Stara)));
      Inc(K);
    end;
    for I := B + 1 to N - 1 do
    begin
      Novi[K] := Temp.Smuhy[I];
      Inc(K);
    end;
    SetLength(Novi, K);
  end;

  SetLength(Temp.Smuhy, Length(Novi));
  for I := 0 to High(Novi) do
    Temp.Smuhy[I] := Novi[I];
  Temp := Skleity(Temp);

  if not Vmistytetsia(Temp) then
    Exit;                  { False: R не змінено }

  R := Temp;
  Result := True;
end;

function RehionKopiia(const R: TRehion): TRehion;
begin
  Result := HlybokaKopiia(R);
end;

function RehionPorozhniiE(const R: TRehion): Boolean;
begin
  Result := Length(R.Smuhy) = 0;
end;

function RehionPloshcha(const R: TRehion): Int64;
var
  I, J: LongInt;
  W: Int64;
begin
  Result := 0;
  for I := 0 to High(R.Smuhy) do
  begin
    W := 0;
    for J := 0 to High(R.Smuhy[I].Intervaly) do
      Inc(W, R.Smuhy[I].Intervaly[J].X2 - R.Smuhy[I].Intervaly[J].X1);
    Inc(Result, W * (R.Smuhy[I].Y2 - R.Smuhy[I].Y1));
  end;
end;

function RehionRamka(const R: TRehion; out B: TRect): Boolean;
var
  I: LongInt;
  Persha: Boolean;
begin
  B.X1 := 0;
  B.Y1 := 0;
  B.X2 := 0;
  B.Y2 := 0;
  Persha := True;
  for I := 0 to High(R.Smuhy) do
  begin
    if Length(R.Smuhy[I].Intervaly) = 0 then
      Continue;
    if Persha then
    begin
      Persha := False;
      B.X1 := R.Smuhy[I].Intervaly[0].X1;
      B.X2 := R.Smuhy[I].Intervaly[High(R.Smuhy[I].Intervaly)].X2;
      B.Y1 := R.Smuhy[I].Y1;
      B.Y2 := R.Smuhy[I].Y2;
      Continue;
    end;
    if R.Smuhy[I].Intervaly[0].X1 < B.X1 then
      B.X1 := R.Smuhy[I].Intervaly[0].X1;
    if R.Smuhy[I].Intervaly[High(R.Smuhy[I].Intervaly)].X2 > B.X2 then
      B.X2 := R.Smuhy[I].Intervaly[High(R.Smuhy[I].Intervaly)].X2;
    if R.Smuhy[I].Y1 < B.Y1 then
      B.Y1 := R.Smuhy[I].Y1;
    if R.Smuhy[I].Y2 > B.Y2 then
      B.Y2 := R.Smuhy[I].Y2;
  end;
  Result := not Persha;
end;

function RehionRivni(const A, B: TRehion): Boolean;
var
  I, J: LongInt;
begin
  Result := False;
  if Length(A.Smuhy) <> Length(B.Smuhy) then
    Exit;
  for I := 0 to High(A.Smuhy) do
  begin
    if (A.Smuhy[I].Y1 <> B.Smuhy[I].Y1) or (A.Smuhy[I].Y2 <> B.Smuhy[I].Y2) then
      Exit;
    if not IntervalyRivni(A.Smuhy[I].Intervaly, B.Smuhy[I].Intervaly) then
      Exit;
  end;
  Result := True;
end;

function RehionMistytPiksel(const R: TRehion; X, Y: LongInt): Boolean;
var
  I, J: LongInt;
begin
  Result := False;
  for I := 0 to High(R.Smuhy) do
    if (R.Smuhy[I].Y1 <= Y) and (Y < R.Smuhy[I].Y2) then
    begin
      for J := 0 to High(R.Smuhy[I].Intervaly) do
        if (R.Smuhy[I].Intervaly[J].X1 <= X)
           and (X < R.Smuhy[I].Intervaly[J].X2) then
        begin
          Result := True;
          Exit;
        end;
      Exit;                 { рядок є, але піксель поза його інтервалами }
    end;
end;

function RehionVmistytetsia(const R: TRehion): Boolean;
begin
  Result := Vmistytetsia(R);
end;

function RehionObiednannia(const A, B: TRehion): TRehion;
var
  Riadky: TLongIntArray;
  Dani: array of TIntervalArray;
  Left, Right: TIntervalArray;
  I, J, K: LongInt;
begin
  RehionOstanniaPomylka := False;
  Riadky := ZibratyRiadky(A, B);
  SetLength(Dani, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(Dani[I], Length(Left) + Length(Right));
    K := 0;
    for J := 0 to High(Left) do
    begin
      Dani[I][K] := Left[J];
      Inc(K);
    end;
    for J := 0 to High(Right) do
    begin
      Dani[I][K] := Right[J];
      Inc(K);
    end;
  end;
  if not ZRiadkiv(Riadky, Dani, Result) then
  begin
    RehionOstanniaPomylka := True;
    Result := RehionPorozhnii;
  end;
end;

function RehionPeretyn(const A, B: TRehion): TRehion;
var
  Riadky: TLongIntArray;
  Dani: array of TIntervalArray;
  Left, Right: TIntervalArray;
  I, P, Q, K: LongInt;
  S1, S2: LongInt;
begin
  RehionOstanniaPomylka := False;
  Riadky := ZibratyRiadky(A, B);
  SetLength(Dani, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(Dani[I], 0);
    P := 0;
    Q := 0;
    K := 0;
    while (P <= High(Left)) and (Q <= High(Right)) do
    begin
      S1 := Left[P].X1;
      if Right[Q].X1 > S1 then
        S1 := Right[Q].X1;
      S2 := Left[P].X2;
      if Right[Q].X2 < S2 then
        S2 := Right[Q].X2;
      if S1 < S2 then
      begin
        SetLength(Dani[I], K + 1);
        Dani[I][K].X1 := S1;
        Dani[I][K].X2 := S2;
        Inc(K);
      end;
      if Left[P].X2 < Right[Q].X2 then
        Inc(P)
      else
        Inc(Q);
    end;
  end;
  if not ZRiadkiv(Riadky, Dani, Result) then
  begin
    RehionOstanniaPomylka := True;
    Result := RehionPorozhnii;
  end;
end;

function RehionRiznytsia(const A, B: TRehion): TRehion;
var
  Riadky: TLongIntArray;
  Dani: array of TIntervalArray;
  Left, Right, OutIv, Pieces, NextPieces: TIntervalArray;
  I, J, M, P, K, N: LongInt;
  S1, S2: LongInt;
begin
  RehionOstanniaPomylka := False;
  Riadky := ZibratyRiadky(A, B);
  SetLength(Dani, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(OutIv, 0);
    K := 0;
    for J := 0 to High(Left) do
    begin
      SetLength(Pieces, 1);
      Pieces[0] := Left[J];
      for M := 0 to High(Right) do
      begin
        SetLength(NextPieces, 0);
        N := 0;
        for P := 0 to High(Pieces) do
        begin
          S1 := Pieces[P].X1;
          S2 := Pieces[P].X2;
          if (Right[M].X2 <= S1) or (Right[M].X1 >= S2) then
          begin
            { шматок не зачеплено }
            SetLength(NextPieces, N + 1);
            NextPieces[N] := Pieces[P];
            Inc(N);
          end
          else
          begin
            if S1 < Right[M].X1 then
            begin
              SetLength(NextPieces, N + 1);
              NextPieces[N].X1 := S1;
              NextPieces[N].X2 := Right[M].X1;
              Inc(N);
            end;
            if Right[M].X2 < S2 then
            begin
              SetLength(NextPieces, N + 1);
              NextPieces[N].X1 := Right[M].X2;
              NextPieces[N].X2 := S2;
              Inc(N);
            end;
          end;
        end;
        Pieces := NextPieces;
      end;
      for P := 0 to High(Pieces) do
      begin
        SetLength(OutIv, K + 1);
        OutIv[K] := Pieces[P];
        Inc(K);
      end;
    end;
    Dani[I] := OutIv;
  end;
  if not ZRiadkiv(Riadky, Dani, Result) then
  begin
    RehionOstanniaPomylka := True;
    Result := RehionPorozhnii;
  end;
end;

function RehionZsunuty(const R: TRehion; DX, DY: LongInt): TRehion;
var
  I, J: LongInt;
  Temp: TRehion;
begin
  RehionOstanniaPomylka := False;
  SetLength(Temp.Smuhy, Length(R.Smuhy));
  for I := 0 to High(R.Smuhy) do
  begin
    Temp.Smuhy[I].Y1 := R.Smuhy[I].Y1 + DY;
    Temp.Smuhy[I].Y2 := R.Smuhy[I].Y2 + DY;
    SetLength(Temp.Smuhy[I].Intervaly, Length(R.Smuhy[I].Intervaly));
    for J := 0 to High(R.Smuhy[I].Intervaly) do
    begin
      Temp.Smuhy[I].Intervaly[J].X1 := R.Smuhy[I].Intervaly[J].X1 + DX;
      Temp.Smuhy[I].Intervaly[J].X2 := R.Smuhy[I].Intervaly[J].X2 + DX;
    end;
  end;
  Temp := Skleity(Temp);
  if not Vmistytetsia(Temp) then
  begin
    RehionOstanniaPomylka := True;
    Result := RehionPorozhnii;
    Exit;
  end;
  Result := Temp;
end;

function RehionKilkyistRiadkiv(const R: TRehion): LongInt;
var
  I: LongInt;
begin
  Result := 0;
  for I := 0 to High(R.Smuhy) do
    Inc(Result, R.Smuhy[I].Y2 - R.Smuhy[I].Y1);
end;

function RehionRiadok(const R: TRehion; Y: LongInt): TIntervalArray;
var
  Iv: TIntervalArray;
begin
  Iv := RiadokOb(R, Y);
  SetLength(Result, Length(Iv));
  if Length(Iv) > 0 then
    Move(Iv[0], Result[0], Length(Iv) * SizeOf(TInterval));
end;

{ Відрізки рядка Y. Через сигнатуру з двома скалярними X1/X2 функція
  віддає ПЕРШИЙ відрізок рядка, а Count — скільки їх усього.
  Повний список — RehionOtrymatyRiadokVsi. }
function RehionOtrymatyRiadok(const R: TRehion; Y: LongInt;
  var X1, X2: LongInt; out Count: LongInt): Boolean;
var
  Iv: TIntervalArray;
begin
  X1 := 0;
  X2 := 0;
  Iv := RiadokOb(R, Y);
  Count := Length(Iv);
  Result := Count > 0;
  if Result then
  begin
    X1 := Iv[0].X1;
    X2 := Iv[0].X2;
  end;
end;

function RehionOtrymatyRiadokVsi(const R: TRehion; Y: LongInt;
  out Intervaly: TIntervalArray): LongInt;
var
  Iv: TIntervalArray;
begin
  Iv := RiadokOb(R, Y);
  SetLength(Intervaly, Length(Iv));
  if Length(Iv) > 0 then
    Move(Iv[0], Intervaly[0], Length(Iv) * SizeOf(TInterval));
  Result := Length(Iv);
end;

initialization
  RehionOstanniaPomylka := False;

end.
