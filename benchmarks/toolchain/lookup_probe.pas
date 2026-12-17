program BoundedLookupProbe;
{$mode objfpc}
const EntryCount=256; NegativeCount=16;
type
  TEntry=record Key: LongWord; Value: LongWord; end;
  TTable=array[0..EntryCount-1] of TEntry;
function FindValue(const A: TTable; Key: LongWord; var Value: LongWord): Boolean;
var I: Integer;
begin
  Result:=False;
  for I:=0 to EntryCount-1 do
    if A[I].Key=Key then begin Value:=A[I].Value; Result:=True; Exit; end;
end;
var A: TTable; I: Integer; Value,Checksum,Hits,Misses: LongWord;
begin
  Checksum:=0; Hits:=0; Misses:=0;
  for I:=0 to EntryCount-1 do begin
    A[I].Key:=LongWord(I)*3+1;
    A[I].Value:=LongWord(I)*7+5;
  end;
  for I:=0 to EntryCount-1 do begin
    Value:=0;
    if not FindValue(A,LongWord(I)*3+1,Value) then Halt(1);
    if Value<>LongWord(I)*7+5 then Halt(1);
    Checksum:=Checksum+Value; Inc(Hits);
  end;
  for I:=0 to NegativeCount-1 do begin
    Value:=0;
    if FindValue(A,LongWord(I)*3+2,Value) then Halt(2);
    Inc(Misses);
  end;
  if (Checksum<>229760) or (Hits<>EntryCount) or (Misses<>NegativeCount) then Halt(3);
  WriteLn('table=pass hits=256 misses=16 checksum=229760');
end.
