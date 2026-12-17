program EnvelopeProbe;
{$mode objfpc}
type TBlock = array[0..511] of Byte;
const
  Magic: array[0..7] of Byte = (87,83,77,69,78,86,48,49);
  Payload: array[0..15] of Byte = (83,69,78,83,45,81,54,66,45,80,65,89,76,79,65,68);
  HeaderBytes = 32;
  PayloadBytes = 16;
procedure Put32(var B: TBlock; Offset: Integer; Value: LongWord);
var I: Integer;
begin for I:=0 to 3 do B[Offset+I]:=Byte((Value shr (I*8)) and $FF); end;
function Get32(const B: TBlock; Offset: Integer): LongWord;
var I: Integer;
begin Result:=0; for I:=0 to 3 do Result:=Result or (LongWord(B[Offset+I]) shl (I*8)); end;
function Fnv1a32(const B: TBlock; N: LongWord): LongWord;
var I: LongWord;
begin
  Result:=$811C9DC5;
  for I:=0 to N-1 do begin Result:=Result xor LongWord(B[HeaderBytes+I]); Result:=Result*$01000193; end;
end;
function Valid(const B: TBlock): Boolean;
var I: Integer; N: LongWord;
begin
  Result:=False;
  for I:=0 to 7 do if B[I]<>Magic[I] then Exit;
  if Get32(B,8)<>1 then Exit;
  if Get32(B,12)<>HeaderBytes then Exit;
  N:=Get32(B,16);
  if N<>PayloadBytes then Exit;
  if N>512-HeaderBytes then Exit;
  for I:=24 to 31 do if B[I]<>0 then Exit;
  Result:=Get32(B,20)=Fnv1a32(B,N);
end;
procedure MakeValid(var B: TBlock);
var I: Integer;
begin
  FillChar(B,SizeOf(B),0);
  for I:=0 to 7 do B[I]:=Magic[I];
  Put32(B,8,1); Put32(B,12,HeaderBytes); Put32(B,16,PayloadBytes);
  for I:=0 to PayloadBytes-1 do B[HeaderBytes+I]:=Payload[I];
  Put32(B,20,Fnv1a32(B,PayloadBytes));
end;
var B,T: TBlock; Rejected: LongWord; Checksum: LongWord;
begin
  Rejected:=0; MakeValid(B); if not Valid(B) then Halt(1);
  T:=B; T[0]:=T[0] xor 1; if not Valid(T) then Inc(Rejected);
  T:=B; Put32(T,8,2); if not Valid(T) then Inc(Rejected);
  T:=B; Put32(T,12,31); if not Valid(T) then Inc(Rejected);
  T:=B; Put32(T,16,481); if not Valid(T) then Inc(Rejected);
  T:=B; T[20]:=T[20] xor 1; if not Valid(T) then Inc(Rejected);
  T:=B; T[HeaderBytes]:=T[HeaderBytes] xor 1; if not Valid(T) then Inc(Rejected);
  Checksum:=Get32(B,20);
  if (Rejected<>6) or (Checksum<>$65744427) then Halt(2);
  WriteLn('envelope=pass negatives=6 checksum=65744427');
end.
