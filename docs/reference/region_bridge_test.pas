program region_bridge_test;

{ Тести «мосту»: TRehion із uregion.pas мусить бути повноцінною заміною
  TRegion із uframebuffer.pas — і НЕ ОБРІЗАТИ ТИХО.

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  ------------------------------------------------------------------------
  Free Pascal (fpc) у середовищі, де писався цей файл, ВІДСУТНІЙ.
  Уся логіка продубльована в region_bridge_ref.py, який прогнано:
  ті самі очікування проходять, отже цифри в тестах правильні.
  Перший прогін у CI — і є справжня перевірка.
  ------------------------------------------------------------------------

  Запуск: fpc -Mobjfpc region_bridge_test.pas && ./region_bridge_test }

{$mode objfpc}{$H+}

uses
  SysUtils, uregion;

var
  Failures: LongInt = 0;
  Total: LongInt = 0;

procedure Check(const Name: string; Condition: Boolean);
begin
  Inc(Total);
  if Condition then
    WriteLn('PASS ', Name)
  else
  begin
    WriteLn('FAIL ', Name);
    Inc(Failures);
  end;
end;

{ Скільки відрізків у рядку Y. }
function SpanCount(const R: TRehion; Y: LongInt): LongInt;
var
  X1, X2: LongInt;
begin
  RehionOtrymatyRiadok(R, Y, X1, X2, Result);
end;

var
  A, B, C, R, Snapshot: TRehion;
  Rc: TRect;
  Spans: TIntervalArray;
  I, N, X1, X2: LongInt;
  Before: Int64;
  Ok: Boolean;
begin
  WriteLn('--- TRehion як єдиний тип регіону ---');

  { 1. Регіон на 100 рядків: стара стеля була 64 смуги / 64 рядки. }
  A := RehionPriamokutnyk(0, 0, 10, 100);
  Check('big_100_rows_area', RehionPloshcha(A) = 1000);
  Check('big_100_rows_one_band', Length(A.Smuhy) = 1);
  Check('big_100_rows_rowcount', RehionKilkyistRiadkiv(A) = 100);
  Check('big_100_rows_pixels',
    RehionMistytPiksel(A, 0, 0) and RehionMistytPiksel(A, 9, 99)
    and (not RehionMistytPiksel(A, 10, 0))
    and (not RehionMistytPiksel(A, 0, 100)));

  { 2. 100 РІЗНИХ смуг — більше за стару стелю MAX_BANDS = 64. }
  R := RehionPorozhnii;
  Ok := True;
  for I := 0 to 99 do
    if not RehionDodatyVidrizok(R, I, 0, I + 1) then
      Ok := False;
  Check('many_bands_100_ok', Ok);
  Check('many_bands_100_count', Length(R.Smuhy) = 100);
  Check('many_bands_100_area', RehionPloshcha(R) = 5050);

  { 3. Переповнення: False і регіон НЕ змінено (ні площа, ні вміст). }
  R := RehionPorozhnii;
  Ok := True;
  for I := 0 to MAX_INTERVALIV - 1 do
    if not RehionDodatyVidrizok(R, 5, I * 2, I * 2 + 1) then
      Ok := False;
  Check('span_fill_ok', Ok);
  Check('span_fill_count', SpanCount(R, 5) = MAX_INTERVALIV);
  Before := RehionPloshcha(R);
  Snapshot := RehionKopiia(R);
  Ok := RehionDodatyVidrizok(R, 5, MAX_INTERVALIV * 2, MAX_INTERVALIV * 2 + 1);
  Check('overflow_returns_false', not Ok);
  Check('overflow_area_unchanged', RehionPloshcha(R) = Before);
  Check('overflow_region_identical', RehionRivni(R, Snapshot));
  Check('overflow_pixel_absent',
    not RehionMistytPiksel(R, MAX_INTERVALIV * 2, 5));

  { 4. Суміжні відрізки зливаються в один. }
  R := RehionPorozhnii;
  Ok := RehionDodatyVidrizok(R, 0, 0, 5);
  Ok := RehionDodatyVidrizok(R, 0, 5, 10) and Ok;
  Check('adjacent_merge_ok', Ok);
  Check('adjacent_merge_one_span', SpanCount(R, 0) = 1);
  Check('adjacent_merge_area', RehionPloshcha(R) = 10);
  Ok := RehionDodatyVidrizok(R, 1, 0, 10);
  Check('adjacent_rows_coalesce',
    Ok and (Length(R.Smuhy) = 1) and (R.Smuhy[0].Y1 = 0) and (R.Smuhy[0].Y2 = 2));

  { 5. Напіввідкритий інтервал: X1 належить, X2 — ні. }
  A := RehionPriamokutnyk(0, 0, 10, 5);
  Check('pixel_boundary_x1_in', RehionMistytPiksel(A, 0, 0));
  Check('pixel_boundary_x2_out', not RehionMistytPiksel(A, 10, 0));
  Check('pixel_boundary_y2_out', not RehionMistytPiksel(A, 0, 5));
  Check('pixel_boundary_neg_out', not RehionMistytPiksel(A, -1, 0));

  { 6. Різниця. }
  C := RehionRiznytsia(RehionPriamokutnyk(0, 0, 10, 10),
                       RehionPriamokutnyk(5, 0, 15, 10));
  Check('difference_area', RehionPloshcha(C) = 50);
  Check('difference_bbox_x2', RehionRamka(C, Rc) and (Rc.X2 = 5));
  A := RehionPriamokutnyk(0, 0, 10, 10);
  Check('difference_self_empty', RehionPorozhniiE(RehionRiznytsia(A, A)));

  { 7. Об'єднання з перекриттям. }
  C := RehionObiednannia(RehionPriamokutnyk(0, 0, 10, 10),
                         RehionPriamokutnyk(5, 0, 15, 10));
  Check('union_overlap_area', RehionPloshcha(C) = 150);
  Check('union_overlap_one_band', Length(C.Smuhy) = 1);
  C := RehionObiednannia(RehionPriamokutnyk(0, 0, 10, 10),
                         RehionPriamokutnyk(10, 0, 20, 10));
  Check('union_adjacent_area', RehionPloshcha(C) = 200);
  Check('union_adjacent_one_band', Length(C.Smuhy) = 1);

  { 8. Порожній регіон. }
  R := RehionPorozhnii;
  Check('empty_area', RehionPloshcha(R) = 0);
  Check('empty_no_pixel',
    (not RehionMistytPiksel(R, 0, 0)) and (not RehionMistytPiksel(R, 5, 5)));
  Check('empty_is_empty', RehionPorozhniiE(R));
  Check('empty_bbox_none', not RehionRamka(R, Rc));

  { 9. Рядки з діркою. }
  C := RehionRiznytsia(RehionPriamokutnyk(0, 0, 10, 10),
                       RehionPriamokutnyk(4, 4, 6, 6));
  Check('holed_area', RehionPloshcha(C) = 96);
  N := RehionOtrymatyRiadokVsi(C, 4, Spans);
  Check('holed_row4_spans', (N = 2) and (Spans[0].X1 = 0) and (Spans[0].X2 = 4)
    and (Spans[1].X1 = 6) and (Spans[1].X2 = 10));
  N := RehionOtrymatyRiadokVsi(C, 0, Spans);
  Check('holed_row0_spans', (N = 1) and (Spans[0].X1 = 0) and (Spans[0].X2 = 10));
  Check('holed_row10_none', SpanCount(C, 10) = 0);
  Check('holed_row4_count', SpanCount(C, 4) = 2);

  { 10. Зсув за межі екрана не ламає площу. }
  C := RehionZsunuty(RehionPriamokutnyk(0, 0, 5, 5), 10000, 10000);
  Check('offset_far_area', RehionPloshcha(C) = 25);
  Check('offset_far_bbox', RehionRamka(C, Rc) and (Rc.X1 = 10000)
    and (Rc.Y1 = 10000) and (Rc.X2 = 10005) and (Rc.Y2 = 10005));
  C := RehionZsunuty(RehionPriamokutnyk(0, 0, 5, 5), -100, -100);
  Check('offset_neg_area', RehionPloshcha(C) = 25);

  { 11. Весь екран. }
  R := RehionPorozhnii;
  RehionVstanovytyVes(R, 0, 0, 640, 480);
  Check('whole_screen_area', RehionPloshcha(R) = Int64(640) * 480);
  Check('whole_screen_rows', RehionKilkyistRiadkiv(R) = 480);
  Check('whole_screen_one_band', Length(R.Smuhy) = 1);
  Check('whole_screen_pixel', RehionMistytPiksel(R, 639, 479)
    and (not RehionMistytPiksel(R, 640, 479)));

  { 12. Очищення. }
  RehionOchystyty(R);
  Check('ochystyty_empty', RehionPorozhniiE(R) and (RehionPloshcha(R) = 0));

  { 13. Вкладання в ліміти. }
  Check('fits_rect', RehionVmistytetsia(RehionPriamokutnyk(0, 0, 640, 480)));
  Check('fits_empty', RehionVmistytetsia(RehionPorozhnii));

  { 14. Вставка відрізка в середину смуги розрізає її на три. }
  R := RehionPriamokutnyk(0, 0, 10, 10);
  Ok := RehionDodatyVidrizok(R, 5, 20, 30);
  Check('insert_mid_ok', Ok);
  Check('insert_mid_bands', Length(R.Smuhy) = 3);
  Check('insert_mid_area', RehionPloshcha(R) = 110);
  Check('insert_mid_pixel_in', RehionMistytPiksel(R, 25, 5));
  Check('insert_mid_pixel_out', not RehionMistytPiksel(R, 25, 4));

  { 15. Копія незалежна від оригіналу (динамічні масиви!). }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionKopiia(A);
  Ok := RehionDodatyVidrizok(B, 5, 20, 30);
  Check('kopiia_independent', Ok and (RehionPloshcha(A) = 100)
    and (RehionPloshcha(B) = 110));

  { 16. Алгебра. }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(3, 3, 7, 7);
  Check('algebra_consistent',
    RehionRivni(RehionRiznytsia(RehionObiednannia(A, B), B),
                RehionRiznytsia(A, B)));
  Check('three_windows',
    RehionPloshcha(RehionRiznytsia(
      RehionRiznytsia(RehionPriamokutnyk(0, 0, 100, 100),
                      RehionPriamokutnyk(10, 10, 60, 60)),
      RehionPriamokutnyk(40, 40, 90, 90))) = 10000 - (2500 + 2500 - 400));
  Check('intersect_partial',
    RehionPloshcha(RehionPeretyn(RehionPriamokutnyk(0, 0, 10, 10),
                                 RehionPriamokutnyk(5, 5, 15, 15))) = 25);
  Check('intersect_disjoint',
    RehionPorozhniiE(RehionPeretyn(RehionPriamokutnyk(0, 0, 10, 10),
                                   RehionPriamokutnyk(20, 20, 30, 30))));

  { 17. Рядки: читання одного рядка та вихід за межі. }
  A := RehionPriamokutnyk(0, 0, 10, 100);
  N := RehionOtrymatyRiadokVsi(A, 50, Spans);
  Check('row_50_one_span', (N = 1) and (Spans[0].X1 = 0) and (Spans[0].X2 = 10));
  Check('row_50_scalar', RehionOtrymatyRiadok(A, 50, X1, X2, N)
    and (N = 1) and (X1 = 0) and (X2 = 10));
  Check('row_100_out_of_range',
    (not RehionOtrymatyRiadok(A, 100, X1, X2, N)) and (N = 0));

  WriteLn;
  if Failures = 0 then
    WriteLn(Total, ' tests passed')
  else
    WriteLn(Failures, ' of ', Total, ' FAILED');
  if Failures <> 0 then
    Halt(1);
end.
