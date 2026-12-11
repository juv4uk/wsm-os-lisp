program artifact_test;
{ Тест конверта CML-артефакту (Line B, Issue #125).

  Перевіряє політику прийняття: реальний конверт приймається, а кожен
  негативний випадок дає СВІЙ іменований код відмови, а не загальну
  помилку. Код виходу 1, якщо хоч одна перевірка не збіглася. }
{$mode objfpc}{$H+}

uses
  SysUtils, uartifact;

var
  Failures: Integer;

procedure Run(const Name, Message: string);
begin
  if Message = '' then
  begin
    WriteLn('  OK    ', Name);
    Exit;
  end;
  WriteLn('  FAIL  ', Name, ': ', Message);
  Inc(Failures);
end;

begin
  Failures := 0;
  WriteLn('Перевірка конверта CML-артефакту');
  WriteLn('--------------------------------');

  Run('ArtifactSelfTest', ArtifactSelfTest);

  WriteLn('--------------------------------');
  if Failures = 0 then
  begin
    WriteLn('Усі перевірки пройдено.');
    Halt(0);
  end;
  WriteLn('Невдач: ', Failures);
  Halt(1);
end.
