program ulisp_core_test;

{$mode objfpc}{$H+}{$J-}

uses
  SysUtils, ulisp_core;

type
  TCellArray = array of TCell;

var
  Passed: LongInt;
  Failed: LongInt;

procedure Check(const Name: ShortString; Condition: Boolean);
begin
  if Condition then
  begin
    Inc(Passed);
    WriteLn('PASS ', Name);
  end
  else
  begin
    Inc(Failed);
    WriteLn('FAIL ', Name);
  end;
end;

function S(M: TLisp; const Name: string): TCell;
begin
  Result := M.MakeSym(Name);
end;

function I(M: TLisp; Value: Int64): TCell;
begin
  Result := M.MakeInt(Value);
end;

function Form(M: TLisp; const Items: array of TCell): TCell;
var
  Index: LongInt;
begin
  Result := NIL_CELL;
  for Index := High(Items) downto 0 do
    Result := M.Cons(Items[Index], Result);
end;

function EvalGlobal(M: TLisp; const Expression: TCell): TCell;
begin
  { Global is fetched for every top-level form because DEFINE/SET! replace
    the head of the global association list. }
  Result := M.Eval(Expression, M.Global);
end;

function IsTrueSymbol(M: TLisp; const Value: TCell): Boolean;
begin
  Result := M.IsSym(Value) and (M.SymName(Value) = 't');
end;

procedure RunTests;
var
  Machine: TLisp;
  Value, Pair, Closure, StableCons: TCell;
  NoArgs: TCellArray;
  IValue: LongInt;
  Raised: Boolean;
  HandleBefore: LongInt;
begin
  Machine := TLisp.Create(1024 * 1024);
  try
    Machine.InstallPrimitives;

    { 1. Symbol interning returns a stable tagged identity. }
    Check('interned_symbol_is_stable', S(Machine, 'alpha') = S(Machine, 'alpha'));

    { 2. Exact integer encoding and decoding. }
    Check('integer_round_trip', Machine.IntValue(I(Machine, -12345)) = -12345);

    { 3. Cons cell construction and access. }
    Pair := Machine.Cons(I(Machine, 10), I(Machine, 20));
    Check('cons_car_cdr',
      (Machine.IntValue(Machine.Car(Pair)) = 10) and
      (Machine.IntValue(Machine.Cdr(Pair)) = 20));

    { 4. QUOTE returns the original data structure without evaluation. }
    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'quote'),
        Form(Machine, [I(Machine, 1), I(Machine, 2), I(Machine, 3)])]));
    Check('quote_preserves_list',
      Machine.IntValue(Machine.Car(Value)) = 1);
    Check('quote_preserves_tail',
      Machine.IntValue(Machine.Car(Machine.Cdr(Value))) = 2);

    { 5. Primitive dispatch and nested arithmetic. }
    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, '+'), I(Machine, 2), I(Machine, 3)]));
    Check('arithmetic_add', Machine.IntValue(Value) = 5);

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, '*'),
        Form(Machine, [S(Machine, '+'), I(Machine, 1), I(Machine, 2)]),
        I(Machine, 3)]));
    Check('arithmetic_nested', Machine.IntValue(Value) = 9);

    { 6. DEFINE and SET! update the global environment. }
    EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'define'), S(Machine, 'x'), I(Machine, 42)]));
    Check('define_then_lookup',
      Machine.IntValue(EvalGlobal(Machine, S(Machine, 'x'))) = 42);

    EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'set!'), S(Machine, 'x'), I(Machine, 99)]));
    Check('set_bang_updates_global',
      Machine.IntValue(EvalGlobal(Machine, S(Machine, 'x'))) = 99);

    { 7. LAMBDA creates and applies a closure. }
    Value := EvalGlobal(Machine,
      Form(Machine, [
        Form(Machine, [
          S(Machine, 'lambda'),
          Form(Machine, [S(Machine, 'a')]),
          Form(Machine, [S(Machine, '+'), S(Machine, 'a'), I(Machine, 1)])
        ]),
        I(Machine, 41)
      ]));
    Check('lambda_applies', Machine.IntValue(Value) = 42);

    { 8. IF treats only NIL as false. }
    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'if'), I(Machine, 1),
        I(Machine, 20), I(Machine, 10)]));
    Check('if_non_nil_branch', Machine.IntValue(Value) = 20);

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'if'), NIL_CELL,
        I(Machine, 20), I(Machine, 10)]));
    Check('if_nil_branch', Machine.IntValue(Value) = 10);

    { 9. EQ, ATOM and NULL return the interned T symbol or NIL. }
    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'eq'), I(Machine, 7), I(Machine, 7)]));
    Check('eq_equal_integers', IsTrueSymbol(Machine, Value));

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'eq'), I(Machine, 7), I(Machine, 8)]));
    Check('eq_unequal_integers', Machine.IsNil(Value));

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'atom'), I(Machine, 7)]));
    Check('atom_integer', IsTrueSymbol(Machine, Value));

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'null'), NIL_CELL]));
    Check('null_nil', IsTrueSymbol(Machine, Value));

    { 10. A returned closure retains its captured lexical environment. }
    EvalGlobal(Machine,
      Form(Machine, [
        S(Machine, 'define'), S(Machine, 'make-reader'),
        Form(Machine, [
          S(Machine, 'lambda'),
          Form(Machine, [S(Machine, 'n')]),
          Form(Machine, [
            S(Machine, 'lambda'), NIL_CELL, S(Machine, 'n')
          ])
        ])
      ]));

    Closure := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'make-reader'), I(Machine, 5)]));
    SetLength(NoArgs, 0);
    Value := Machine.Apply(Closure, NoArgs, Machine.Global);
    Check('closure_captures_environment', Machine.IntValue(Value) = 5);

    { 11. Grow the cons arena, compact the heap, and retain old cell identities. }
    StableCons := Machine.Cons(I(Machine, 123), I(Machine, 456));
    for IValue := 1 to 2048 do
      Machine.Cons(I(Machine, IValue), I(Machine, IValue + 1));

    HandleBefore := Machine.HeapHandle;
    Machine.Compact;
    Check('cons_arena_grew', Machine.ConsCount > 2048);
    Check('heap_handle_survives_compaction',
      Machine.HeapHandle = HandleBefore);
    Check('old_cons_survives_growth_and_compaction',
      (Machine.IntValue(Machine.Car(StableCons)) = 123) and
      (Machine.IntValue(Machine.Cdr(StableCons)) = 456));

    Value := EvalGlobal(Machine,
      Form(Machine, [S(Machine, 'eq'), StableCons, StableCons]));
    Check('cons_identity_survives_compaction', IsTrueSymbol(Machine, Value));

    { 12. Parsing is an explicit, named limitation in this first core slice. }
    Raised := False;
    try
      Machine.Parse('42');
    except
      on E: ELispError do
        Raised := True;
    end;
    Check('reader_reports_not_implemented', Raised);
  finally
    Machine.Free;
  end;
end;

begin
  Passed := 0;
  Failed := 0;
  WriteLn('ulisp_core: object API and movable cons arena');
  RunTests;
  WriteLn(Passed, ' tests passed');
  if Failed <> 0 then
  begin
    WriteLn(Failed, ' tests failed');
    Halt(1);
  end;
end.
