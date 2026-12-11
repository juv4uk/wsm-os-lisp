program region_test;

{ Ті самі 14 перевірок, що й у region_ref.py, але для uregion.pas.

  СТАН: NOT_VERIFIED. Цей файл жодного разу не компілювався — у середовищі,
  де його написано, немає FPC 3.3.1 і немає доступу до downloads.freepascal.org.
  Перший прогін у CI — і є справжня перевірка. }

{$mode objfpc}{$H+}

uses
  SysUtils, uregion;

var
  Failures: LongInt = 0;

procedure Check(const Name: string; Condition: Boolean);
begin
  if Condition then
    WriteLn('PASS ', Name)
  else
  begin
    WriteLn('FAIL ', Name);
    Inc(Failures);
  end;
end;

function Iv(X1, X2: LongInt): TInterval;
begin
  Result.X1 := X1;
  Result.X2 := X2;
end;

var
  A, B, C: TRehion;
  R: TRect;
  I: LongInt;
begin
  { 1. площа прямокутника }
  A := RehionPriamokutnyk(0, 0, 10, 5);
  Check('rect_area', RehionPloshcha(A) = 50);
  Check('rect_bbox', RehionRamka(A, R) and (R.X1 = 0) and (R.Y1 = 0)
    and (R.X2 = 10) and (R.Y2 = 5));

  { 2. сусідні прямокутники зливаються в одну смугу }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(10, 0, 20, 10);
  C := RehionObiednannia(A, B);
  Check('union_adjacent_area', RehionPloshcha(C) = 200);
  Check('union_adjacent_one_band', Length(C.Smuhy) = 1);

  { 3. перекриття рахується один раз }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(5, 0, 15, 10);
  C := RehionObiednannia(A, B);
  Check('union_overlap_once', RehionPloshcha(C) = 150);

  { 4. перетин }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(20, 20, 30, 30);
  Check('intersect_disjoint', RehionPorozhniiE(RehionPeretyn(A, B)));
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(5, 5, 15, 15);
  Check('intersect_partial', RehionPloshcha(RehionPeretyn(A, B)) = 25);

  { 5. різниця }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(5, 0, 15, 10);
  C := RehionRiznytsia(A, B);
  Check('difference_area', RehionPloshcha(C) = 50);
  Check('difference_bbox', RehionRamka(C, R) and (R.X2 = 5));
  A := RehionPriamokutnyk(0, 0, 10, 10);
  Check('difference_self_empty', RehionPorozhniiE(RehionRiznytsia(A, A)));

  { 6. інваріант (A ∪ B) − B == A − B }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(3, 3, 7, 7);
  Check('algebra_consistent',
    RehionRivni(RehionRiznytsia(RehionObiednannia(A, B), B),
                RehionRiznytsia(A, B)));

  { 7. дірка посередині }
  A := RehionPriamokutnyk(0, 0, 10, 10);
  B := RehionPriamokutnyk(4, 4, 6, 6);
  C := RehionRiznytsia(A, B);
  Check('hole_area', RehionPloshcha(C) = 96);
  I := Length(RehionRiadok(C, 4));
  Check('hole_row_has_two_intervals', I = 2);
  Check('hole_row_full_at_top', Length(RehionRiadok(C, 0)) = 1);

  { 8. зсув }
  A := RehionZsunuty(RehionPriamokutnyk(0, 0, 5, 5), 10, 20);
  Check('offset', RehionRamka(A, R) and (R.X1 = 10) and (R.Y1 = 20));

  { 9. три вікна: перекриття рахується один раз }
  A := RehionPriamokutnyk(0, 0, 100, 100);
  B := RehionPriamokutnyk(10, 10, 60, 60);
  C := RehionPriamokutnyk(40, 40, 90, 90);
  Check('three_windows',
    RehionPloshcha(RehionRiznytsia(RehionRiznytsia(A, B), C))
    = 10000 - (2500 + 2500 - 400));

  { 10. порожній прямокутник }
  Check('empty_rect', RehionPorozhniiE(RehionPriamokutnyk(5, 5, 5, 10)));

  if Failures = 0 then
    WriteLn(#10'ALL PASS')
  else
    WriteLn(#10, Failures, ' FAILED');
  if Failures <> 0 then
    Halt(1);
end.
