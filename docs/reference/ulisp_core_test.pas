program ulisp_core_test;
{$mode objfpc}{$H+}

{ Тести ядра Лісп-машини. PASS/FAIL, код виходу 1 при будь-якій помилці. }

uses
  SysUtils, uheap, ulisp_core;

var
  passed, failed: LongInt;

procedure Check(const name: ShortString; ok: Boolean);
begin
  if ok then
  begin
    Inc(passed);
    WriteLn('PASS ', name);
  end
  else
  begin
    Inc(failed);
    WriteLn('FAIL ', name);
  end;
end;

function I(v: LongInt): LongInt;
begin
  Result := MakeInt(v);
end;

function S(const n: ShortString): LongInt;
begin
  Result := MakeSymbol(Intern(n));
end;

procedure RunTests;
var
  env, x, y, form, v, blk: LongInt;
  heap: THeap;
  data: TBytes;
  raised: Boolean;
begin
  env := GlobalEnv;

  { 1. Інтернування стабільне: те саме ім'я — той самий id. }
  Check('intern_is_stable', Intern('abc') = Intern('abc'));

  { 2. Ціле оцінюється саме в себе. }
  Check('eval_self_evaluating_int', IntVal(Eval(I(7), env)) = 7);

  { 3. cons / car / cdr. }
  x := Cons(I(1), I(2));
  Check('cons_car_cdr', (IntVal(Car(x)) = 1) and (IntVal(Cdr(x)) = 2));

  { 4. quote повертає форму неоціненою. }
  form := ListOf([S('quote'), ListOf([I(1), I(2), I(3)])]);
  v := Eval(form, env);
  Check('quote_returns_form', IntVal(Car(v)) = 1);

  { 5. Арифметика. }
  form := ListOf([S('+'), I(2), I(3)]);
  Check('arithmetic_add', IntVal(Eval(form, env)) = 5);

  { 6. Вкладена арифметика. }
  form := ListOf([S('*'), ListOf([S('+'), I(1), I(2)]), I(3)]);
  Check('arithmetic_nested', IntVal(Eval(form, env)) = 9);

  { 7. define, потім читання символу. }
  Eval(ListOf([S('define'), S('x'), I(42)]), env);
  Check('define_then_lookup', IntVal(Eval(S('x'), env)) = 42);

  { 8. set! змінює прив'язку. }
  Eval(ListOf([S('set!'), S('x'), I(99)]), env);
  Check('set_bang_updates', IntVal(Eval(S('x'), env)) = 99);

  { 9. lambda застосовується. }
  form := ListOf([ListOf([S('lambda'), ListOf([S('a')]),
                          ListOf([S('+'), S('a'), I(1)])]), I(41)]);
  Check('lambda_applies', IntVal(Eval(form, env)) = 42);

  { 10. cond обирає першу істинну гілку. }
  form := ListOf([S('cond'),
                  ListOf([ListOf([S('eq'), I(1), I(2)]), I(10)]),
                  ListOf([S('t'), I(20)])]);
  Check('cond_picks_true_branch', IntVal(Eval(form, env)) = 20);

  { 11. eq та atom. }
  Check('eq_same_int',
        Eval(ListOf([S('eq'), I(1), I(1)]), env) = SymT);
  Check('atom_on_int',
        Eval(ListOf([S('atom'), I(5)]), env) = SymT);

  { 12. Замикання захоплює лексичне оточення. }
  Eval(ListOf([S('define'), S('mk'),
               ListOf([S('lambda'), ListOf([S('n')]),
                       ListOf([S('lambda'), ListOf([]), S('n')])])]), env);
  form := ListOf([ListOf([S('mk'), I(5)])]);
  Check('closure_captures_env', IntVal(Eval(form, env)) = 5);

  { 13. Незв'язаний символ дає помилку, а не сміття. }
  raised := False;
  try
    Eval(S('no-such-symbol'), env);
  except
    on ELispError do raised := True;
  end;
  Check('unbound_symbol_raises', raised);

  { 14. Ключовий тест: купа стискається, Handle лишається валідним,
        і обчислення після цього дає той самий результат. }
  heap := THeap.Create(256);
  try
    blk := heap.Alloc(8);
    heap.WriteBytes(blk, [1, 2, 3, 4, 5, 6, 7, 8]);
    x := heap.Alloc(8);
    heap.WriteBytes(x, [9, 9, 9, 9, 9, 9, 9, 9]);
    heap.Release(x);                 { створюємо дірку }
    y := heap.Alloc(4);              { дрібний блок у дірці }
    heap.Release(y);
    heap.Compact;                    { зсуває блок blk }
    data := heap.ReadBytes(blk, 8);
    Check('heap_compaction_keeps_handle',
          (Length(data) = 8) and (data[0] = 1) and (data[7] = 8));
    heap.CheckInvariants;
    form := ListOf([S('+'), I(2), I(3)]);
    Check('eval_after_compaction', IntVal(Eval(form, env)) = 5);
  finally
    heap.Free;
  end;
end;

begin
  passed := 0;
  failed := 0;
  LispInit;
  try
    RunTests;
  except
    on E: Exception do
    begin
      WriteLn('FAIL виняток: ', E.Message);
      Inc(failed);
    end;
  end;
  WriteLn(passed, ' tests passed');
  if failed > 0 then
  begin
    WriteLn(failed, ' tests failed');
    Halt(1);
  end;
end.
