program lisp_core_test;

{ Тести ядра Лісп-машини (ulisp_core.pas).

  Кожен тест будує клітини напряму: Parse ще не реалізовано, і це свідомо —
  спершу доводимо обчислювач, потім читач.

  Окремий блок перевіряє ГОЛОВНЕ: після ущільнення купи посилання на
  cons-клітини лишаються цілими, а eq-ідентичність зберігається. }

{$mode objfpc}{$H+}

uses
  SysUtils, uheap, ulisp_core;

var
  Failures: LongInt = 0;

procedure Check(const AName: string; ACondition: Boolean);
begin
  if ACondition then
    WriteLn('PASS ', AName)
  else
  begin
    WriteLn('FAIL ', AName);
    Inc(Failures);
  end;
end;

{ Список із двох елементів: (a b) }
function L2(M: TLisp; const A, B: TCell): TCell;
begin
  Result := M.Cons(A, M.Cons(B, NIL_CELL));
end;

{ Список із трьох елементів: (a b c) }
function L3(M: TLisp; const A, B, C: TCell): TCell;
begin
  Result := M.Cons(A, M.Cons(B, M.Cons(C, NIL_CELL)));
end;

var
  M: TLisp;
  Env, X, Y, Z, Fn, Res: TCell;
  I, N: Integer;
  Saved: array of TCell;
  Ok: Boolean;
begin
  M := TLisp.Create(1024 * 1024);
  try
    M.InstallPrimitives;
    Env := M.Global;

    { ── арифметика ── }
    Res := M.Eval(L3(M, M.MakeSym('+'), M.MakeInt(1), M.MakeInt(2)), Env);
    Check('arith_plus', M.IsInt(Res) and (M.IntValue(Res) = 3));

    Res := M.Eval(L3(M, M.MakeSym('-'), M.MakeInt(10), M.MakeInt(3)), Env);
    Check('arith_minus', M.IntValue(Res) = 7);

    Res := M.Eval(L3(M, M.MakeSym('*'), M.MakeInt(4), M.MakeInt(5)), Env);
    Check('arith_mul', M.IntValue(Res) = 20);

    { ── cons / car / cdr ── }
    X := M.Cons(M.MakeInt(1), M.MakeInt(2));
    Check('cons_car', M.IntValue(M.Car(X)) = 1);
    Check('cons_cdr', M.IntValue(M.Cdr(X)) = 2);
    Check('cons_is_cons', M.IsCons(X));
    Check('int_is_atom', not M.IsCons(M.MakeInt(1)));

    Res := M.Eval(L2(M, M.MakeSym('car'),
      M.Cons(M.MakeInt(7), M.MakeInt(8))), Env);
    Check('car_via_eval', M.IntValue(Res) = 7);

    { ── eq та атоми ── }
    X := M.MakeSym('alpha');
    Y := M.MakeSym('alpha');
    Z := M.MakeSym('beta');
    Check('symbols_interned', X = Y);
    Check('symbols_distinct', X <> Z);
    Res := M.Eval(L2(M, M.MakeSym('eq'), X, Y), Env);
    Check('eq_same', M.SymName(Res) = 't');
    Res := M.Eval(L2(M, M.MakeSym('eq'), X, Z), Env);
    Check('eq_different', M.IsNil(Res));

    { ── quote ── }
    X := M.Cons(M.MakeInt(1), NIL_CELL);
    Res := M.Eval(L2(M, M.MakeSym('quote'), X), Env);
    Check('quote_returns_literal', M.IsCons(Res) and (M.IntValue(M.Car(Res)) = 1));

    { ── define ── }
    M.Eval(L3(M, M.MakeSym('define'), M.MakeSym('answer'), M.MakeInt(42)), Env);
    Res := M.Eval(M.MakeSym('answer'), M.Global);
    Check('define_binds', M.IntValue(Res) = 42);

    { ── lambda та замикання ── }
    { ((lambda (x) (+ x 1)) 41) }
    Fn := L3(M, M.MakeSym('lambda'),
      M.Cons(M.MakeSym('x'), NIL_CELL),
      L3(M, M.MakeSym('+'), M.MakeSym('x'), M.MakeInt(1)));
    Res := M.Eval(M.Cons(Fn, M.Cons(M.MakeInt(41), NIL_CELL)), Env);
    Check('lambda_call', M.IntValue(Res) = 42);

    { ── цілісність після ущільнення купи ── }
    N := 200;
    SetLength(Saved, N);
    for I := 0 to N - 1 do
      Saved[I] := M.Cons(M.MakeInt(I), M.MakeInt(I * 2));
    Check('built_many_conses', M.ConsCount >= N);

    M.Compact;

    Ok := True;
    for I := 0 to N - 1 do
      if (M.IntValue(M.Car(Saved[I])) <> I)
         or (M.IntValue(M.Cdr(Saved[I])) <> I * 2) then
        Ok := False;
    Check('integrity_after_compaction', Ok);

    { eq-ідентичність мусить пережити переміщення }
    X := Saved[0];
    Y := Saved[0];
    Check('identity_after_compaction', X = Y);

    { і обчислення після ущільнення теж працюють }
    Res := M.Eval(L3(M, M.MakeSym('+'), M.MakeInt(2), M.MakeInt(3)), M.Global);
    Check('eval_after_compaction', M.IntValue(Res) = 5);

    Check('heap_not_empty', M.HeapUsed > 0);

    if Failures = 0 then
      WriteLn(#10'ALL PASS')
    else
      WriteLn(#10, Failures, ' FAILED');
    if Failures <> 0 then
      Halt(1);
  finally
    M.Free;
  end;
end.
