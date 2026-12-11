unit uregion;

{ Області відсікання для GUI Lisp-машини.

  Структура: набір горизонтальних смуг, кожна — діапазон рядків Y1..Y2-1
  зі списком інтервалів X. Парна кількість координат означає
  «увімкнено / вимкнено».

  Це власна реалізація за описом структури (див. docs/GUI-REGIONS-UK.md).
  Жодного рядка з оригінального коду Apple тут немає: він поширюється за
  Apple Academic License, яка забороняє розповсюдження.

  Еталонна логіка перевірена 14 тестами в docs/reference/region_ref.py.
  Цей модуль — перенесення тієї самої логіки; ті самі тести в region_test.pas. }

{$mode objfpc}{$H+}

interface

type
  TInterval = record
    X1, X2: LongInt;
  end;

  TSmuga = record
    Y1, Y2: LongInt;              { діапазон рядків: Y1 .. Y2-1 }
    Intervaly: array of TInterval;
  end;

  TRehion = record
    Smuhy: array of TSmuga;
  end;

  TRect = record
    X1, Y1, X2, Y2: LongInt;
  end;

  TIntervalArray = array of TInterval;

{ Побудова }
function RehionPorozhnii: TRehion;
function RehionPriamokutnyk(X1, Y1, X2, Y2: LongInt): TRehion;

{ Властивості }
function RehionPorozhniiE(const R: TRehion): Boolean;
function RehionPloshcha(const R: TRehion): Int64;
function RehionRamka(const R: TRehion; out B: TRect): Boolean;
function RehionRivni(const A, B: TRehion): Boolean;

{ Алгебра }
function RehionObiednannia(const A, B: TRehion): TRehion;
function RehionPeretyn(const A, B: TRehion): TRehion;
function RehionRiznytsia(const A, B: TRehion): TRehion;
{ Різниця через прохід по межах: збираємо всі X-межі обох областей,
  і кожен відрізок між сусідніми межами лишаємо тоді й тільки тоді,
  коли він покритий A і НЕ покритий B.

  Це повільніше за злиття списків, але очевидно правильне: у рядку
  буває кілька інтервалів, а не тисячі. }
var
  Riadky: array of LongInt;
  Dani: array of TIntervalArray;
  Left, Right: TIntervalArray;
  Mezhi: array of LongInt;
  I, J, K, M, N, X: LongInt;
  Temp: LongInt;
  VLeft, VRight, VNova: Boolean;

  function Pokrytyi(const Arr: TIntervalArray; XPos: LongInt): Boolean;
  var
    Q: LongInt;
  begin
    Result := False;
    for Q := 0 to High(Arr) do
      if (Arr[Q].X1 <= XPos) and (XPos < Arr[Q].X2) then
        Exit(True);
  end;

begin
  Riadky := ZibratyRiadky(A, B);
  SetLength(Dani, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);

    { усі межі }
    SetLength(Mezhi, 0);
    N := 0;
    for J := 0 to High(Left) do
    begin
      SetLength(Mezhi, N + 2);
      Mezhi[N] := Left[J].X1; Inc(N);
      Mezhi[N] := Left[J].X2; Inc(N);
    end;
    for J := 0 to High(Right) do
    begin
      SetLength(Mezhi, N + 2);
      Mezhi[N] := Right[J].X1; Inc(N);
      Mezhi[N] := Right[J].X2; Inc(N);
    end;

    { сортування меж }
    for J := 1 to N - 1 do
    begin
      Temp := Mezhi[J];
      M := J - 1;
      while (M >= 0) and (Mezhi[M] > Temp) do
      begin
        Mezhi[M + 1] := Mezhi[M];
        Dec(M);
      end;
      Mezhi[M + 1] := Temp;
    end;

    { відрізки між межами }
    SetLength(Dani[I], 0);
    K := 0;
    for J := 0 to N - 2 do
    begin
      X := Mezhi[J];
      if Mezhi[J] = Mezhi[J + 1] then
        Continue;
      VLeft := Pokrytyi(Left, X);
      VRight := Pokrytyi(Right, X);
      VNova := VLeft and not VRight;
      if VNova then
      begin
        { злити з попереднім, якщо стикаються }
        if (K > 0) and (Dani[I][K - 1].X2 = X) then
          Dani[I][K - 1].X2 := Mezhi[J + 1]
        else
        begin
          SetLength(Dani[I], K + 1);
          Dani[I][K].X1 := X;
          Dani[I][K].X2 := Mezhi[J + 1];
          Inc(K);
        end;
      end;
    end;
  end;
  Result := ZRiadkiv(Riadky, Dani);
end;

function RehionZsunuty(const R: TRehion; DX, DY: LongInt): TRehion;

{ Розгортання у рядки — для малювання }
function RehionKilkyistRiadkiv(const R: TRehion): LongInt;
function RehionRiadok(const R: TRehion; Y: LongInt): TIntervalArray;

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

{ Усі рядки, які згадує хоч одна з двох областей, за зростанням. }
function ZibratyRiadky(const A, B: TRehion): array of LongInt;
var
  I, J, N, Y: LongInt;
  Temp: array of LongInt;

  procedure Doday(Riadok: LongInt);
  var
    K: LongInt;
  begin
    for K := 0 to N - 1 do
      if Temp[K] = Riadok then
        Exit;
    SetLength(Temp, N + 1);
    Temp[N] := Riadok;
    Inc(N);
  end;

begin
  SetLength(Temp, 0);
  N := 0;
  for I := 0 to High(A.Smuhy) do
    for Y := A.Smuhy[I].Y1 to A.Smuhy[I].Y2 - 1 do
      Doday(Y);
  for J := 0 to High(B.Smuhy) do
    for Y := B.Smuhy[J].Y1 to B.Smuhy[J].Y2 - 1 do
      Doday(Y);
  { сортування }
  for I := 1 to N - 1 do
  begin
    Y := Temp[I];
    J := I - 1;
    while (J >= 0) and (Temp[J] > Y) do
    begin
      Temp[J + 1] := Temp[J];
      Dec(J);
    end;
    Temp[J + 1] := Y;
  end;
  Result := Temp;
end;

function RiadokOb(R: TRehion; Y: LongInt): TIntervalArray;
var
  I: LongInt;
begin
  SetLength(Result, 0);
  for I := 0 to High(R.Smuhy) do
    if (R.Smuhy[I].Y1 <= Y) and (Y < R.Smuhy[I].Y2) then
      Exit(R.Smuhy[I].Intervaly);
end;

function ZRiadkiv(const Riadky: array of LongInt;
  const Danі: array of TIntervalArray): TRehion;
var
  I: LongInt;
begin
  SetLength(Result.Smuhy, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Result.Smuhy[I].Y1 := Riadky[I];
    Result.Smuhy[I].Y2 := Riadky[I] + 1;
    Result.Smuhy[I].Intervaly := Normalizuvaty(Danі[I]);
  end;
  Result := Skleity(Result);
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
  I, J: LongInt;
begin
  Result := not RehionPorozhniiE(R);
  if not Result then
    Exit;
  B.X1 := R.Smuhy[0].Intervaly[0].X1;
  B.X2 := R.Smuhy[0].Intervaly[High(R.Smuhy[0].Intervaly)].X2;
  B.Y1 := R.Smuhy[0].Y1;
  B.Y2 := R.Smuhy[High(R.Smuhy)].Y2;
  for I := 0 to High(R.Smuhy) do
  begin
    if R.Smuhy[I].Intervaly[0].X1 < B.X1 then
      B.X1 := R.Smuhy[I].Intervaly[0].X1;
    if R.Smuhy[I].Intervaly[High(R.Smuhy[I].Intervaly)].X2 > B.X2 then
      B.X2 := R.Smuhy[I].Intervaly[High(R.Smuhy[I].Intervaly)].X2;
    if R.Smuhy[I].Y1 < B.Y1 then
      B.Y1 := R.Smuhy[I].Y1;
    if R.Smuhy[I].Y2 > B.Y2 then
      B.Y2 := R.Smuhy[I].Y2;
  end;
end;

function RehionRivni(const A, B: TRehion): Boolean;
var
  I, J: LongInt;
begin
  if Length(A.Smuhy) <> Length(B.Smuhy) then
    Exit(False);
  for I := 0 to High(A.Smuhy) do
  begin
    if (A.Smuhy[I].Y1 <> B.Smuhy[I].Y1) or (A.Smuhy[I].Y2 <> B.Smuhy[I].Y2) then
      Exit(False);
    if Length(A.Smuhy[I].Intervaly) <> Length(B.Smuhy[I].Intervaly) then
      Exit(False);
    for J := 0 to High(A.Smuhy[I].Intervaly) do
      if (A.Smuhy[I].Intervaly[J].X1 <> B.Smuhy[I].Intervaly[J].X1)
         or (A.Smuhy[I].Intervaly[J].X2 <> B.Smuhy[I].Intervaly[J].X2) then
        Exit(False);
  end;
  Result := True;
end;

function RehionObiednannia(const A, B: TRehion): TRehion;
var
  Riadky: array of LongInt;
  Danі: array of TIntervalArray;
  Left, Right: TIntervalArray;
  I, J, K: LongInt;
begin
  Riadky := ZibratyRiadky(A, B);
  SetLength(Danі, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(Danі[I], Length(Left) + Length(Right));
    K := 0;
    for J := 0 to High(Left) do
    begin
      Danі[I][K] := Left[J];
      Inc(K);
    end;
    for J := 0 to High(Right) do
    begin
      Danі[I][K] := Right[J];
      Inc(K);
    end;
  end;
  Result := ZRiadkiv(Riadky, Danі);
end;

function RehionPeretyn(const A, B: TRehion): TRehion;
var
  Riadky: array of LongInt;
  Danі: array of TIntervalArray;
  Left, Right: TIntervalArray;
  I, P, Q, K: LongInt;
  S1, S2: LongInt;
begin
  Riadky := ZibratyRiadky(A, B);
  SetLength(Danі, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(Danі[I], 0);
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
        SetLength(Danі[I], K + 1);
        Danі[I][K].X1 := S1;
        Danі[I][K].X2 := S2;
        Inc(K);
      end;
      if Left[P].X2 < Right[Q].X2 then
        Inc(P)
      else
        Inc(Q);
    end;
  end;
  Result := ZRiadkiv(Riadky, Danі);
end;

function RehionRiznytsia(const A, B: TRehion): TRehion;
var
  Riadky: array of LongInt;
  Danі: array of TIntervalArray;
  Left, Right, Pieces: TIntervalArray;
  I, J, K, M, P: LongInt;
  S1, S2: LongInt;
  Cut: Boolean;
begin
  Riadky := ZibratyRiadky(A, B);
  SetLength(Danі, Length(Riadky));
  for I := 0 to High(Riadky) do
  begin
    Left := RiadokOb(A, Riadky[I]);
    Right := RiadokOb(B, Riadky[I]);
    SetLength(Danі[I], 0);
    K := 0;
    for J := 0 to High(Left) do
    begin
      SetLength(Pieces, 1);
      Pieces[0] := Left[J];
      for M := 0 to High(Right) do
      begin
        SetLength(Danі[I], K);   { тимчасово, щоб мати буфер }
        SetLength(Pieces, Length(Pieces));
        P := 0;
        while P <= High(Pieces) do
        begin
          S1 := Pieces[P].X1;
          S2 := Pieces[P].X2;
          Cut := False;
          if (Right[M].X2 <= S1) or (Right[M].X1 >= S2) then
            Inc(P)
          else
          begin
            Cut := True;
            { ліва частина лишається, права стає новим шматком }
            if S1 < Right[M].X1 then
            begin
              Pieces[P].X2 := Right[M].X1;
              if Right[M].X2 < S2 then
              begin
                SetLength(Pieces, Length(Pieces) + 1);
                Pieces[High(Pieces)].X1 := Right[M].X2;
                Pieces[High(Pieces)].X2 := S2;
              end;
              Inc(P);
            end
            else if Right[M].X2 < S2 then
            begin
              Pieces[P].X1 := Right[M].X2;
              Inc(P);
            end
            else
            begin
              Pieces[P] := Pieces[High(Pieces)];
              SetLength(Pieces, Length(Pieces) - 1);
            end;
          end;
          if not Cut then
            Continue;
        end;
      end;
      for M := 0 to High(Pieces) do
      begin
        SetLength(Danі[I], K + 1);
        Danі[I][K] := Pieces[M];
        Inc(K);
      end;
    end;
  end;
  Result := ZRiadkiv(Riadky, Danі);
end;

function RehionZsunuty(const R: TRehion; DX, DY: LongInt): TRehion;
var
  I, J: LongInt;
begin
  SetLength(Result.Smuhy, Length(R.Smuhy));
  for I := 0 to High(R.Smuhy) do
  begin
    Result.Smuhy[I].Y1 := R.Smuhy[I].Y1 + DY;
    Result.Smuhy[I].Y2 := R.Smuhy[I].Y2 + DY;
    SetLength(Result.Smuhy[I].Intervaly, Length(R.Smuhy[I].Intervaly));
    for J := 0 to High(R.Smuhy[I].Intervaly) do
    begin
      Result.Smuhy[I].Intervaly[J].X1 := R.Smuhy[I].Intervaly[J].X1 + DX;
      Result.Smuhy[I].Intervaly[J].X2 := R.Smuhy[I].Intervaly[J].X2 + DX;
    end;
  end;
  Result := Skleity(Result);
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
begin
  Result := RiadokOb(R, Y);
end;

end.
