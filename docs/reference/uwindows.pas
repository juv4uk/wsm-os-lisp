unit uwindows;

{ Шар вікон із відсіканням перекриттів для GUI Lisp-машини.

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  У цьому середовищі компілятора Free Pascal (fpc) немає, тому цей модуль не
  скомпільовано й не запущено. Логіка — перенесення windows_ref.py, який
  прогнано: 13/13 PASS. Тести в windows_test.pas дзеркалять той самий набір.

  МОДЕЛЬ. Вікна лежать стосом: більший ZOrder = вище. Вікно малює лише те,
  що реально видно, — власний прямокутник мінус усі ВИДИМІ вікна з більшим
  ZOrder. Коли щось змінюється (пересування, підняття, поява, зникнення),
  кожне постраждале вікно отримує в Brudnyi різницю: площу, яка перестала
  бути видимою, плюс площу, яка видимою стала.

  Це власна реалізація за описом структури. Жодного рядка з оригінального
  коду Apple тут немає: він поширюється за Apple Academic License, яка
  забороняє розповсюдження.

  ЗАЛЕЖНІСТЬ. Області вже реалізовані в uregion (docs/reference/uregion.pas,
  14 тестів). Цей модуль їх НЕ переписує — тільки викликає. }

{$mode objfpc}{$H+}

interface

uses
  uregion;

type
  { Стан вікна. Перетягування — стан САМОГО вікна, а не окремий механізм
    у циклі подій. }
  TStanVikna = (svNormalnyi, svPereTiahuvannia);

  { Одне вікно.
    Гарантує: Ramka — прямокутник у пікселях (X2/Y2 за межею), ZOrder
    більший за ZOrder усіх вікон під ним, Brudnyi — область, яку треба
    перемалювати (може лежати й ПОЗА поточною Ramka: там вікно було раніше). }
  TVikno = record
    Id: LongInt;
    Ramka: TRect;
    ZOrder: LongInt;
    Vydyme: Boolean;
    Brudnyi: TRehion;
    Stan: TStanVikna;
    RamkaNaPochatok: TRect;   { Ramka на момент PochatyPereTiahuvannia }
  end;

  TViknaMasyv = array of TVikno;
  TIdMasyv = array of LongInt;

  { Список вікон, відсортований за ZOrder (індекс 0 — найнижче).
    Гарантує: після будь-якої зміни ZOrder вікон — це 0..n-1 без дір і без
    повторів, а Vikna відсортовані за зростанням ZOrder. }
  TMenedzherVikon = record
    Vikna: TViknaMasyv;
  end;

{ ── створення ─────────────────────────────────────────────────────────── }

{ Гарантує: порожній менеджер без вікон. }
function MenedzherNovyi: TMenedzherVikon;

{ ── операції ──────────────────────────────────────────────────────────── }

{ Гарантує: вікно додано НА ВЕРХ стосу, його Brudnyi = видима область (для
  нового верхнього вікна — весь прямокутник); вікна під ним отримали в
  Brudnyi площу, яку нове вікно закрило. Повторний Id — нічого не робить,
  повертає False. }
function ViknoDodaty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;

{ Гарантує: вікно прибрано; вікна під ним отримали в Brudnyi площу, яка
  відкрилася. Невідомий Id — False. }
function ViknoZniaty(var M: TMenedzherVikon; Id: LongInt): Boolean;

{ Гарантує: вікно пересунуто; постраждалі нижні вікна отримали зміну
  видимості, а саме рухоме вікно — усю нову видиму область (бо його локальний
  вміст тепер відображається в інших екранних координатах). ZOrder не змінюється.
  Той самий прямокутник — no-op (True). Невідомий Id — False. }
function ViknoPerehnuty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;

{ Гарантує: вікно на верху стосу; решта зберігає взаємний порядок;
  постраждалі отримали Brudnyi. Вікно, що вже на верху, — no-op (True). }
function ViknoPidniato(var M: TMenedzherVikon; Id: LongInt): Boolean;

{ Гарантує: приховане вікно не закриває інших і саме невидиме; постраждалі
  отримали Brudnyi. Невідомий Id — False. }
function ViknoVstanovytyVydymist(var M: TMenedzherVikon; Id: LongInt;
  Znachennia: Boolean): Boolean;

{ Гарантує: R ДОДАНО до Brudnyi (об'єднання, не заміна). Невідомий Id — False. }
function ViknoInvaliduvaty(var M: TMenedzherVikon; Id: LongInt;
  const R: TRehion): Boolean;

{ Гарантує: повертає Brudnyi і лишає вікно з ПОРОЖНІМ Brudnyi. }
function ViknoZabratyBrudne(var M: TMenedzherVikon; Id: LongInt): TRehion;

{ ── перетягування ─────────────────────────────────────────────────────── }

{ Гарантує: стан svPereTiahuvannia; Ramka на цей момент збережено в
  RamkaNaPochatok. ZOrder не чіпаємо. Невідомий Id — False. }
function ViknoPochatyPereTiahuvannia(var M: TMenedzherVikon; Id: LongInt): Boolean;

{ Гарантує: якщо вікно в стані svPereTiahuvannia — пересунуто (як
  ViknoPerehnuty). У стані svNormalnyi — нічого не робить і повертає False:
  перетягування без початку вважаємо помилкою виклику. }
function ViknoPereTiahnutyDo(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;

{ Гарантує: стан svNormalnyi; Ramka лишається там, куди дотягнули; ZOrder не
  змінюється. Не в svPereTiahuvannia — False. }
function ViknoZakinchytyPereTiahuvannia(var M: TMenedzherVikon; Id: LongInt): Boolean;

{ ── запити ────────────────────────────────────────────────────────────── }

{ Гарантує: область вікна, яку реально видно, — прямокутник мінус усі ВИДИМІ
  вікна з більшим ZOrder. Приховане або невідоме вікно — порожня область. }
function VydymaOblast(const M: TMenedzherVikon; Id: LongInt): TRehion;

{ Гарантує: True тоді й тільки тоді, коли вікно з таким Id існує. }
function ViknoMaie(const M: TMenedzherVikon; Id: LongInt): Boolean;

{ Гарантує: індекс вікна у списку, або -1, якщо такого немає. }
function ViknoIndex(const M: TMenedzherVikon; Id: LongInt): LongInt;

{ Гарантує: id вікон від найнижчого до найвищого. }
function ViknoPoradok(const M: TMenedzherVikon): TIdMasyv;

{ Гарантує: Ramka вікна; False, якщо вікна немає. }
function ViknoRamka(const M: TMenedzherVikon; Id: LongInt; out R: TRect): Boolean;

{ Гарантує: прапорець видимості; False, якщо вікна немає. }
function ViknoVydyme(const M: TMenedzherVikon; Id: LongInt;
  out Znachennia: Boolean): Boolean;

{ Гарантує: стан вікна; False, якщо вікна немає. }
function ViknoStan(const M: TMenedzherVikon; Id: LongInt;
  out S: TStanVikna): Boolean;

{ Гарантує: ZOrder вікна, або -1, якщо вікна немає. }
function ViknoZOrder(const M: TMenedzherVikon; Id: LongInt): LongInt;

{ Гарантує: поточний Brudnyi БЕЗ очищення (для перевірок). }
function ViknoBrudne(const M: TMenedzherVikon; Id: LongInt): TRehion;

implementation

type
  { Знімок видимої області одного вікна «до зміни». Ключ — Id, а не індекс:
    підняття вікна переставляє елементи списку, індекси зсуваються. }
  TVydymaZapys = record
    Id: LongInt;
    Obl: TRehion;
  end;

  TVydymiMasyv = array of TVydymaZapys;

{ Гарантує: ZOrder = індекс у списку (0..n-1), без дір і повторів. }
procedure Perenomeruvaty(var M: TMenedzherVikon);
var
  I: LongInt;
begin
  for I := 0 to High(M.Vikna) do
    M.Vikna[I].ZOrder := I;
end;

{ Гарантує: знімок видимих областей УСІХ вікон до зміни. }
procedure ZberegtyVydymi(const M: TMenedzherVikon; out Zap: TVydymiMasyv);
var
  I: LongInt;
begin
  SetLength(Zap, Length(M.Vikna));
  for I := 0 to High(M.Vikna) do
  begin
    Zap[I].Id := M.Vikna[I].Id;
    Zap[I].Obl := VydymaOblast(M, M.Vikna[I].Id);
  end;
end;

{ Гарантує: область вікна Id зі знімка, або порожня, якщо його там не було. }
function VzialtyZapys(const Zap: TVydymiMasyv; Id: LongInt): TRehion;
var
  I: LongInt;
begin
  for I := 0 to High(Zap) do
    if Zap[I].Id = Id then
      Exit(Zap[I].Obl);
  Result := RehionPorozhnii;
end;

{ Гарантує: кожне вікно, чия видима область змінилася, отримало в Brudnyi
  СИМЕТРИЧНУ РІЗНИЦЮ старої й нової області.

  Обидві половини потрібні: те, що закрилося (вікно там було — треба стерти),
  і те, що відкрилося (там тепер видно вікно — треба намалювати). Але саме
  різниця, а не об'єднання: площа, яка була й лишилася видимою, вже
  намальована, і перемальовувати її марно. Тому вікно, яке повністю закрите
  і до, і після, не отримує нічого. }
procedure NanesityPoshkodzhennia(var M: TMenedzherVikon;
  const Pered: TVydymiMasyv);
var
  I: LongInt;
  Bulo, Pislia, Delta: TRehion;
begin
  for I := 0 to High(M.Vikna) do
  begin
    Pislia := VydymaOblast(M, M.Vikna[I].Id);
    Bulo := VzialtyZapys(Pered, M.Vikna[I].Id);
    Delta := RehionObiednannia(RehionRiznytsia(Bulo, Pislia),
                               RehionRiznytsia(Pislia, Bulo));
    if not RehionPorozhniiE(Delta) then
      M.Vikna[I].Brudnyi := RehionObiednannia(M.Vikna[I].Brudnyi, Delta);
  end;
end;

{ ── публічне ──────────────────────────────────────────────────────────── }

function MenedzherNovyi: TMenedzherVikon;
begin
  SetLength(Result.Vikna, 0);
end;

function ViknoIndex(const M: TMenedzherVikon; Id: LongInt): LongInt;
var
  I: LongInt;
begin
  for I := 0 to High(M.Vikna) do
    if M.Vikna[I].Id = Id then
      Exit(I);
  Result := -1;
end;

function ViknoMaie(const M: TMenedzherVikon; Id: LongInt): Boolean;
begin
  Result := ViknoIndex(M, Id) >= 0;
end;

function ViknoPoradok(const M: TMenedzherVikon): TIdMasyv;
var
  I: LongInt;
begin
  SetLength(Result, Length(M.Vikna));
  for I := 0 to High(M.Vikna) do
    Result[I] := M.Vikna[I].Id;
end;

function VydymaOblast(const M: TMenedzherVikon; Id: LongInt): TRehion;
var
  I, K, Z: LongInt;
  Reg, Nad: TRehion;
begin
  K := ViknoIndex(M, Id);
  if K < 0 then
    Exit(RehionPorozhnii);
  if not M.Vikna[K].Vydyme then
    Exit(RehionPorozhnii);

  Z := M.Vikna[K].ZOrder;
  Reg := RehionPriamokutnyk(M.Vikna[K].Ramka.X1, M.Vikna[K].Ramka.Y1,
                            M.Vikna[K].Ramka.X2, M.Vikna[K].Ramka.Y2);
  for I := 0 to High(M.Vikna) do
  begin
    if RehionPorozhniiE(Reg) then
      Break;
    if (M.Vikna[I].ZOrder > Z) and M.Vikna[I].Vydyme then
    begin
      Nad := RehionPriamokutnyk(M.Vikna[I].Ramka.X1, M.Vikna[I].Ramka.Y1,
                                M.Vikna[I].Ramka.X2, M.Vikna[I].Ramka.Y2);
      Reg := RehionRiznytsia(Reg, Nad);
    end;
  end;
  Result := Reg;
end;

function ViknoDodaty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;
var
  N: LongInt;
  Pered: TVydymiMasyv;
begin
  if ViknoIndex(M, Id) >= 0 then
    Exit(False);
  ZberegtyVydymi(M, Pered);
  N := Length(M.Vikna);
  SetLength(M.Vikna, N + 1);
  M.Vikna[N].Id := Id;
  M.Vikna[N].Ramka.X1 := X1;
  M.Vikna[N].Ramka.Y1 := Y1;
  M.Vikna[N].Ramka.X2 := X2;
  M.Vikna[N].Ramka.Y2 := Y2;
  M.Vikna[N].ZOrder := N;
  M.Vikna[N].Vydyme := True;
  M.Vikna[N].Brudnyi := RehionPorozhnii;
  M.Vikna[N].Stan := svNormalnyi;
  M.Vikna[N].RamkaNaPochatok := M.Vikna[N].Ramka;
  Perenomeruvaty(M);
  { нове вікно на верху: йому дістанеться весь прямокутник, а вікнам під ним —
    смуга, яку воно закрило }
  NanesityPoshkodzhennia(M, Pered);
  Result := True;
end;

function ViknoZniaty(var M: TMenedzherVikon; Id: LongInt): Boolean;
var
  I, N: LongInt;
  Pered: TVydymiMasyv;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  ZberegtyVydymi(M, Pered);
  for N := I to High(M.Vikna) - 1 do
    M.Vikna[N] := M.Vikna[N + 1];
  SetLength(M.Vikna, Length(M.Vikna) - 1);
  Perenomeruvaty(M);
  NanesityPoshkodzhennia(M, Pered);
  Result := True;
end;

function ViknoPerehnuty(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;
var
  I: LongInt;
  Pered: TVydymiMasyv;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  if (M.Vikna[I].Ramka.X1 = X1) and (M.Vikna[I].Ramka.Y1 = Y1) and
     (M.Vikna[I].Ramka.X2 = X2) and (M.Vikna[I].Ramka.Y2 = Y2) then
    Exit(True);   { нічого не зрушило — Brudnyi не чіпаємо }

  ZberegtyVydymi(M, Pered);
  M.Vikna[I].Ramka.X1 := X1;
  M.Vikna[I].Ramka.Y1 := Y1;
  M.Vikna[I].Ramka.X2 := X2;
  M.Vikna[I].Ramka.Y2 := Y2;
  NanesityPoshkodzhennia(M, Pered);
  { У рухомого вікна переписався mapping локальних пікселів на екран.
    Навіть перетин старої й нової видимих областей має новий вміст, тому
    повністю позначаємо нову видиму частину самого рухомого вікна. }
  M.Vikna[I].Brudnyi := RehionObiednannia(
    M.Vikna[I].Brudnyi, VydymaOblast(M, Id));
  Result := True;
end;

function ViknoPidniato(var M: TMenedzherVikon; Id: LongInt): Boolean;
var
  I, N: LongInt;
  Pered: TVydymiMasyv;
  Tmp: TVikno;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  if I = High(M.Vikna) then
    Exit(True);   { уже на верху }

  ZberegtyVydymi(M, Pered);
  Tmp := M.Vikna[I];
  for N := I to High(M.Vikna) - 1 do
    M.Vikna[N] := M.Vikna[N + 1];
  M.Vikna[High(M.Vikna)] := Tmp;
  Perenomeruvaty(M);
  NanesityPoshkodzhennia(M, Pered);
  Result := True;
end;

function ViknoVstanovytyVydymist(var M: TMenedzherVikon; Id: LongInt;
  Znachennia: Boolean): Boolean;
var
  I: LongInt;
  Pered: TVydymiMasyv;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  if M.Vikna[I].Vydyme = Znachennia then
    Exit(True);

  ZberegtyVydymi(M, Pered);
  M.Vikna[I].Vydyme := Znachennia;
  NanesityPoshkodzhennia(M, Pered);
  Result := True;
end;

function ViknoInvaliduvaty(var M: TMenedzherVikon; Id: LongInt;
  const R: TRehion): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  M.Vikna[I].Brudnyi := RehionObiednannia(M.Vikna[I].Brudnyi, R);
  Result := True;
end;

function ViknoZabratyBrudne(var M: TMenedzherVikon; Id: LongInt): TRehion;
var
  I: LongInt;
begin
  Result := RehionPorozhnii;
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit;
  Result := M.Vikna[I].Brudnyi;
  M.Vikna[I].Brudnyi := RehionPorozhnii;
end;

function ViknoBrudne(const M: TMenedzherVikon; Id: LongInt): TRehion;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(RehionPorozhnii);
  Result := M.Vikna[I].Brudnyi;
end;

function ViknoPochatyPereTiahuvannia(var M: TMenedzherVikon; Id: LongInt): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  M.Vikna[I].Stan := svPereTiahuvannia;
  M.Vikna[I].RamkaNaPochatok := M.Vikna[I].Ramka;
  Result := True;
end;

function ViknoPereTiahnutyDo(var M: TMenedzherVikon; Id, X1, Y1, X2, Y2: LongInt): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  if M.Vikna[I].Stan <> svPereTiahuvannia then
    Exit(False);
  Result := ViknoPerehnuty(M, Id, X1, Y1, X2, Y2);
end;

function ViknoZakinchytyPereTiahuvannia(var M: TMenedzherVikon; Id: LongInt): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(False);
  if M.Vikna[I].Stan <> svPereTiahuvannia then
    Exit(False);
  M.Vikna[I].Stan := svNormalnyi;
  Result := True;
end;

function ViknoRamka(const M: TMenedzherVikon; Id: LongInt; out R: TRect): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
  begin
    R.X1 := 0; R.Y1 := 0; R.X2 := 0; R.Y2 := 0;
    Exit(False);
  end;
  R := M.Vikna[I].Ramka;
  Result := True;
end;

function ViknoVydyme(const M: TMenedzherVikon; Id: LongInt;
  out Znachennia: Boolean): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
  begin
    Znachennia := False;
    Exit(False);
  end;
  Znachennia := M.Vikna[I].Vydyme;
  Result := True;
end;

function ViknoStan(const M: TMenedzherVikon; Id: LongInt;
  out S: TStanVikna): Boolean;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
  begin
    S := svNormalnyi;
    Exit(False);
  end;
  S := M.Vikna[I].Stan;
  Result := True;
end;

function ViknoZOrder(const M: TMenedzherVikon; Id: LongInt): LongInt;
var
  I: LongInt;
begin
  I := ViknoIndex(M, Id);
  if I < 0 then
    Exit(-1);
  Result := M.Vikna[I].ZOrder;
end;

end.
