program windows_test;
{ ===========================================================================
  windows_test.pas -- ті самі тести, що й у windows_ref.py, але на Pascal.

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  У цьому середовищі компілятора Free Pascal (fpc) немає, тому ні unit
  uwindows, ні цю програму не скомпільовано й не запущено. Логіка тестів
  дзеркалить windows_ref.py, який прогнано: 13/13 PASS.

  Запуск (коли fpc є, разом з uregion.pas в тому самому каталозі):
      fpc windows_test.pas && ./windows_test
  Друкує "PASS <назва>" на кожен тест, у кінці "N tests passed".
  Код виходу 1, якщо хоч один тест упав.
  =========================================================================== }

{$mode objfpc}{$H+}

uses
  SysUtils, uregion, uwindows;

type
  TTestProc = procedure;

var
  Failures: Integer;
  TotalTests: Integer;

{ --------------------------------------------------------------------------
  Дрібні помічники
  -------------------------------------------------------------------------- }

{ Гарантує: якщо умова хибна -- лічить помилку й друкує причину. }
procedure Check(Cond: Boolean; const Msg: string);
begin
  if not Cond then
  begin
    Inc(Failures);
    WriteLn('  причина: ', Msg);
  end;
end;

{ Гарантує: запускає тест і друкує PASS, якщо за час тесту не додалося помилок. }
procedure RunTest(const Name: string; Proc: TTestProc);
var
  Before: Integer;
begin
  Before := Failures;
  Inc(TotalTests);
  Proc;
  if Failures = Before then
    WriteLn('PASS ', Name)
  else
    WriteLn('FAIL ', Name);
end;

{ Гарантує: площа області дорівнює Expected. }
procedure CheckPloshcha(const R: TRehion; Expected: Int64; const What: string);
begin
  Check(RehionPloshcha(R) = Expected,
    What + ': площа ' + IntToStr(RehionPloshcha(R)) +
    ', очікували ' + IntToStr(Expected));
end;

{ Гарантує: рамка (bbox) області дорівнює заданій. }
procedure CheckRamka(const R: TRehion; X1, Y1, X2, Y2: LongInt; const What: string);
var
  B: TRect;
begin
  if not RehionRamka(R, B) then
  begin
    Check(False, What + ': область порожня, рамки немає');
    Exit;
  end;
  Check((B.X1 = X1) and (B.Y1 = Y1) and (B.X2 = X2) and (B.Y2 = Y2),
    What + ': рамка (' + IntToStr(B.X1) + ',' + IntToStr(B.Y1) + ',' +
    IntToStr(B.X2) + ',' + IntToStr(B.Y2) + '), очікували (' +
    IntToStr(X1) + ',' + IntToStr(Y1) + ',' + IntToStr(X2) + ',' +
    IntToStr(Y2) + ')');
end;

{ Гарантує: у рядку Y рівно Count інтервалів, перший починається з X1. }
procedure CheckRiadok(const R: TRehion; Y: LongInt; Count: Integer;
  X1: LongInt; const What: string);
var
  Riad: TIntervalArray;
begin
  Riad := RehionRiadok(R, Y);
  Check(Length(Riad) = Count,
    What + ': у рядку ' + IntToStr(Y) + ' ' + IntToStr(Length(Riad)) +
    ' інтервалів, очікували ' + IntToStr(Count));
  if (Length(Riad) > 0) and (Count > 0) then
    Check(Riad[0].X1 = X1,
      What + ': рядок ' + IntToStr(Y) + ' починається з ' + IntToStr(Riad[0].X1) +
      ', очікували ' + IntToStr(X1));
end;

{ Гарантує: масив id з відкритого масиву. }
function Idy(const A: array of LongInt): TIdMasyv;
var
  I: LongInt;
begin
  SetLength(Result, Length(A));
  for I := 0 to High(A) do
    Result[I] := A[I];
end;

{ Гарантує: True, якщо масиви id однакові. }
function PoradokRivnyi(const A, B: TIdMasyv): Boolean;
var
  I: LongInt;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
  Result := True;
end;

{ --------------------------------------------------------------------------
  Тести (нумерація й назви збігаються з windows_ref.py)
  -------------------------------------------------------------------------- }

{ 1. Одне вікно: видимий регіон дорівнює його прямокутнику. }
procedure Test01;
var
  M: TMenedzherVikon;
  Vis, Ozhydane, D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 10, 10, 110, 60);
  Vis := VydymaOblast(M, 1);
  Ozhydane := RehionPriamokutnyk(10, 10, 110, 60);
  Check(RehionRivni(Vis, Ozhydane), 'видимий регіон не дорівнює прямокутнику');
  CheckPloshcha(Vis, 100 * 50, 'одне вікно');
  CheckRamka(Vis, 10, 10, 110, 60, 'одне вікно');
  { усе видно -- отже й усе треба намалювати }
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 5000, 'первинне малювання');
end;

{ 2. Вікно повністю закрите іншим: видимий регіон порожній. }
procedure Test02;
var
  M: TMenedzherVikon;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 0, 0, 100, 100);
  Check(RehionPorozhniiE(VydymaOblast(M, 1)), 'нижнє мусить бути невидиме');
  CheckPloshcha(VydymaOblast(M, 1), 0, 'повністю закрите');
  CheckPloshcha(VydymaOblast(M, 2), 10000, 'верхнє');
  { нижнє втратило всю площу -- мусить стерти її; верхнє мусить намалювати себе }
  CheckPloshcha(ViknoZabratyBrudne(M, 1), 10000, 'оновлення закритого');
  CheckPloshcha(ViknoZabratyBrudne(M, 2), 10000, 'оновлення верхнього');
end;

{ 3. Часткове перекриття: видимий регіон = площа мінус перекриття. }
procedure Test03;
var
  M: TMenedzherVikon;
  Vis: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);       { 10000 }
  ViknoDodaty(M, 2, 50, 50, 150, 150);     { перекриває 50x50 = 2500 }
  Vis := VydymaOblast(M, 1);
  CheckPloshcha(Vis, 10000 - 2500, 'часткове перекриття');
  CheckRamka(Vis, 0, 0, 100, 100, 'часткове перекриття');
  CheckRiadok(Vis, 49, 1, 0, 'рядок вище перекриття');
  CheckRiadok(Vis, 50, 1, 0, 'рядок у перекритті');
end;

{ 4. Три вікна в стосі: середнє бачить лише те, що не закрито верхнім. }
procedure Test04;
var
  M: TMenedzherVikon;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 10, 10, 60, 60);       { 2500 }
  ViknoDodaty(M, 3, 40, 40, 90, 90);       { 2500, перетин із 2 -- 400 }
  Check(PoradokRivnyi(ViknoPoradok(M), Idy([1, 2, 3])), 'порядок стосу');
  { середнє: 2500 - 400 }
  CheckPloshcha(VydymaOblast(M, 2), 2100, 'середнє вікно');
  { нижнє: 10000 - (2500 + 2500 - 400), перетин рахуємо ОДИН раз }
  CheckPloshcha(VydymaOblast(M, 1), 5400, 'нижнє вікно');
end;

{ 5. raise_window міняє видимі регіони нижніх вікон. }
procedure Test05;
var
  M: TMenedzherVikon;
  D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 20, 20, 60, 60);       { 1600 }
  D := ViknoZabratyBrudne(M, 1);           { первинне малювання вже сталося }
  D := ViknoZabratyBrudne(M, 2);
  CheckPloshcha(VydymaOblast(M, 1), 10000 - 1600, 'до підняття');
  Check(ViknoPidniato(M, 1), 'підняття мусило вдатися');
  Check(PoradokRivnyi(ViknoPoradok(M), Idy([2, 1])), 'порядок після підняття');
  CheckPloshcha(VydymaOblast(M, 1), 10000, 'підняте вікно');
  CheckPloshcha(VydymaOblast(M, 2), 0, 'закрите вікно');
  { підняте вікно мусило отримати в Brudnyi те, що відкрилося: 1600 }
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 1600, 'оновлення піднятого');
  { а те, що закрилося на нижньому, -- теж 1600 }
  D := ViknoZabratyBrudne(M, 2);
  CheckPloshcha(D, 1600, 'оновлення закритого');
end;

{ 6. move_window інвалідує і стару, і нову позицію. }
procedure Test06;
var
  M, M2: TMenedzherVikon;
  D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 10, 10);
  D := ViknoZabratyBrudne(M, 1);
  Check(ViknoPerehnuty(M, 1, 50, 50, 60, 60), 'пересування мусило вдатися');
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 200, 'стара й нова позиція');   { 100 (було) + 100 (стало) }
  CheckRamka(D, 0, 0, 60, 60, 'стара й нова позиція');

  { і коли рухається вікно над іншим -- постраждале нижнє теж інвалідується }
  M2 := MenedzherNovyi;
  ViknoDodaty(M2, 10, 0, 0, 100, 100);
  ViknoDodaty(M2, 11, 0, 0, 50, 50);
  D := ViknoZabratyBrudne(M2, 10);
  D := ViknoZabratyBrudne(M2, 11);
  Check(ViknoPerehnuty(M2, 11, 50, 0, 100, 50), 'пересування верхнього');
  { нижнє: смуга x=0..50 відкрилась, смуга x=50..100 закрилась --
    разом 50*50 + 50*50 = 5000 (рядки нижче y=50 не змінилися) }
  D := ViknoZabratyBrudne(M2, 10);
  CheckPloshcha(D, 5000, 'постраждале нижнє');

  { 6b. Перекриття старої й нової рамки не можна залишати чистим:
    локальний вміст рухомого вікна в цій зоні теж змінив екранні координати. }
  ViknoDodaty(M, 20, 0, 0, 10, 10);
  D := ViknoZabratyBrudne(M, 20);
  Check(ViknoPerehnuty(M, 20, 5, 0, 15, 10), 'пересування з перекриттям');
  D := ViknoZabratyBrudne(M, 20);
  CheckPloshcha(D, 150, 'об''єднання старої й нової рамок з перекриттям');
  CheckRamka(D, 0, 0, 15, 10, 'об''єднання рамок з перекриттям');
end;

{ 7. invalidate двічі -- регіон оновлення об'єднується, не замінюється. }
procedure Test07;
var
  M: TMenedzherVikon;
  D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  D := ViknoZabratyBrudne(M, 1);
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(0, 0, 10, 10));
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 100, 'перша інвалідація');
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(0, 0, 10, 10));
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(10, 0, 20, 10));  { сусідня }
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 200, 'об''єднання двох ділянок');
  { те саме з перекриттям: площа не меншає і не подвоюється }
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(0, 0, 10, 10));
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(5, 5, 15, 15));
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 100 + 100 - 25, 'об''єднання з перекриттям');
end;

{ 8. take_dirty очищає регіон: другий виклик порожній. }
procedure Test08;
var
  M: TMenedzherVikon;
  D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 10, 10);
  ViknoInvaliduvaty(M, 1, RehionPriamokutnyk(0, 0, 5, 5));
  D := ViknoZabratyBrudne(M, 1);
  Check(RehionPloshcha(D) > 0, 'перший виклик мусить щось віддати');
  Check(RehionPorozhniiE(ViknoZabratyBrudne(M, 1)), 'другий виклик порожній');
  Check(RehionPorozhniiE(ViknoBrudne(M, 1)), 'Brudnyi мусить лишитися порожнім');
end;

{ 9. Перетягування: begin_drag -> drag_to -> end_drag не ламає z-order. }
procedure Test09;
var
  M: TMenedzherVikon;
  PoradokDo: TIdMasyv;
  S: TStanVikna;
  B: TRect;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 0, 0, 50, 50);
  PoradokDo := ViknoPoradok(M);
  Check(ViknoPochatyPereTiahuvannia(M, 1), 'початок перетягування');
  Check(ViknoStan(M, 1, S) and (S = svPereTiahuvannia), 'стан мусить бути dragging');
  Check(ViknoPereTiahnutyDo(M, 1, 200, 200, 300, 300), 'крок перетягування 1');
  Check(ViknoPereTiahnutyDo(M, 1, 10, 10, 60, 60), 'крок перетягування 2');
  Check(ViknoZakinchytyPereTiahuvannia(M, 1), 'кінець перетягування');
  Check(ViknoStan(M, 1, S) and (S = svNormalnyi), 'стан мусить бути normal');
  Check(PoradokRivnyi(ViknoPoradok(M), PoradokDo), 'порядок стосу зламався');
  Check(ViknoRamka(M, 1, B) and (B.X1 = 10) and (B.Y1 = 10) and
        (B.X2 = 60) and (B.Y2 = 60), 'кадр після перетягування');
  { верхнє вікно й далі вище: воно повністю видиме, нижнє -- ні }
  CheckPloshcha(VydymaOblast(M, 2), 2500, 'верхнє після перетягування');
  CheckPloshcha(VydymaOblast(M, 1), 2500 - 1600, 'нижнє після перетягування');
  { drag_to без початку -- не помилка стану, а відмова }
  Check(not ViknoPereTiahnutyDo(M, 1, 0, 0, 5, 5), 'drag_to без begin_drag');
  Check(not ViknoZakinchytyPereTiahuvannia(M, 1), 'end_drag без begin_drag');
end;

{ 10. Пересування вікна за межі екрана не ламає обчислення регіонів. }
procedure Test10;
var
  M: TMenedzherVikon;
  Vis, D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, -50, -50, 50, 50);     { частково за лівим верхом }
  CheckPloshcha(VydymaOblast(M, 1), 10000 - 2500, 'перекриття за рогом');
  { зовсім за екран -- нижнє знову видно повністю }
  Check(ViknoPerehnuty(M, 2, -1000, -1000, -900, -900), 'за екран');
  CheckPloshcha(VydymaOblast(M, 1), 10000, 'нижнє після виходу за екран');
  CheckPloshcha(VydymaOblast(M, 2), 10000, 'верхнє за екраном');
  { і саме вікно за екраном: регіони лишаються скінченними }
  Check(ViknoPerehnuty(M, 1, -500, -500, -400, -400), 'нижнє за екран');
  Vis := VydymaOblast(M, 1);
  CheckPloshcha(Vis, 10000, 'видима область за екраном');
  CheckRamka(Vis, -500, -500, -400, -400, 'видима область за екраном');
  D := ViknoZabratyBrudne(M, 1);
  Check(RehionPloshcha(D) > 0, 'оновлення після виходу за екран');
end;

{ 11. Вікно, підняте на верх, має видимий регіон = власний прямокутник. }
procedure Test11;
var
  M: TMenedzherVikon;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 0, 0, 50, 50);
  Check(ViknoPidniato(M, 1), 'підняття');
  Check(RehionRivni(VydymaOblast(M, 1), RehionPriamokutnyk(0, 0, 100, 100)),
    'підняте вікно мусить бути видиме цілком');
  Check((ViknoZOrder(M, 1) = 1) and (ViknoZOrder(M, 2) = 0), 'ZOrder після підняття');
end;

{ 12. Приховане вікно не закриває нижніх і саме невидиме. }
procedure Test12;
var
  M: TMenedzherVikon;
  D: TRehion;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 100, 100);
  ViknoDodaty(M, 2, 0, 0, 50, 50);
  D := ViknoZabratyBrudne(M, 1);           { первинне малювання }
  Check(ViknoVstanovytyVydymist(M, 2, False), 'приховування');
  Check(RehionPorozhniiE(VydymaOblast(M, 2)), 'приховане мусить бути невидиме');
  CheckPloshcha(VydymaOblast(M, 1), 10000, 'нижнє після приховування');
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 2500, 'площа під прихованим відкрилась');
  Check(ViknoVstanovytyVydymist(M, 2, True), 'показ');
  CheckPloshcha(VydymaOblast(M, 1), 10000 - 2500, 'нижнє після показу');
  D := ViknoZabratyBrudne(M, 1);
  CheckPloshcha(D, 2500, 'і цю саму площу закрили');
end;

{ 13. Невідомий id: жодна операція не падає, регіон порожній. }
procedure Test13;
var
  M: TMenedzherVikon;
begin
  M := MenedzherNovyi;
  ViknoDodaty(M, 1, 0, 0, 10, 10);
  Check(not ViknoMaie(M, 99), 'невідомого вікна немає');
  Check(RehionPorozhniiE(VydymaOblast(M, 99)), 'порожня видима область');
  Check(RehionPorozhniiE(ViknoZabratyBrudne(M, 99)), 'порожній Brudnyi');
  Check(not ViknoPerehnuty(M, 99, 0, 0, 5, 5), 'пересування невідомого');
  Check(not ViknoPidniato(M, 99), 'підняття невідомого');
  Check(not ViknoInvaliduvaty(M, 99, RehionPriamokutnyk(0, 0, 5, 5)),
    'інвалідація невідомого');
  Check(not ViknoPochatyPereTiahuvannia(M, 99), 'перетягування невідомого');
  Check(not ViknoZniaty(M, 99), 'видалення невідомого');
  Check(not ViknoDodaty(M, 1, 0, 0, 1, 1), 'повторний id');
  Check(PoradokRivnyi(ViknoPoradok(M), Idy([1])), 'список не зіпсовано');
end;

{ --------------------------------------------------------------------------
  Головний блок
  -------------------------------------------------------------------------- }

begin
  Failures := 0;
  TotalTests := 0;

  RunTest('test_01_one_window_visible_equals_frame', @Test01);
  RunTest('test_02_fully_covered_window_is_empty', @Test02);
  RunTest('test_03_partial_overlap_area', @Test03);
  RunTest('test_04_three_windows_middle_sees_rest', @Test04);
  RunTest('test_05_raise_changes_lower_visible_regions', @Test05);
  RunTest('test_06_move_invalidates_old_and_new', @Test06);
  RunTest('test_07_invalidate_unions_not_replaces', @Test07);
  RunTest('test_08_take_dirty_clears', @Test08);
  RunTest('test_09_drag_keeps_z_order', @Test09);
  RunTest('test_10_offscreen_move_is_safe', @Test10);
  RunTest('test_11_raised_window_sees_whole_frame', @Test11);
  RunTest('test_12_hidden_window_does_not_occlude', @Test12);
  RunTest('test_13_unknown_id_is_safe', @Test13);

  WriteLn;
  if Failures = 0 then
  begin
    WriteLn(TotalTests, ' tests passed');
    Halt(0);
  end
  else
  begin
    WriteLn(Failures, ' checks failed in ', TotalTests, ' tests');
    Halt(1);
  end;
end.
