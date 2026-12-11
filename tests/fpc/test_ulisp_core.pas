program test_ulisp_core;

{$mode objfpc}{$H+}

uses
  SysUtils, ulisp_core, uheap;

var
  Passed: LongInt = 0;
  Failed: LongInt = 0;

procedure Check(const AName: string; ACondition: Boolean);
begin
  if ACondition then
  begin
    Inc(Passed);
    WriteLn('PASS ', AName);
  end
  else
  begin
    Inc(Failed);
    WriteLn('FAIL ', AName);
  end;
end;

function RaisesEval(M: TLisp; AExpression, AEnvironment: TCell): Boolean;
begin
  Result := False;
  try
    M.Eval(AExpression, AEnvironment);
  except
    on ELispError do
      Result := True;
  end;
end;

function RaisesBadBufferWrite(M: TLisp; ABuffer: TCell): Boolean;
begin
  Result := False;
  try
    M.HandleBufWrite(ABuffer, 15, [1, 2]);
  except
    on ELispError do
      Result := True;
  end;
end;

function RaisesStaleBufferRead(M: TLisp; ABuffer: TCell): Boolean;
begin
  Result := False;
  try
    M.HandleBufSize(ABuffer);
  except
    on ELispError do
      Result := True;
  end;
end;

function RejectsHeapRead(AHeap: THeap; AHandle: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.ReadBytes(AHandle, 0);
  except
    on EInvalidHandle do
      Result := True;
  end;
end;

function RejectsHeapRelease(AHeap: THeap; AHandle: Integer): Boolean;
begin
  Result := False;
  try
    AHeap.Release(AHandle);
  except
    on EInvalidHandle do
      Result := True;
  end;
end;

var
  M: TLisp;
  Env: TCell;
  A, B, C, Form, Value, Quoted, ClosureMaker, Adder, Scratch, Buffer: TCell;
  StaleScratch, FreshScratch: TCell;
  Data: TBytes;
  HeapProbe: THeap;
  StaleHandles: array of Integer;
  StaleHandle, FreshHandle: Integer;
  I: Integer;
  AllStaleRejected: Boolean;
  MoveCount: LongInt;
begin
  M := TLisp.Create(2 * 1024 * 1024);
  try
    M.InstallPrimitives;
    Env := M.Global;

    { Tagged immediates and canonical symbols. }
    Check('nil_tag', M.IsNil(M.MakeNil));
    Check('small_integer_positive', M.IntValue(M.MakeInt(12345)) = 12345);
    Check('small_integer_negative', M.IntValue(M.MakeInt(-12345)) = -12345);
    Check('small_integer_min', M.IntValue(M.MakeInt(LISP_INT_MIN)) = LISP_INT_MIN);
    Check('small_integer_max', M.IntValue(M.MakeInt(LISP_INT_MAX)) = LISP_INT_MAX);
    A := M.MakeSym('alpha');
    B := M.MakeSym('alpha');
    C := M.MakeSym('beta');
    Check('symbols_are_interned', A = B);
    Check('different_symbols_are_distinct', A <> C);
    Check('symbol_name_roundtrip', M.SymName(A) = 'alpha');

    { Cons cells and the direct S-expression constructors. }
    C := M.Cons(M.MakeInt(11), M.MakeInt(22));
    Check('cons_car', M.IntValue(M.Car(C)) = 11);
    Check('cons_cdr', M.IntValue(M.Cdr(C)) = 22);
    Check('nil_car_is_nil', M.IsNil(M.Car(M.MakeNil)));
    Check('nil_cdr_is_nil', M.IsNil(M.Cdr(M.MakeNil)));

    { quote returns the original unevaluated object. }
    Quoted := M.Cons(M.MakeInt(7), M.Cons(M.MakeInt(8), M.MakeNil));
    Form := M.ListOf([M.MakeSym('quote'), Quoted]);
    Value := M.Eval(Form, Env);
    Check('quote_preserves_identity', Value = Quoted);
    Check('quote_preserves_data', M.IntValue(M.Car(Value)) = 7);

    { Primitive application and checked integer arithmetic. }
    Form := M.ListOf([M.MakeSym('+'), M.MakeInt(2), M.MakeInt(3), M.MakeInt(4)]);
    Check('arithmetic_add_variadic', M.IntValue(M.Eval(Form, Env)) = 9);
    Form := M.ListOf([M.MakeSym('-'), M.MakeInt(20), M.MakeInt(5), M.MakeInt(3)]);
    Check('arithmetic_subtract', M.IntValue(M.Eval(Form, Env)) = 12);
    Form := M.ListOf([M.MakeSym('*'), M.MakeInt(3), M.MakeInt(4), M.MakeInt(5)]);
    Check('arithmetic_multiply', M.IntValue(M.Eval(Form, Env)) = 60);
    Form := M.ListOf([M.MakeSym('/'), M.MakeInt(81), M.MakeInt(3), M.MakeInt(3)]);
    Check('arithmetic_divide', M.IntValue(M.Eval(Form, Env)) = 9);
    Form := M.ListOf([M.MakeSym('<'), M.MakeInt(2), M.MakeInt(3)]);
    Check('arithmetic_less_than', M.SymName(M.Eval(Form, Env)) = 't');
    Form := M.ListOf([M.MakeSym('='), M.MakeInt(3), M.MakeInt(3)]);
    Check('arithmetic_numeric_equal', M.SymName(M.Eval(Form, Env)) = 't');
    Form := M.ListOf([M.MakeSym('car'),
      M.ListOf([M.MakeSym('cons'), M.MakeInt(31), M.MakeInt(32)])]);
    Check('cons_car_via_eval_apply', M.IntValue(M.Eval(Form, Env)) = 31);

    { cond: first true clause wins, multiple body forms run in order. }
    Form := M.ListOf([
      M.MakeSym('cond'),
      M.ListOf([
        M.ListOf([M.MakeSym('<'), M.MakeInt(2), M.MakeInt(1)]),
        M.MakeInt(100)]),
      M.ListOf([
        M.ListOf([M.MakeSym('<'), M.MakeInt(1), M.MakeInt(2)]),
        M.ListOf([M.MakeSym('+'), M.MakeInt(10), M.MakeInt(5)]),
        M.ListOf([M.MakeSym('*'), M.MakeInt(3), M.MakeInt(5)])]),
      M.ListOf([M.MakeSym('else'), M.MakeInt(0)])
    ]);
    Check('cond_selects_and_evaluates_body', M.IntValue(M.Eval(Form, Env)) = 15);

    { define and set! mutate the intended lexical frame. }
    Form := M.ListOf([M.MakeSym('define'), M.MakeSym('answer'), M.MakeInt(42)]);
    M.Eval(Form, Env);
    Check('define_binds_global', M.IntValue(M.Eval(M.MakeSym('answer'), Env)) = 42);
    Form := M.ListOf([M.MakeSym('set!'), M.MakeSym('answer'), M.MakeInt(99)]);
    M.Eval(Form, Env);
    Check('set_updates_existing_binding', M.IntValue(M.Eval(M.MakeSym('answer'), Env)) = 99);

    { Lambda evaluates every body expression and set! updates its local frame. }
    Form := M.ListOf([
      M.ListOf([
        M.MakeSym('lambda'),
        M.ListOf([M.MakeSym('x')]),
        M.ListOf([M.MakeSym('set!'), M.MakeSym('x'),
          M.ListOf([M.MakeSym('+'), M.MakeSym('x'), M.MakeInt(1)])]),
        M.ListOf([M.MakeSym('+'), M.MakeSym('x'), M.MakeInt(1)])]),
      M.MakeInt(40)
    ]);
    Check('lambda_multi_form_body_and_local_set', M.IntValue(M.Eval(Form, Env)) = 42);

    { Lexical closure captures a heap-resident environment frame. }
    ClosureMaker := M.ListOf([
      M.MakeSym('lambda'),
      M.ListOf([M.MakeSym('base')]),
      M.ListOf([
        M.MakeSym('lambda'),
        M.ListOf([M.MakeSym('x')]),
        M.ListOf([M.MakeSym('+'), M.MakeSym('base'), M.MakeSym('x')])
      ])
    ]);
    M.Eval(M.ListOf([M.MakeSym('define'), M.MakeSym('make-adder'), ClosureMaker]), Env);
    Adder := M.Eval(M.ListOf([M.MakeSym('make-adder'), M.MakeInt(10)]), Env);
    Check('lambda_returns_closure', M.IsClosure(Adder));
    Check('closure_captures_lexical_environment',
      M.IntValue(M.Eval(M.ListOf([Adder, M.MakeInt(5)]), Env)) = 15);

    { Error paths: no accidental success or unchecked division by zero. }
    Check('unbound_symbol_raises',
      RaisesEval(M, M.MakeSym('not-bound'), Env));
    Check('set_unbound_symbol_raises',
      RaisesEval(M, M.ListOf([M.MakeSym('set!'), M.MakeSym('missing'), M.MakeInt(1)]), Env));
    Check('wrong_primitive_arity_raises',
      RaisesEval(M, M.ListOf([M.MakeSym('car'), M.MakeInt(1), M.MakeInt(2)]), Env));
    Check('division_by_zero_raises',
      RaisesEval(M, M.ListOf([M.MakeSym('/'), M.MakeInt(10), M.MakeInt(0)]), Env));
    Check('out_of_range_integer_raises',
      RaisesEval(M, M.ListOf([M.MakeSym('+'), M.MakeInt(LISP_INT_MAX), M.MakeInt(1)]), Env));

    { Opaque HandleBuf: bounded copies only, no pointer-returning API. }
    Buffer := M.MakeHandleBuf(16);
    Check('handlebuf_tag_and_size', M.IsHandleBuf(Buffer) and (M.HandleBufSize(Buffer) = 16));
    M.HandleBufWrite(Buffer, 3, [4, 5, 6, 7]);
    Data := M.HandleBufRead(Buffer, 3, 4);
    Check('handlebuf_roundtrip',
      (Length(Data) = 4) and (Data[0] = 4) and (Data[3] = 7));
    Check('handlebuf_bounds_checked', RaisesBadBufferWrite(M, Buffer));

    { Compaction witness. A disposable block is freed before later cons,
      closure, lexical-frame and buffer allocations. Compact must move the
      later blocks while all TCell words remain byte-for-byte unchanged. }
    Scratch := M.MakeHandleBuf(64);
    A := M.Cons(M.MakeInt(701), M.MakeInt(702));
    M.HandleBufWrite(Buffer, 8, [8, 9, 10, 11]);
    StaleScratch := Scratch;
    M.ReleaseHandleBuf(Scratch);
    Check('released_buffer_word_cleared', M.IsNil(Scratch));
    FreshScratch := M.MakeHandleBuf(64);
    Check('stale_handlebuf_rejected_after_slot_reuse',
      RaisesStaleBufferRead(M, StaleScratch));
    M.ReleaseHandleBuf(FreshScratch);
    MoveCount := M.Compact;
    Check('compact_moved_live_blocks', MoveCount > 0);
    Check('cons_references_survive_compaction',
      (M.IntValue(M.Car(A)) = 701) and (M.IntValue(M.Cdr(A)) = 702));
    Check('closure_environment_survives_compaction',
      M.IntValue(M.Eval(M.ListOf([Adder, M.MakeInt(7)]), Env)) = 17);
    Data := M.HandleBufRead(Buffer, 8, 4);
    Check('handlebuf_survives_compaction',
      (Length(Data) = 4) and (Data[0] = 8) and (Data[3] = 11));
    Check('eq_identity_survives_compaction',
      M.SymName(M.Apply(M.MakePrim(PR_EQ), [A, A], Env)) = 't');
    M.CheckHeap;
    Check('heap_invariants_after_compaction', True);
    Check('live_heap_has_objects', M.HeapUsed > 0);

    { A released THeap ID must never identify a later allocation. }
    HeapProbe := THeap.Create(32);
    try
      StaleHandle := HeapProbe.Alloc(8);
      HeapProbe.Release(StaleHandle);
      FreshHandle := HeapProbe.Alloc(8);
      Check('heap_reuse_changes_handle_generation', FreshHandle <> StaleHandle);
      Check('heap_reuse_rejects_stale_read',
        RejectsHeapRead(HeapProbe, StaleHandle));
      Check('heap_reuse_rejects_stale_release',
        RejectsHeapRelease(HeapProbe, StaleHandle));
      HeapProbe.WriteBytes(FreshHandle, [41, 42]);
      Data := HeapProbe.ReadBytes(FreshHandle, 2);
      Check('heap_stale_access_does_not_damage_new_block',
        (Length(Data) = 2) and (Data[0] = 41) and (Data[1] = 42));
      HeapProbe.CheckInvariants;
    finally
      HeapProbe.Free;
    end;

    { The 11-bit generation never wraps. At its final value the slot is
      retired and the next allocation must receive a different slot. }
    HeapProbe := THeap.Create(32);
    try
      SetLength(StaleHandles, HEAP_HANDLE_MAX_GENERATION);
      for I := 0 to HEAP_HANDLE_MAX_GENERATION - 1 do
      begin
        StaleHandles[I] := HeapProbe.Alloc(1);
        HeapProbe.Release(StaleHandles[I]);
      end;
      FreshHandle := HeapProbe.Alloc(1);
      Check('heap_slot_retires_before_generation_wrap',
        (FreshHandle and HEAP_HANDLE_SLOT_MASK) <>
        (StaleHandles[0] and HEAP_HANDLE_SLOT_MASK));
      AllStaleRejected := True;
      for I := 0 to High(StaleHandles) do
        if not RejectsHeapRead(HeapProbe, StaleHandles[I]) then
        begin
          AllStaleRejected := False;
          Break;
        end;
      Check('heap_all_previous_generations_remain_invalid', AllStaleRejected);
      HeapProbe.CheckInvariants;
      HeapProbe.Release(FreshHandle);
    finally
      HeapProbe.Free;
    end;

  finally
    M.Free;
  end;

  WriteLn('----------------------------------------');
  WriteLn(Passed, ' tests passed');
  if Failed <> 0 then
  begin
    WriteLn(Failed, ' tests failed');
    Halt(1);
  end;
end.
