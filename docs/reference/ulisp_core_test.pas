program ulisp_core_test;
{ Тести ядра Лісп-машини.

  Перевіряють обчислення і — головне — цілісність посилань після
  ущільнення купи. Саме друге відрізняє цю машину від звичайного
  інтерпретатора: cons живе в купі, Лісп тримає handle, і Compact
  пересуває байти, не ламаючи нічого.
}
{$mode objfpc}{$H+}

uses
  SysUtils, uheap, ulisp_core;

var
  Failures: Integer = 0;
  M: TLispMachine;

procedure Check(ACondition: Boolean; const AWhat: string);
begin
  if ACondition then
    WriteLn('  ok   ', AWhat)
  else
  begin
    WriteLn('  FAIL ', AWhat);
    Inc(Failures);
  end;
end;

{ Обчислення без перевірки результату — але з перехопленням, щоб збій
  став FAIL, а не аварійним завершенням. }
procedure RunQuiet(AMachine: TLispMachine; const AExpr: string);
begin
  try
    AMachine.Run(AExpr);
  except
    on E: Exception do
      Check(False, AExpr + ' кинув ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure CheckInt(AMachine: TLispMachine; const AExpr: string; AExpected: Int64);
var
  got: Int64;
begin
  try
    got := AMachine.AsInt(AMachine.Run(AExpr));
    Check(got = AExpected, AExpr + ' = ' + IntToStr(AExpected));
  except
    on E: Exception do
      Check(False, AExpr + ' кинув ' + E.ClassName + ': ' + E.Message);
  end;
end;

{ Хибність у Ліспі — це nil, а не число 0. Тому окрема перевірка. }
procedure CheckFalse(AMachine: TLispMachine; const AExpr: string);
var
  got: TValue;
begin
  try
    got := AMachine.Run(AExpr);
    Check(got.Tag = vtNil, AExpr + ' = nil');
  except
    on E: Exception do
      Check(False, AExpr + ' кинув ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure TestArithmetic(AMachine: TLispMachine);
begin
  WriteLn('--- арифметика ---');
  CheckInt(AMachine, '(+ 1 2)', 3);
  CheckInt(AMachine, '(- 10 4)', 6);
  CheckInt(AMachine, '(* 6 7)', 42);
  CheckInt(AMachine, '(+ (* 2 3) (- 10 4))', 12);
end;

procedure TestConsAndAccessors(AMachine: TLispMachine);
var
  value: TValue;
begin
  WriteLn('--- cons / car / cdr ---');
  CheckInt(AMachine, '(car (cons 7 8))', 7);
  CheckInt(AMachine, '(cdr (cons 7 8))', 8);

  value := AMachine.Run('(list 1 2 3)');
  Check(AMachine.ListLength(value) = 3, '(list 1 2 3) має довжину 3');
  CheckInt(AMachine, '(car (list 1 2 3))', 1);
  CheckInt(AMachine, '(car (cdr (list 1 2 3)))', 2);
end;

procedure TestPredicates(AMachine: TLispMachine);
begin
  WriteLn('--- предикати ---');
  CheckInt(AMachine, '(eq 3 3)', 1);
  CheckInt(AMachine, '(atom 3)', 1);
  CheckFalse(AMachine, '(atom (cons 1 2))');
  CheckInt(AMachine, '(null nil)', 1);
  CheckFalse(AMachine, '(null 5)');
  CheckInt(AMachine, '(< 1 2)', 1);
  CheckFalse(AMachine, '(< 2 1)');
end;

procedure TestQuoteAndCond(AMachine: TLispMachine);
begin
  WriteLn('--- quote / cond / if ---');
  CheckInt(AMachine, '(car (quote (9 8 7)))', 9);
  CheckInt(AMachine, '(cond ((eq 1 2) 10) ((eq 3 3) 20) (t 30))', 20);
  CheckInt(AMachine, '(if (< 1 2) 111 222)', 111);
  CheckInt(AMachine, '(if (< 2 1) 111 222)', 222);
end;

procedure TestDefineAndLambda(AMachine: TLispMachine);
begin
  WriteLn('--- define / lambda / apply ---');
  RunQuiet(AMachine, '(define answer 42)');
  CheckInt(AMachine, 'answer', 42);
  CheckInt(AMachine, '((lambda (x) (* x x)) 5)', 25);
  RunQuiet(AMachine, '(define square (lambda (x) (* x x)))');
  CheckInt(AMachine, '(square 9)', 81);
end;

procedure TestSetBang(AMachine: TLispMachine);
begin
  WriteLn('--- set! ---');
  RunQuiet(AMachine, '(define counter 0)');
  RunQuiet(AMachine, '(set! counter 5)');
  CheckInt(AMachine, 'counter', 5);
end;

procedure TestRecursion(AMachine: TLispMachine);
begin
  WriteLn('--- рекурсія ---');
  RunQuiet(AMachine, '(define fact (lambda (n) (if (< n 2) 1 (* n (fact (- n 1))))))');
  CheckInt(AMachine, '(fact 1)', 1);
  CheckInt(AMachine, '(fact 5)', 120);
end;

{ Головний тест: ущільнення купи не ламає посилань.

  Будуємо список, запам'ятовуємо handle-и й значення. Потім створюємо
  тимчасовий блок, звільняємо його (це дірка в купі) і ущільнюємо.
  Після цього читаємо список ЗА ТИМИ САМИМИ HANDLE-ами: значення мусять
  бути ті самі, хоч байти й переїхали. }
procedure TestCompactionIntegrity;
var
  machine: TLispMachine;
  list, cursor: TValue;
  handles: array of Int64;
  values: array of Int64;
  offsetsBefore: array of Integer;
  offsetsAfter: array of Integer;
  movedCount: Integer;
  i, count: Integer;
  temp: TValue;
begin
  WriteLn('--- цілісність після ущільнення купи ---');
  machine := TLispMachine.Create(16384);
  try
    { Тимчасовий блок створюємо ПЕРЕД списком: тоді після його звільнення
      дірка буде внизу купи, і ущільнення справді зсуне список. Якби дірка
      була в кінці, зсувати було б нічого — і тест нічого не доводив би. }
    temp := machine.MakeCons(machine.MakeInt(1), machine.MakeInt(2));

    list := machine.Run('(list 10 20 30 40 50)');
    count := machine.ListLength(list);
    Check(count = 5, 'список має 5 елементів');

    SetLength(handles, count);
    SetLength(values, count);
    SetLength(offsetsBefore, count);
    SetLength(offsetsAfter, count);

    cursor := list;
    i := 0;
    while (cursor.Tag = vtCons) and (i < count) do
    begin
      handles[i] := cursor.Bits;
      values[i] := machine.AsInt(machine.Car(cursor));
      offsetsBefore[i] := machine.Heap.OffsetOf(cursor.Bits);
      cursor := machine.Cdr(cursor);
      Inc(i);
    end;
    Check(i = count, 'усі 5 комірок прочитано');

    { Звільняємо тимчасовий блок — тепер дірка внизу, перед списком. }
    machine.Heap.Release(temp.Bits);

    movedCount := Length(machine.Heap.Compact);
    WriteLn('  інфо  переміщено блоків: ', movedCount);

    for i := 0 to count - 1 do
      offsetsAfter[i] := machine.Heap.OffsetOf(handles[i]);

    { Handle-и ті самі — жодного нового не виділяли. }
    for i := 0 to count - 1 do
      Check(machine.Heap.OffsetOf(handles[i]) >= 0,
        'handle ' + IntToStr(i) + ' дійсний після ущільнення');

    { Значення за тими самими handle-ами не змінилися. }
    for i := 0 to count - 1 do
    begin
      cursor.Tag := vtCons;
      cursor.Bits := handles[i];
      Check(machine.AsInt(machine.Car(cursor)) = values[i],
        'значення ' + IntToStr(i) + ' не змінилося після ущільнення');
    end;

    { Хоч би один блок справді переїхав — інакше тест нічого не доводить. }
    Check(offsetsAfter[count - 1] <> offsetsBefore[count - 1],
      'останній блок справді перемістився (інакше перевірка порожня)');

    machine.Heap.CheckInvariants;
    Check(True, 'інваріанти купи після ущільнення');
  finally
    machine.Free;
  end;
end;

begin
  WriteLn('=== ulisp_core: ядро Лісп-машини ===');
  { Без with: у головному блоці програми немає Self — це не метод. }
  M := TLispMachine.Create(65536);
  try
    TestArithmetic(M);
    TestConsAndAccessors(M);
    TestPredicates(M);
    TestQuoteAndCond(M);
    TestDefineAndLambda(M);
    TestSetBang(M);
    TestRecursion(M);
  finally
    M.Free;
  end;

  TestCompactionIntegrity;

  WriteLn;
  if Failures = 0 then
  begin
    WriteLn('ULISP_CORE_TEST=PASS');
    Halt(0);
  end
  else
  begin
    WriteLn('ULISP_CORE_TEST=FAIL (', Failures, ')');
    Halt(1);
  end;
end.
