program test_ulisp_core;
{$mode objfpc}{$H+}

uses
  SysUtils, uheap, ulisp_core;

var
  Passed: Integer = 0;
  Failed: Integer = 0;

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

procedure CheckInt(M: TLispMachine; const AName, AExpr: string;
  AExpected: Int64);
var
  Actual: Int64;
begin
  try
    Actual := M.AsInt(M.Run(AExpr));
    Check(AName, Actual = AExpected);
  except
    on E: Exception do
    begin
      WriteLn('  ', E.ClassName, ': ', E.Message);
      Check(AName, False);
    end;
  end;
end;

procedure CheckTruth(M: TLispMachine; const AName, AExpr: string);
var
  Value: TValue;
begin
  try
    Value := M.Run(AExpr);
    Check(AName, M.Truthy(Value));
  except
    on E: Exception do
    begin
      WriteLn('  ', E.ClassName, ': ', E.Message);
      Check(AName, False);
    end;
  end;
end;

procedure CheckNil(M: TLispMachine; const AName, AExpr: string);
var
  Value: TValue;
begin
  try
    Value := M.Run(AExpr);
    Check(AName, M.IsNil(Value));
  except
    on E: Exception do
    begin
      WriteLn('  ', E.ClassName, ': ', E.Message);
      Check(AName, False);
    end;
  end;
end;

function RunRaises(M: TLispMachine; const AExpr: string): Boolean;
begin
  Result := False;
  try
    M.Run(AExpr);
  except
    on ELispError do Result := True;
  end;
end;

procedure TestValuesAndReader(M: TLispMachine);
var
  A, B, C: TValue;
begin
  A := M.MakeSymbol('shared-atom');
  B := M.MakeSymbol('shared-atom');
  C := M.MakeSymbol('different-atom');
  Check('symbols_are_interned', M.Equal(A, B));
  Check('different_symbols_are_distinct', not M.Equal(A, C));
  Check('nil_is_false', M.IsNil(M.Run('nil')));
  Check('empty_list_is_nil', M.IsNil(M.Run('()')));
  Check('quote_reader_sugar', M.AsText(M.Run('''(1 2 3)')) = '(1 2 3)');
  Check('dotted_pair_reader', M.AsText(M.Run('''(1 2 . 3)')) = '(1 2 . 3)');
  Check('reader_skips_comments',
    M.AsInt(M.Run('; comment before expression' + LineEnding + '  (+ 2 3)')) = 5);
  Check('reader_rejects_trailing_expression',
    RunRaises(M, '1 2'));
  Check('reader_rejects_unclosed_list',
    RunRaises(M, '(1 2'));
end;

procedure TestConsAndPredicates(M: TLispMachine);
var
  Pair, SamePair: TValue;
begin
  Pair := M.Run('(cons 7 8)');
  Check('cons_returns_pair', M.IsCons(Pair));
  Check('car_reads_value', M.AsInt(M.Car(Pair)) = 7);
  Check('cdr_reads_value', M.AsInt(M.Cdr(Pair)) = 8);
  SamePair := Pair;
  Check('eq_preserves_pair_identity',
    M.Truthy(M.Run('(eq (quote same) (quote same))')) and M.Equal(Pair, SamePair));
  CheckTruth(M, 'eq_equal_fixnums', '(eq 9 9)');
  CheckNil(M, 'eq_unequal_fixnums', '(eq 9 10)');
  CheckTruth(M, 'atom_on_nil', '(atom nil)');
  CheckTruth(M, 'atom_on_symbol', '(atom ''x)');
  CheckNil(M, 'atom_on_pair', '(atom (cons 1 2))');
  CheckTruth(M, 'null_on_nil', '(null nil)');
  CheckNil(M, 'null_on_non_nil', '(null 1)');
end;

procedure TestSpecialFormsAndApply(M: TLispMachine);
begin
  CheckInt(M, 'arithmetic_plus', '(+ 1 2)', 3);
  CheckInt(M, 'arithmetic_minus', '(- 10 4)', 6);
  CheckInt(M, 'arithmetic_unary_minus', '(- 7)', -7);
  CheckInt(M, 'arithmetic_times', '(* 6 7)', 42);
  CheckInt(M, 'arithmetic_divide', '(/ 20 5)', 4);
  CheckInt(M, 'arithmetic_divide_truncates_to_zero', '(/ -7 2)', -3);
  CheckInt(M, 'arithmetic_nested', '(+ (* 2 3) (- 10 4))', 12);
  CheckInt(M, 'arithmetic_empty_sum', '(+)', 0);
  CheckInt(M, 'arithmetic_empty_product', '(*)', 1);
  CheckTruth(M, 'numeric_less_than', '(< 1 2)');
  CheckNil(M, 'numeric_greater_than_false', '(> 1 2)');

  CheckInt(M, 'quote_is_not_evaluated', '(car ''(9 unbound-symbol))', 9);
  CheckInt(M, 'cond_selects_first_true_clause',
    '(cond ((eq 1 2) 10) ((eq 3 3) 21) (t 30))', 21);
  CheckInt(M, 'cond_else_clause',
    '(cond ((eq 1 2) 10) (else 31))', 31);
  CheckInt(M, 'if_true_branch', '(if (< 1 2) 111 222)', 111);
  CheckInt(M, 'if_false_branch', '(if (< 2 1) 111 222)', 222);
  CheckNil(M, 'cond_without_matching_clause',
    '(cond ((eq 1 2) 10))');

  CheckInt(M, 'lambda_apply', '((lambda (x) (+ x 1)) 41)', 42);
  CheckInt(M, 'lambda_multiple_body_forms',
    '((lambda (x) (set! x 9) (+ x 1)) 4)', 10);
  CheckInt(M, 'define_value', '(define answer 42)', 42);
  CheckInt(M, 'define_then_lookup', 'answer', 42);
  CheckInt(M, 'set_bang_returns_new_value', '(set! answer 99)', 99);
  CheckInt(M, 'set_bang_updates_binding', 'answer', 99);

  CheckInt(M, 'define_function_shorthand',
    '(begin (define (increment n) (+ n 1)) (increment 8))', 9);
  CheckInt(M, 'begin_returns_last_value', '(begin 1 2 3)', 3);
  CheckInt(M, 'lexical_set_bang',
    '((lambda (x) (begin (set! x 17) x)) 3)', 17);

  CheckInt(M, 'closure_captures_lexical_environment',
    '(begin (define make-adder (lambda (x) (lambda (y) (+ x y)))) ' +
    '(define add-seven (make-adder 7)) (add-seven 5))', 12);
  CheckInt(M, 'recursive_definition_sees_global_binding',
    '(begin (define fact (lambda (n) ' +
    '(if (< n 2) 1 (* n (fact (- n 1)))))) (fact 6))', 720);
end;

procedure TestErrors(M: TLispMachine);
begin
  Check('unbound_symbol_is_error', RunRaises(M, 'unbound-name-xyz'));
  Check('primitive_arity_is_checked', RunRaises(M, '(cons 1)'));
  Check('primitive_type_is_checked', RunRaises(M, '(car 1)'));
  Check('closure_arity_is_checked',
    RunRaises(M, '((lambda (x y) (+ x y)) 1)'));
  Check('division_by_zero_is_error', RunRaises(M, '(/ 5 0)'));
  Check('arithmetic_overflow_is_error',
    RunRaises(M, '(+ 9223372036854775807 1)'));
  Check('multiplication_overflow_is_error',
    RunRaises(M, '(* 9223372036854775807 2)'));
  Check('set_unbound_symbol_is_error',
    RunRaises(M, '(set! never-defined 1)'));
end;

procedure TestHandleBuffers(M: TLispMachine);
var
  Buffer, Reused: TValue;
  Data, ReadBack: TBytes;
  OldBits: Int64;
  Raised: Boolean;
begin
  Buffer := M.AllocBuffer(16);
  Check('buffer_size', M.BufferSize(Buffer) = 16);

  SetLength(Data, 4);
  Data[0] := $11;
  Data[1] := $22;
  Data[2] := $33;
  Data[3] := $44;
  M.WriteBuffer(Buffer, 3, Data);
  ReadBack := M.ReadBuffer(Buffer, 3, 4);
  Check('buffer_write_read_roundtrip',
    (Length(ReadBack) = 4) and (ReadBack[0] = $11) and
    (ReadBack[1] = $22) and (ReadBack[2] = $33) and
    (ReadBack[3] = $44));

  Raised := False;
  try
    M.ReadBuffer(Buffer, 15, 2);
  except
    on ELispBufferError do Raised := True;
  end;
  Check('buffer_bounds_are_checked', Raised);

  OldBits := Buffer.Bits;
  M.ReleaseBuffer(Buffer);
  Raised := False;
  try
    M.ReadBuffer(Buffer, 0, 1);
  except
    on ELispBufferError do Raised := True;
  end;
  Check('released_buffer_handle_is_stale', Raised);

  Reused := M.AllocBuffer(16);
  Check('buffer_generation_changes_on_reuse', Reused.Bits <> OldBits);
  M.ReleaseBuffer(Reused);
end;

procedure TestCompactionIntegrity;
var
  M: TLispMachine;
  Gap, List, Cursor: TValue;
  Saved: array of TValue;
  Values: array of Int64;
  BeforeOffsets, AfterOffsets: array of Integer;
  Moves: TMoves;
  I, Count: Integer;
  Moved: Boolean;
begin
  M := TLispMachine.Create(1024 * 1024);
  try
    Gap := M.AllocBuffer(64);       { deliberately before the test cells }
    List := M.Run('(list 10 20 30 40 50 60)');
    Count := M.ListLength(List);
    SetLength(Saved, Count);
    SetLength(Values, Count);
    SetLength(BeforeOffsets, Count);
    SetLength(AfterOffsets, Count);

    Cursor := List;
    for I := 0 to Count - 1 do
    begin
      Saved[I] := Cursor;
      Values[I] := M.AsInt(M.Car(Cursor));
      BeforeOffsets[I] := M.HeapOffsetOf(Cursor);
      Cursor := M.Cdr(Cursor);
    end;

    M.ReleaseBuffer(Gap);
    Moves := M.Heap.Compact;
    Moved := Length(Moves) > 0;
    for I := 0 to Count - 1 do
    begin
      AfterOffsets[I] := M.HeapOffsetOf(Saved[I]);
      if AfterOffsets[I] <> BeforeOffsets[I] then
        Moved := True;
      Check('cons_value_survives_compaction_' + IntToStr(I),
        M.AsInt(M.Car(Saved[I])) = Values[I]);
    end;
    Check('compaction_really_moved_a_live_cons', Moved);
    Check('all_cons_cells_keep_their_heap_handles',
      M.Equal(Saved[0], List));
    M.Heap.CheckInvariants;
    Check('heap_invariants_after_compaction', True);
    CheckInt(M, 'evaluation_after_compaction', '(+ 20 22)', 42);
  finally
    M.Free;
  end;
end;

var
  Machine: TLispMachine;
begin
  WriteLn('=== Step 1: ulisp_core ===');
  Machine := TLispMachine.Create(2 * 1024 * 1024);
  try
    TestValuesAndReader(Machine);
    TestConsAndPredicates(Machine);
    TestSpecialFormsAndApply(Machine);
    TestErrors(Machine);
    TestHandleBuffers(Machine);
  finally
    Machine.Free;
  end;
  TestCompactionIntegrity;

  WriteLn(Format('ULISP_CORE_TESTS=%d passed, %d failed', [Passed, Failed]));
  if Failed <> 0 then
    Halt(1);
  WriteLn('ULISP_CORE_TEST=PASS');
end.
