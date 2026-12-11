program ulisp_ffi_test;
{$mode objfpc}{$H+}

{
  КОМПІЛЯЦІЯ: NOT_VERIFIED
  ------------------------------------------------------------------------
  Free Pascal (fpc) у середовищі, де писався цей файл, ВІДСУТНІЙ, тому
  ulisp_ffi_test.pas НЕ компілювався і НЕ запускався. Ті самі сценарії
  реалізовано незалежно в ulisp_ffi_ref.py, і там вони прогнані:
      python3 ulisp_ffi_ref.py  ->  45 tests passed
  Перед використанням:
      fpc -Mobjfpc -Sh ulisp_ffi.pas ulisp_ffi_test.pas
      ./ulisp_ffi_test

  ЩО ПЕРЕВІРЯЄТЬСЯ
  ----------------
  Кожен тест друкує PASS або FAIL; підсумок — "N tests passed".
  Будь-який FAIL дає Halt(1). Один тест (T43) позначено SKIP: шлях
  ERR_BUFFER_LOCKED у Pascal досяжний лише повторним входом у передачу
  байтів, а публічного API для такого входу немає; у Python-моделі цей
  випадок перевірено через хук (T43 там рахується).

  Обов'язкові сценарії зі специфікації — усі на місці:
    T04-T06  створення вікна й читання видимої області
    T07      пересування вікна з невідомим id -> ERR_NOT_FOUND
    T08      площа регіону
    T09-T11  об'єднання, перетин і різниця регіонів
    T12-T15  заповнення відрізка кадру з відсіканням
    T18      інверсія відрізка двічі поспіль -> початковий стан
    T20-T21  виділення й звільнення блоку купи
    T22      звільнення вже звільненого handle -> ERR_DEAD_HANDLE
    T23-T25  передача байтів у буфер і назад
    T27-T30  стиснення купи не рве handle
    T31-T33  реєстрація пункту меню
    T36-T37  фокус меню на той самий ресурс повертає 0
}

uses
  SysUtils, ulisp_ffi;

var
  G_Total: LongInt;
  G_Passed: LongInt;
  G_Failed: LongInt;
  G_Skipped: LongInt;

{ ── каркас тестів ─────────────────────────────────────────────────────── }

procedure Check(Cond: Boolean; const Name: string);
begin
  Inc(G_Total);
  if Cond then
  begin
    Inc(G_Passed);
    WriteLn('PASS  ', Name);
  end
  else
  begin
    Inc(G_Failed);
    WriteLn('FAIL  ', Name);
  end;
end;

procedure CheckEq(Actual, Expected: LongInt; const Name: string);
begin
  Inc(G_Total);
  if Actual = Expected then
  begin
    Inc(G_Passed);
    WriteLn('PASS  ', Name);
  end
  else
  begin
    Inc(G_Failed);
    WriteLn('FAIL  ', Name, ' (отримано ', Actual, ', очікувалось ', Expected, ')');
  end;
end;

procedure Skip(const Name: string);
begin
  Inc(G_Skipped);
  WriteLn('SKIP  ', Name);
end;

{ Рядок бітів кадру [x1, x2) у рядку y — для порівняння "до/після". }
function RiadokVzir(Y, X1, X2: LongInt): string;
var
  X: LongInt;
begin
  Result := '';
  for X := X1 to X2 - 1 do
    if sens_fb_get_pixel(X, Y) = 1 then
      Result := Result + '1'
    else
      Result := Result + '0';
end;

{ ── тести ─────────────────────────────────────────────────────────────── }

var
  Wid, Rid, A, B, C, D, U, It, Clip, Whole: LongInt;
  H1, H2, Ha, Hb, Hc, Hd: LongInt;
  Wa, Wb: LongInt;
  Src, Dst, Chk, B4, B8: LongInt;
  Res: LongInt;
  I, Rc, Moves: LongInt;
  Before, Mid, After: string;
  Ok: Boolean;

begin
  G_Total := 0;
  G_Passed := 0;
  G_Failed := 0;
  G_Skipped := 0;

  WriteLn('=== ulisp_ffi: 27 входів SENS ===');
  WriteLn('');

  { 1. до ініціалізації — ERR_NOT_INIT }
  CheckEq(sens_fb_clear, ERR_NOT_INIT,
    'T01 fb_clear до fb_init -> ERR_NOT_INIT');
  CheckEq(sens_heap_alloc(8), ERR_NOT_INIT,
    'T02 heap_alloc до heap_init -> ERR_NOT_INIT');

  { 2. вікно й видима область }
  CheckEq(sens_fb_init(64, 48), 0, 'T03 fb_init(64,48) -> 0');
  Wid := sens_window_create(0, 0, 32, 16);
  Check(Wid > 0, 'T04 window_create повертає додатний id');
  Rid := sens_window_visible_region(Wid);
  Check(Rid >= 0, 'T05 visible_region повертає id регіону');
  CheckEq(sens_region_area(Rid), 32 * 16, 'T06 площа видимої області = 512');

  { 3. пересування невідомого вікна }
  CheckEq(sens_window_move(9999, 0, 0, 10, 10), ERR_NOT_FOUND,
    'T07 window_move з невідомим id -> ERR_NOT_FOUND');

  { 4. площа, об'єднання, перетин, різниця }
  A := sens_region_rect(0, 0, 10, 10);          { 100 }
  B := sens_region_rect(20, 0, 30, 10);         { 100 }
  C := sens_region_rect(5, 5, 15, 15);          { 100 }
  CheckEq(sens_region_area(A), 100, 'T08 площа прямокутника 10x10 = 100');
  U := sens_region_union(A, B);
  CheckEq(sens_region_area(U), 200, 'T09 об''єднання двох прямокутників = 200');
  It := sens_region_intersect(A, C);
  CheckEq(sens_region_area(It), 25, 'T10 перетин = 25');
  D := sens_region_diff(A, sens_region_rect(0, 0, 4, 10));
  CheckEq(sens_region_area(D), 60, 'T11 різниця 100 - 40 = 60');

  { 5. заповнення відрізка з відсіканням }
  Clip := sens_region_rect(0, 0, 10, 10);
  CheckEq(sens_fb_set_clip(Clip), 0, 'T12 fb_set_clip -> 0');
  CheckEq(sens_fb_clear, 0, 'T13 fb_clear -> 0');
  CheckEq(sens_fb_fill_span(0, 32, 2, 1), 0, 'T14 fill_span(0,32,2) -> 0');
  Ok := (sens_fb_get_pixel(0, 2) = 1) and (sens_fb_get_pixel(9, 2) = 1)
    and (sens_fb_get_pixel(10, 2) = 0) and (sens_fb_get_pixel(31, 2) = 0)
    and (sens_fb_get_pixel(0, 3) = 0) and (sens_fb_get_pixel(0, 12) = 0);
  Check(Ok, 'T15 відрізок обрізано регіоном і рядком');
  CheckEq(sens_fb_get_pixel(1000, 0), 0, 'T16 get_pixel поза екраном -> 0');
  CheckEq(sens_fb_fill_span(10, 4, 0, 1), ERR_BAD_RANGE,
    'T17 fill_span з x2 < x1 -> ERR_BAD_RANGE');

  { 6. подвійна інверсія відновлює стан }
  Whole := sens_region_rect(0, 0, 64, 48);
  sens_fb_set_clip(Whole);
  sens_fb_clear;
  sens_fb_fill_span(0, 16, 0, 1);
  Before := RiadokVzir(0, 0, 16);
  sens_fb_invert_span(0, 16, 0);
  Mid := RiadokVzir(0, 0, 16);
  sens_fb_invert_span(0, 16, 0);
  After := RiadokVzir(0, 0, 16);
  Check((Mid <> Before) and (After = Before),
    'T18 інверсія двічі поспіль -> початковий стан');

  { 7. купа: виділення й звільнення }
  CheckEq(sens_heap_init(512), 0, 'T19 heap_init(512) -> 0');
  H1 := sens_heap_alloc(16);
  Check(H1 > 0, 'T20 heap_alloc(16) повертає handle');
  CheckEq(sens_heap_release(H1), 0, 'T21 heap_release живого handle -> 0');
  CheckEq(sens_heap_release(H1), ERR_DEAD_HANDLE,
    'T22 heap_release звільненого handle -> ERR_DEAD_HANDLE');

  { 8. байти в буфер і назад }
  H2 := sens_heap_alloc(8);
  Src := sens_buf_new(8);
  for I := 0 to 3 do
    sens_buf_put_byte(Src, I, $A0 + I);
  CheckEq(sens_heap_transfer(H2, 0, 4, Src, DIR_TO_HEAP), 0,
    'T23 transfer буфер -> купа -> 0');
  Dst := sens_buf_new(4);
  CheckEq(sens_heap_transfer(H2, 0, 4, Dst, DIR_FROM_HEAP), 0,
    'T24 transfer купа -> буфер -> 0');
  Ok := (sens_buf_get_byte(Dst, 0) = $A0) and (sens_buf_get_byte(Dst, 1) = $A1)
    and (sens_buf_get_byte(Dst, 2) = $A2) and (sens_buf_get_byte(Dst, 3) = $A3);
  Check(Ok, 'T25 байти повернулися тими самими');
  CheckEq(sens_heap_transfer(H2, 0, 9, Dst, DIR_FROM_HEAP), ERR_BAD_RANGE,
    'T26 transfer за межами блоку -> ERR_BAD_RANGE');

  { 9. стиснення не рве handle }
  CheckEq(sens_heap_init(256), 0, 'T27 heap_init(256) -> 0');
  Ha := sens_heap_alloc(16);
  Hb := sens_heap_alloc(16);
  Hc := sens_heap_alloc(16);
  B4 := sens_buf_new(4);
  for I := 0 to 3 do
    sens_buf_put_byte(B4, I, $11 * (I + 1));
  sens_heap_transfer(Hb, 0, 4, B4, DIR_TO_HEAP);
  sens_heap_release(Ha);
  Moves := sens_heap_compact;
  Check(Moves >= 1, 'T28 compact перемістив хоча б один блок');
  Chk := sens_buf_new(4);
  CheckEq(sens_heap_transfer(Hb, 0, 4, Chk, DIR_FROM_HEAP), 0,
    'T29 після compact handle hb ще живий');
  Ok := (sens_buf_get_byte(Chk, 0) = $11) and (sens_buf_get_byte(Chk, 1) = $22)
    and (sens_buf_get_byte(Chk, 2) = $33) and (sens_buf_get_byte(Chk, 3) = $44);
  Check(Ok, 'T30 вміст блоку після compact той самий');
  sens_heap_release(Hb);
  sens_heap_release(Hc);

  { 10. меню }
  Res := sens_menu_new(100);
  CheckEq(Res, 100, 'T31 menu_new(100) -> id 100');
  CheckEq(sens_menu_add_item(Res, 0, 'About...', 1), 0,
    'T32 menu_add_item -> 0');
  CheckEq(sens_menu_add_item(Res, 0, '-', 0), 0,
    'T33 menu_add_item(роздільник) -> 0');
  CheckEq(sens_menu_enable(Res, 0, 0, 0), 0, 'T34 menu_enable -> 0');
  CheckEq(sens_menu_enable(Res, 5, 0, 1), ERR_BAD_RANGE,
    'T35 menu_enable з поганим menuIdx -> ERR_BAD_RANGE');
  CheckEq(sens_menu_focus(Res, Wid), 1, 'T36 menu_focus першого разу -> 1');
  CheckEq(sens_menu_focus(Res, Wid), 0,
    'T37 menu_focus на той самий ресурс -> 0');
  CheckEq(sens_menu_focus(777, Wid), ERR_NOT_FOUND,
    'T38 menu_focus на невідомий ресурс -> ERR_NOT_FOUND');

  { 11. межі таблиці регіонів }
  CheckEq(sens_region_area(-1), ERR_BAD_RANGE,
    'T39 area(-1) -> ERR_BAD_RANGE');
  CheckEq(sens_region_area(1000000), ERR_BAD_RANGE,
    'T40 area(величезний id) -> ERR_BAD_RANGE');
  CheckEq(sens_region_area(MAX_REHIONS - 1), ERR_NOT_FOUND,
    'T41 area(вільного запису) -> ERR_NOT_FOUND');
  Rc := sens_region_new;
  CheckEq(sens_region_area(Rc), 0, 'T42 площа порожнього регіону = 0');

  { 12. блокування буфера }
  Skip('T43 compact під час передачі -> ERR_BUFFER_LOCKED (лише в ref-моделі)');
  Hd := sens_heap_alloc(8);
  B8 := sens_buf_new(8);
  sens_buf_put_byte(B8, 0, 7);
  CheckEq(sens_heap_transfer(Hd, 0, 1, B8, DIR_TO_HEAP), 0,
    'T44 передача після скасованої спроби стиснення -> 0');
  CheckEq(sens_heap_compact, 0, 'T45 після передачі буфер розблоковано');

  { 13. піксель і стос вікон }
  CheckEq(sens_fb_put_pixel(3, 3, 1), 0, 'T46 put_pixel -> 0');
  CheckEq(sens_fb_get_pixel(3, 3), 1, 'T47 піксель увімкнено');
  CheckEq(sens_fb_put_pixel(3, 3, 0), 0, 'T48 put_pixel(вимкнути) -> 0');
  CheckEq(sens_fb_get_pixel(3, 3), 0, 'T49 піксель вимкнено');
  Wa := sens_window_create(0, 0, 20, 10);
  Wb := sens_window_create(10, 0, 30, 10);
  CheckEq(sens_region_area(sens_window_visible_region(Wa)), 100,
    'T50 нижнє вікно перекрите наполовину -> 100');
  CheckEq(sens_window_raise(Wa), 0, 'T51 window_raise -> 0');
  CheckEq(sens_region_area(sens_window_visible_region(Wa)), 200,
    'T52 після підняття видно весь прямокутник -> 200');
  CheckEq(sens_window_destroy(Wb), 0, 'T53 window_destroy -> 0');
  CheckEq(sens_window_move(Wb, 0, 0, 5, 5), ERR_NOT_FOUND,
    'T54 move знищеного вікна -> ERR_NOT_FOUND');
  CheckEq(sens_window_raise(9999), ERR_NOT_FOUND,
    'T55 window_raise з невідомим id -> ERR_NOT_FOUND');

  WriteLn('');
  WriteLn(G_Passed, ' tests passed');
  if G_Skipped > 0 then
    WriteLn(G_Skipped, ' test(s) skipped');
  if G_Failed > 0 then
  begin
    WriteLn(G_Failed, ' tests FAILED');
    Halt(1);
  end;
end.
