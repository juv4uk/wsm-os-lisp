program ulisp_ffi_test;
{ Прогін самоперевірок Кроку 2: ядро + міст FFI. Код виходу 0 — успіх. }
{$mode objfpc}{$H+}
uses
  SysUtils, UHeap, Region, Surface, ViewTree, Desktop, ULispCore, ULispFfi;
var
  Fails: Integer;

procedure Run(const Name, Msg: string);
begin
  if Msg = '' then
    WriteLn('  OK    ', Name)
  else
  begin
    WriteLn('  FAIL  ', Name, ': ', Msg);
    Inc(Fails);
  end;
end;

begin
  Fails := 0;
  WriteLn('Крок 2 — міст FFI');
  WriteLn('-----------------');
  Run('UHeap', HeapSelfTest);
  Run('ULispCore', CoreSelfTest);
  Run('ULispFfi (27 функцій)', FFISelfTest);
  WriteLn('-----------------');
  if Fails = 0 then
  begin
    WriteLn('Усі перевірки пройдено.');
    Halt(0);
  end;
  WriteLn('Невдач: ', Fails);
  Halt(1);
end.
