program ulisp_test;
{ Прогін самоперевірок Кроку 1: купа і ядро. Код виходу 0 — успіх. }
{$mode objfpc}{$H+}
uses
  SysUtils, UHeap, ULispCore;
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
  WriteLn('Крок 1 — ядро Лісп-машини');
  WriteLn('-------------------------');
  Run('UHeap  (купа, ущільнення)', HeapSelfTest);
  Run('ULispCore (Eval/Apply)', CoreSelfTest);
  WriteLn('-------------------------');
  if Fails = 0 then
  begin
    WriteLn('Усі перевірки пройдено.');
    Halt(0);
  end;
  WriteLn('Невдач: ', Fails);
  Halt(1);
end.
