unit Surface;
{ Кадровий буфер і малювання, обмежене регіоном.

  Модуль навмисно не знає нічого про вікна, події чи меню. Він уміє лише
  писати пікселі у лінійний буфер — і робити це тільки там, де регіон
  дозволяє. Саме тому відсікання перекриттів зводиться до одного виклику,
  а не до перевірок у кожному місці малювання.

  Працює з двома форматами: RGB24 (3 байти) і BGRA32 (4 байти). Це те, що
  реально віддає UEFI GOP і що зручно для програмного буфера.

  Реалізація незалежна: жодного рядка з оригінальних джерел Apple. }
{$mode objfpc}{$H+}

interface

uses, SysUtils;
  Region;

type
  TSurface = record
    Base: PByte;          { початок буфера; nil означає «нікуди не малювати» }
    Width: Integer;       { ширина в пікселях }
    Height: Integer;      { висота в пікселях }
    Pitch: Integer;       { байт на один рядок; може бути більше за Width*BPP }
    BytesPerPixel: Integer; { 3 або 4 }
  end;

{ Створює опис поверхні. Нічого не виділяє: буфер дає викликач. }
function InitSurface(Base: Pointer; AWidth, AHeight, APitch, ABytesPerPixel: Integer): TSurface;

{ Чи можна малювати у цю поверхню. }
function IsDrawable(const S: TSurface): Boolean;

{ Один піксель. Поза межами — тихо ігнорується. }
procedure PutPixel(const S: TSurface; X, Y: Integer; Color: LongWord);

{ Читання пікселя. Поза межами повертає 0. }
function GetPixel(const S: TSurface; X, Y: Integer): LongWord;

{ Горизонтальний відрізок [X1, X2) на рядку Y. Це базова операція всього
  малювання: усе інше зводиться до неї. }
procedure FillSpan(const S: TSurface; Y, X1, X2: Integer; Color: LongWord);

{ Заливка прямокутника, обмежена регіоном. Малюються лише ті пікселі, що
  належать і прямокутнику, і регіону. }
procedure FillRectClipped(const S: TSurface; const Clip: TWsmRegion;
  X, Y, W, H: Integer; Color: LongWord);

{ Заливка цілого регіону кольором. }
procedure FillRegion(const S: TSurface; const R: TWsmRegion; Color: LongWord);

{ Символ 8x8 із растрового шрифту, обмежений регіоном.
  Glyph — 8 байтів, молодший біт кожного байта = лівий піксель рядка. }
procedure DrawMono8x8(const S: TSurface; const Clip: TWsmRegion;
  X, Y: Integer; const Glyph: array of Byte; Color: LongWord);

{ Самоперевірка на власному буфері. Порожній рядок означає успіх. }
function SelfTest: string;

implementation

function InitSurface(Base: Pointer; AWidth, AHeight, APitch, ABytesPerPixel: Integer): TSurface;
begin
  Result.Base := PByte(Base);
  Result.Width := AWidth;
  Result.Height := AHeight;
  Result.Pitch := APitch;
  Result.BytesPerPixel := ABytesPerPixel;
  if Result.Pitch <= 0 then
    Result.Pitch := AWidth * ABytesPerPixel;
end;

function IsDrawable(const S: TSurface): Boolean;
begin
  Result := (S.Base <> nil) and (S.Width > 0) and (S.Height > 0) and
            ((S.BytesPerPixel = 3) or (S.BytesPerPixel = 4));
end;

procedure PutPixel(const S: TSurface; X, Y: Integer; Color: LongWord);
var
  P: PByte;
begin
  if not IsDrawable(S) then
    Exit;
  if (X < 0) or (Y < 0) or (X >= S.Width) or (Y >= S.Height) then
    Exit;
  P := S.Base + PtrInt(Y) * S.Pitch + PtrInt(X) * S.BytesPerPixel;
  { Молодший байт кольору — перший у пам'яті. Так однаково працює і для
    RGB24, і для BGRA32; порядок каналів задає той, хто формує Color. }
  P[0] := Byte(Color);
  P[1] := Byte(Color shr 8);
  P[2] := Byte(Color shr 16);
  if S.BytesPerPixel = 4 then
    P[3] := Byte(Color shr 24);
end;

function GetPixel(const S: TSurface; X, Y: Integer): LongWord;
var
  P: PByte;
begin
  Result := 0;
  if not IsDrawable(S) then
    Exit;
  if (X < 0) or (Y < 0) or (X >= S.Width) or (Y >= S.Height) then
    Exit;
  P := S.Base + PtrInt(Y) * S.Pitch + PtrInt(X) * S.BytesPerPixel;
  Result := LongWord(P[0]) or (LongWord(P[1]) shl 8) or (LongWord(P[2]) shl 16);
  if S.BytesPerPixel = 4 then
    Result := Result or (LongWord(P[3]) shl 24);
end;

procedure FillSpan(const S: TSurface; Y, X1, X2: Integer; Color: LongWord);
var
  P: PByte;
  N: Integer;
begin
  if not IsDrawable(S) then
    Exit;
  if (Y < 0) or (Y >= S.Height) then
    Exit;
  if X1 < 0 then X1 := 0;
  if X2 > S.Width then X2 := S.Width;
  if X2 <= X1 then
    Exit;
  P := S.Base + PtrInt(Y) * S.Pitch + PtrInt(X1) * S.BytesPerPixel;
  N := X2 - X1;
  if S.BytesPerPixel = 3 then
  begin
    while N > 0 do
    begin
      P[0] := Byte(Color);
      P[1] := Byte(Color shr 8);
      P[2] := Byte(Color shr 16);
      Inc(P, 3);
      Dec(N);
    end;
  end
  else
  begin
    while N > 0 do
    begin
      P[0] := Byte(Color);
      P[1] := Byte(Color shr 8);
      P[2] := Byte(Color shr 16);
      P[3] := Byte(Color shr 24);
      Inc(P, 4);
      Dec(N);
    end;
  end;
end;

procedure FillRectClipped(const S: TSurface; const Clip: TWsmRegion;
  X, Y, W, H: Integer; Color: LongWord);
var
  I: Integer;
  RunY, X1, X2: Integer;
begin
  if not IsDrawable(S) then
    Exit;
  if (W <= 0) or (H <= 0) or IsEmpty(Clip) then
    Exit;
  { Ідемо по відрізках регіону, а не по рядках прямокутника: регіон уже
    канонічний, тож кожен його відрізок — це максимум, який можна залити. }
  for I := 0 to High(Clip.Runs) do
  begin
    RunY := Clip.Runs[I].Y;
    if (RunY < Y) or (RunY >= Y + H) then
      Continue;
    X1 := Clip.Runs[I].X1;
    if X1 < X then X1 := X;
    X2 := Clip.Runs[I].X2;
    if X2 > X + W then X2 := X + W;
    if X1 < X2 then
      FillSpan(S, RunY, X1, X2, Color);
  end;
end;

procedure FillRegion(const S: TSurface; const R: TWsmRegion; Color: LongWord);
var
  I: Integer;
begin
  if not IsDrawable(S) or IsEmpty(R) then
    Exit;
  for I := 0 to High(R.Runs) do
    FillSpan(S, R.Runs[I].Y, R.Runs[I].X1, R.Runs[I].X2, Color);
end;

procedure DrawMono8x8(const S: TSurface; const Clip: TWsmRegion;
  X, Y: Integer; const Glyph: array of Byte; Color: LongWord);
var
  Row, Col: Integer;
  Bits: Byte;
begin
  if not IsDrawable(S) or IsEmpty(Clip) then
    Exit;
  for Row := 0 to 7 do
  begin
    if Row > High(Glyph) then
      Break;
    Bits := Glyph[Row];
    if Bits = 0 then
      Continue;
    { Піксель за пікселем із перевіркою належності регіону. Для шрифту
      8x8 цього достатньо; збирання суцільних ділянок у відрізки —
      окремий крок оптимізації, коли з'явиться вимірювання. }
    for Col := 0 to 7 do
      if (Bits and (1 shl Col)) <> 0 then
        if ContainsPoint(Clip, X + Col, Y + Row) then
          PutPixel(S, X + Col, Y + Row, Color);
  end;
end;

function SelfTest: string;
var
  Buf: array of Byte;
  S: TSurface;
  Clip: TWsmRegion;
  I: Integer;

  procedure Check(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;

  { Рахує саме ПІКСЕЛІ, а не байти: колір $00FF0000 має лише один
    ненульовий байт із трьох, тож побайтовий підрахунок давав би втричі
    менше. Це вже раз призвело до хибних «провалів» у тесті. }
  function CountPainted: Integer;
  var
    K, P: Integer;
  begin
    Result := 0;
    for K := 0 to S.Width * S.Height - 1 do
    begin
      P := (K div S.Width) * S.Pitch + (K mod S.Width) * S.BytesPerPixel;
      if (Buf[P] <> 0) or (Buf[P + 1] <> 0) or (Buf[P + 2] <> 0) then
        Inc(Result);
    end;
  end;

begin
  Result := '';

  { 8x8 RGB24 = 192 байти. }
  SetLength(Buf, 8 * 8 * 3);
  for I := 0 to High(Buf) do
    Buf[I] := 0;
  S := InitSurface(@Buf[0], 8, 8, 8 * 3, 3);
  Check('поверхня придатна', Ord(IsDrawable(S)), 1);

  FillSpan(S, 0, 0, 8, $00FF0000);
  Check('відрізок на весь рядок', CountPainted, 8);

  { Відсікання поза межами поверхні. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  FillSpan(S, 0, -5, 100, $00FF0000);
  Check('відрізок обрізано по краях', CountPainted, 8);

  { Прямокутник, обмежений регіоном-отвором. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  Clip := RectRegion(2, 2, 4, 4);
  FillRectClipped(S, Clip, 0, 0, 8, 8, $00FF0000);
  Check('заливка крізь регіон', CountPainted, 16);

  { Прямокутник більший за регіон — має лишитись лише регіон. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  FillRectClipped(S, Clip, -10, -10, 100, 100, $00FF0000);
  Check('великий прямокутник', CountPainted, 16);

  { Порожній регіон не малює нічого. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  FillRectClipped(S, EmptyRegion, 0, 0, 8, 8, $00FF0000);
  Check('порожній регіон', CountPainted, 0);

  { Невипукла форма: прямокутник мінус отвір. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  Clip := Combine(RectRegion(0, 0, 8, 8), RectRegion(3, 3, 2, 2), roDiff);
  FillRectClipped(S, Clip, 0, 0, 8, 8, $00FF0000);
  Check('форма з отвором', CountPainted, 64 - 4);

  { Клавіша Y поза поверхнею. }
  for I := 0 to High(Buf) do Buf[I] := 0;
  FillSpan(S, 99, 0, 8, $00FF0000);
  Check('рядок поза поверхнею', CountPainted, 0);
end;

end.
