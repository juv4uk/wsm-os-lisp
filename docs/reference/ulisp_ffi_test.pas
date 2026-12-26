program ulisp_ffi_test;
{ Тести моста FFI: 27 входів (docs/FFI-SPEC-27.md).

  Головне, що тут доводиться: межа FFI не пропускає сирих покажчиків, а
  некоректні входи дають nil, а не аварію.
}
{$mode objfpc}{$H+}

uses
  SysUtils, uheap, ulisp_core, ulisp_ffi;

var
  Failures: LongInt = 0;

procedure Check(const AName: string; ACondition: Boolean);
begin
  if ACondition then
    WriteLn('  ok   ', AName)
  else
  begin
    WriteLn('  FAIL ', AName);
    Inc(Failures);
  end;
end;

procedure TestTable;
var
  i: Integer;
  e: TFFIEntry;
  names: array[0..FFI_COUNT - 1] of string;
begin
  WriteLn('--- таблиця 27 входів ---');
  Check('рівно 27 входів', FFI_COUNT = 27);
  for i := 0 to FFI_COUNT - 1 do
  begin
    e := FFITable(i);
    names[i] := e.Name;
    Check('рядок ' + IntToStr(i) + ' (' + e.Name + '): id = індекс', e.Id = i);
    Check('рядок ' + IntToStr(i) + ': імʼя не порожнє', e.Name <> '');
    Check('рядок ' + IntToStr(i) + ': знаходиться за імʼям', FFIFind(e.Name) = i);
  end;
end;

procedure TestSelfTest;
var
  msg: string;
begin
  WriteLn('--- самоперевірка 27 входів ---');
  msg := FFISelfTest;
  if msg = '' then
    Check('усі 27 входів поводяться за специфікацією', True)
  else
  begin
    Check('усі 27 входів поводяться за специфікацією', False);
    WriteLn('       причина: ', msg);
  end;
end;

{ Межа: назовні не має витікати нічого, крім чисел, символів і cons-ів. }
procedure TestNoRawPointers;
var
  L: TLisp;
  F: TFFI;
  v: TCell;
begin
  WriteLn('--- межа FFI ---');
  L := TLisp.Create;
  F := TFFI.Create(L);
  try
    v := F.Call(ffWCreate, L.ListOf([L.MakeInt(0), L.MakeInt(0),
      L.MakeInt(8), L.MakeInt(8)]));
    Check('w-create повертає число', L.IsInt(v));

    v := F.Call(ffWVisibleRegion, L.ListOf([L.MakeInt(0)]));
    Check('w-visible-region повертає число', L.IsInt(v));

    v := F.Call(ffWList, L.MakeNil);
    Check('w-list повертає список або nil', L.IsCons(v) or L.IsNil(v));

    v := F.Call(ffRgnContains, L.ListOf([L.MakeInt(0), L.MakeInt(1), L.MakeInt(1)]));
    Check('rgn-contains повертає символ або nil', L.IsSym(v) or L.IsNil(v));
  finally
    F.Free;
    L.Free;
  end;
end;

begin
  WriteLn('=== ulisp_ffi: міст FFI, 27 входів ===');
  TestTable;
  TestSelfTest;
  TestNoRawPointers;
  WriteLn;
  if Failures = 0 then
  begin
    WriteLn('ULISP_FFI_TEST=PASS');
    Halt(0);
  end;
  WriteLn('ULISP_FFI_TEST=FAIL (', Failures, ')');
  Halt(1);
end.
