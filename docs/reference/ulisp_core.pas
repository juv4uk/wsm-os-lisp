unit ulisp_core;

{ Ядро Лісп-машини: теговані комірки, атоми, cons, eval/apply.

  ЧИСТА КІМНАТА: жодного рядка з чужого коду. Структура й семантика —
  власні, описані в docs/GUI-CLEANROOM-SPEC.uk.md.

  КЛЮЧОВЕ РІШЕННЯ. Комірки cons живуть НЕ в звичайному масиві, а в блоці
  купи (uheap.pas), доступ до якого йде через handle. Саме тому ущільнення
  купи не ламає посилань: handle лишається тим самим, змінюється лише
  зсув у мастер-вказівнику.

  Тег зберігається в трьох молодших бітах 32-бітного слова:
    0 Nil, 1 Int, 2 Symbol, 3 Cons, 4 PrimFn, 5 Closure, 6 HandleBuf }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, uheap;

type
  TCell = UInt32;

  ELispError = class(Exception);

  { Комірка cons: два 32-бітні слова. }
  TConsRec = record
    Car: TCell;
    Cdr: TCell;
  end;

const
  TAG_MASK = 7;
  TAG_NIL = 0;
  TAG_INT = 1;
  TAG_SYMBOL = 2;
  TAG_CONS = 3;
  TAG_PRIM = 4;
  TAG_CLOSURE = 5;
  TAG_HANDLE = 6;

  { Int зберігається зі зсувом на 3 біти, тому діапазон 29-бітний знаковий. }
  INT_MAX = 268435455;
  INT_MIN = -268435456;

  NIL_CELL: TCell = TAG_NIL;

type
  { Closure: список параметрів, тіло, середовище. }
  TClosureRec = record
    Params: TCell;
    Body: TCell;
    Env: TCell;
  end;

  TLisp = class
  private
    FHeap: THeap;
    FConsHandle: Integer;      { блок купи, у якому лежить арена cons }
    FConsCount: Integer;
    FConsCap: Integer;
    FAtoms: array of string;   { індекс = номер символу }
    FClosures: array of TClosureRec;
    FPrims: array of string;   { імена примітивів }
    FGlobal: TCell;            { alist глобальних зв'язувань }

    function ReadCons(AIndex: Integer): TConsRec;
    procedure WriteCons(AIndex: Integer; const R: TConsRec);
    function GrowConsArena: Boolean;
    procedure AddPrim(const AName: string);
  public
    constructor Create(AHeapBytes: Integer);
    destructor Destroy; override;

    { ── побудова значень ── }
    function MakeInt(AValue: Int64): TCell;
    function MakeSym(const AName: string): TCell;
    function Cons(const A, B: TCell): TCell;
    function Car(const A: TCell): TCell;
    function Cdr(const A: TCell): TCell;

    { ── предикати ── }
    function IsNil(const A: TCell): Boolean;
    function IsInt(const A: TCell): Boolean;
    function IsSym(const A: TCell): Boolean;
    function IsCons(const A: TCell): Boolean;
    function TagOf(const A: TCell): Integer;
    function IntValue(const A: TCell): Int64;
    function SymName(const A: TCell): string;

    { ── обчислення ── }
    function Eval(const A: TCell; Env: TCell): TCell;
    function Apply(const Fn: TCell; const Args: array of TCell; Env: TCell): TCell;

    { ── службове ── }
    function ConsCount: Integer;
    procedure Compact;
    function HeapHandle: Integer;
    function HeapUsed: Integer;

    { Розбір і друк — мінімальні, для тестів і REPL. }
    function Parse(const AText: string): TCell;
    function Print(const A: TCell): string;

    { Вбудовані примітиви реєструються тут. }
    procedure InstallPrimitives;

    property Global: TCell read FGlobal;
  end;

implementation

{ ── допоміжне ──────────────────────────────────────────────────────────── }

function EncodeInt(AValue: Int64): TCell;
begin
  if (AValue > INT_MAX) or (AValue < INT_MIN) then
    raise ELispError.CreateFmt('ціле %d поза 29-бітним діапазоном', [AValue]);
  Result := TCell((AValue shl 3) or TAG_INT);
end;

function DecodeInt(AValue: TCell): Int64;
begin
  Result := Int64(Int32(AValue)) shr 3;
end;

function MakeTagged(ATag: Integer; APayload: Integer): TCell;
begin
  Result := TCell((APayload shl 3) or TCell(ATag));
end;

function PayloadOf(AValue: TCell): Integer;
begin
  Result := Integer(AValue shr 3);
end;

{ ── TLisp ──────────────────────────────────────────────────────────────── }

constructor TLisp.Create(AHeapBytes: Integer);
begin
  inherited Create;
  FHeap := THeap.Create(AHeapBytes);
  FConsCap := 64;
  FConsHandle := FHeap.Alloc(FConsCap * SizeOf(TConsRec));
  FConsCount := 0;
  SetLength(FAtoms, 0);
  SetLength(FClosures, 0);
  SetLength(FPrims, 0);
  FGlobal := NIL_CELL;
end;

destructor TLisp.Destroy;
begin
  FHeap.Free;
  inherited Destroy;
end;

function TLisp.ReadCons(AIndex: Integer): TConsRec;
var
  Raw: TBytes;
  I: Integer;
begin
  if (AIndex < 0) or (AIndex >= FConsCount) then
    raise ELispError.CreateFmt('cons %d поза ареною', [AIndex]);
  Raw := FHeap.ReadBytes(FConsHandle, (AIndex + 1) * SizeOf(TConsRec));
  I := AIndex * SizeOf(TConsRec);
  Move(Raw[I], Result, SizeOf(TConsRec));
end;

procedure TLisp.WriteCons(AIndex: Integer; const R: TConsRec);
var
  Raw: TBytes;
  I: Integer;
begin
  if (AIndex < 0) or (AIndex >= FConsCap) then
    raise ELispError.CreateFmt('cons %d поза місткістю', [AIndex]);
  { Читаємо весь блок, правимо свої 8 байтів, пишемо назад: у купі немає
    часткового запису за зсувом. }
  Raw := FHeap.ReadBytes(FConsHandle, FConsCap * SizeOf(TConsRec));
  I := AIndex * SizeOf(TConsRec);
  Move(R, Raw[I], SizeOf(TConsRec));
  FHeap.WriteBytes(FConsHandle, Raw);
end;

function TLisp.GrowConsArena: Boolean;
var
  OldRaw, NewRaw: TBytes;
  NewHandle: Integer;
begin
  { Нова арена більшого розміру; старі комірки переносимо. }
  NewHandle := FHeap.Alloc(FConsCap * 2 * SizeOf(TConsRec));
  OldRaw := FHeap.ReadBytes(FConsHandle, FConsCap * SizeOf(TConsRec));
  NewRaw := FHeap.ReadBytes(NewHandle, FConsCap * 2 * SizeOf(TConsRec));
  Move(OldRaw[0], NewRaw[0], Length(OldRaw));
  FHeap.WriteBytes(NewHandle, NewRaw);
  FHeap.Release(FConsHandle);
  FConsHandle := NewHandle;
  FConsCap := FConsCap * 2;
  Result := True;
end;

function TLisp.MakeInt(AValue: Int64): TCell;
begin
  Result := EncodeInt(AValue);
end;

function TLisp.MakeSym(const AName: string): TCell;
var
  I: Integer;
begin
  for I := 0 to High(FAtoms) do
    if FAtoms[I] = AName then
      Exit(MakeTagged(TAG_SYMBOL, I));
  SetLength(FAtoms, Length(FAtoms) + 1);
  FAtoms[High(FAtoms)] := AName;
  Result := MakeTagged(TAG_SYMBOL, High(FAtoms));
end;

function TLisp.Cons(const A, B: TCell): TCell;
var
  R: TConsRec;
begin
  if FConsCount >= FConsCap then
    GrowConsArena;
  R.Car := A;
  R.Cdr := B;
  WriteCons(FConsCount, R);
  Result := MakeTagged(TAG_CONS, FConsCount);
  Inc(FConsCount);
end;

function TLisp.Car(const A: TCell): TCell;
begin
  if TagOf(A) <> TAG_CONS then
    raise ELispError.Create('car: не cons');
  Result := ReadCons(PayloadOf(A)).Car;
end;

function TLisp.Cdr(const A: TCell): TCell;
begin
  if TagOf(A) <> TAG_CONS then
    raise ELispError.Create('cdr: не cons');
  Result := ReadCons(PayloadOf(A)).Cdr;
end;

function TLisp.TagOf(const A: TCell): Integer;
begin
  Result := Integer(A and TAG_MASK);
end;

function TLisp.IsNil(const A: TCell): Boolean;
begin
  Result := TagOf(A) = TAG_NIL;
end;

function TLisp.IsInt(const A: TCell): Boolean;
begin
  Result := TagOf(A) = TAG_INT;
end;

function TLisp.IsSym(const A: TCell): Boolean;
begin
  Result := TagOf(A) = TAG_SYMBOL;
end;

function TLisp.IsCons(const A: TCell): Boolean;
begin
  Result := TagOf(A) = TAG_CONS;
end;

function TLisp.IntValue(const A: TCell): Int64;
begin
  if TagOf(A) <> TAG_INT then
    raise ELispError.Create('не ціле');
  Result := DecodeInt(A);
end;

function TLisp.SymName(const A: TCell): string;
begin
  if TagOf(A) <> TAG_SYMBOL then
    raise ELispError.Create('не символ');
  Result := FAtoms[PayloadOf(A)];
end;

function TLisp.ConsCount: Integer;
begin
  Result := FConsCount;
end;

procedure TLisp.Compact;
begin
  FHeap.Compact;
end;

function TLisp.HeapHandle: Integer;
begin
  Result := FConsHandle;
end;

function TLisp.HeapUsed: Integer;
begin
  Result := FHeap.UsedBytes;
end;

{ ── середовище: alist пар (символ . значення) ──────────────────────────── }

function EnvLookup(M: TLisp; Env: TCell; const Name: TCell): TCell;
var
  Cur, Pair: TCell;
begin
  Cur := Env;
  while not M.IsNil(Cur) do
  begin
    Pair := M.Car(Cur);
    if M.Car(Pair) = Name then
      Exit(M.Cdr(Pair));
    Cur := M.Cdr(Cur);
  end;
  Result := NIL_CELL;
end;

function EnvBind(M: TLisp; Env: TCell; const Name, Value: TCell): TCell;
begin
  Result := M.Cons(M.Cons(Name, Value), Env);
end;

{ ── Eval ───────────────────────────────────────────────────────────────── }

function TLisp.Eval(const A: TCell; Env: TCell): TCell;
var
  Head, Args, Rest, Fn: TCell;
  Name, Params, Body: string;
  ClosureIdx: Integer;
  Values: array of TCell;
  N, I: Integer;
  NewEnv: TCell;
begin
  if TagOf(A) = TAG_SYMBOL then
    Exit(EnvLookup(Self, Env, A));
  if TagOf(A) <> TAG_CONS then
    Exit(A);

  Head := Car(A);
  Args := Cdr(A);

  { Спеціальні форми — не обчислюють аргументів. }
  if TagOf(Head) = TAG_SYMBOL then
  begin
    Name := SymName(Head);

    if Name = 'quote' then
      Exit(Car(Args));

    if Name = 'define' then
    begin
      if TagOf(Car(Args)) <> TAG_SYMBOL then
        raise ELispError.Create('define: перший аргумент має бути символом');
      Values := [Eval(Car(Cdr(Args)), Env)];
      FGlobal := EnvBind(Self, FGlobal, Car(Args), Values[0]);
      Exit(Values[0]);
    end;

    if Name = 'set!' then
    begin
      Rest := EnvLookup(Self, Env, Car(Args));
      if IsNil(Rest) then
        raise ELispError.Create('set!: незв''язаний символ');
      FGlobal := EnvBind(Self, FGlobal, Car(Args), Eval(Car(Cdr(Args)), Env));
      Exit(Eval(Car(Cdr(Args)), Env));
    end;

    if Name = 'if' then
    begin
      if not IsNil(Eval(Car(Args), Env)) then
        Exit(Eval(Car(Cdr(Args)), Env));
      Exit(Eval(Car(Cdr(Cdr(Args))), Env));
    end;

    if Name = 'lambda' then
    begin
      SetLength(FClosures, Length(FClosures) + 1);
      ClosureIdx := High(FClosures);
      FClosures[ClosureIdx].Params := Car(Args);
      FClosures[ClosureIdx].Body := Car(Cdr(Args));
      FClosures[ClosureIdx].Env := Env;
      Exit(MakeTagged(TAG_CLOSURE, ClosureIdx));
    end;
  end;

  { Звичайний виклик: обчислити голову й аргументи. }
  Fn := Eval(Head, Env);
  SetLength(Values, 0);
  N := 0;
  Rest := Args;
  while not IsNil(Rest) do
  begin
    SetLength(Values, N + 1);
    Values[N] := Eval(Car(Rest), Env);
    Inc(N);
    Rest := Cdr(Rest);
  end;
  Result := Apply(Fn, Values, Env);
end;

function TLisp.Apply(const Fn: TCell; const Args: array of TCell; Env: TCell): TCell;
var
  PrimName: string;
  I: Integer;
  Sum: Int64;
  Params, Rest, Val: TCell;
  NewEnv: TCell;
begin
  { Примітив — символ, який є в таблиці примітивів. }
  if TagOf(Fn) = TAG_PRIM then
  begin
    PrimName := FPrims[PayloadOf(Fn)];

    if PrimName = 'cons' then
      Exit(Cons(Args[0], Args[1]));
    if PrimName = 'car' then
      Exit(Car(Args[0]));
    if PrimName = 'cdr' then
      Exit(Cdr(Args[0]));
    if PrimName = 'eq' then
    begin
      if Args[0] = Args[1] then
        Exit(MakeSym('t'));
      Exit(NIL_CELL);
    end;
    if PrimName = 'atom' then
    begin
      if TagOf(Args[0]) <> TAG_CONS then
        Exit(MakeSym('t'));
      Exit(NIL_CELL);
    end;
    if PrimName = 'list' then
    begin
      Result := NIL_CELL;
      for I := High(Args) downto 0 do
        Result := Cons(Args[I], Result);
      Exit;
    end;
    if PrimName = 'null' then
    begin
      if IsNil(Args[0]) then
        Exit(MakeSym('t'));
      Exit(NIL_CELL);
    end;
    if PrimName = '+' then
    begin
      Sum := 0;
      for I := 0 to High(Args) do
        Sum := Sum + IntValue(Args[I]);
      Exit(MakeInt(Sum));
    end;
    if PrimName = '-' then
    begin
      if Length(Args) = 1 then
        Exit(MakeInt(-IntValue(Args[0])));
      Sum := IntValue(Args[0]);
      for I := 1 to High(Args) do
        Sum := Sum - IntValue(Args[I]);
      Exit(MakeInt(Sum));
    end;
    if PrimName = '*' then
    begin
      Sum := 1;
      for I := 0 to High(Args) do
        Sum := Sum * IntValue(Args[I]);
      Exit(MakeInt(Sum));
    end;
    raise ELispError.CreateFmt('невідомий примітив %s', [PrimName]);
  end;

  if TagOf(Fn) = TAG_CLOSURE then
  begin
    NewEnv := FClosures[PayloadOf(Fn)].Env;
    Params := FClosures[PayloadOf(Fn)].Params;
    I := 0;
    Rest := Params;
    while not IsNil(Rest) do
    begin
      Val := Args[I];
      NewEnv := EnvBind(Self, NewEnv, Car(Rest), Val);
      Inc(I);
      Rest := Cdr(Rest);
    end;
    Exit(Eval(FClosures[PayloadOf(Fn)].Body, NewEnv));
  end;

  raise ELispError.Create('виклик не функції');
end;

procedure TLisp.AddPrim(const AName: string);
begin
  SetLength(FPrims, Length(FPrims) + 1);
  FPrims[High(FPrims)] := AName;
  FGlobal := EnvBind(Self, FGlobal, MakeSym(AName),
    MakeTagged(TAG_PRIM, High(FPrims)));
end;

procedure TLisp.InstallPrimitives;
begin
  AddPrim('cons');
  AddPrim('car');
  AddPrim('cdr');
  AddPrim('eq');
  AddPrim('atom');
  AddPrim('list');
  AddPrim('null');
  AddPrim('+');
  AddPrim('-');
  AddPrim('*');
  MakeSym('t');
end;

{ ── друк ───────────────────────────────────────────────────────────────── }

function TLisp.Print(const A: TCell): string;
begin
  case TagOf(A) of
    TAG_NIL: Result := 'nil';
    TAG_INT: Result := IntToStr(DecodeInt(A));
    TAG_SYMBOL: Result := FAtoms[PayloadOf(A)];
    TAG_PRIM: Result := '#<prim ' + FPrims[PayloadOf(A)] + '>';
    TAG_CLOSURE: Result := '#<closure>';
    TAG_CONS: Result := '(' + Print(Car(A)) + ' . ' + Print(Cdr(A)) + ')';
  else
    Result := '#<unknown>';
  end;
end;

{ ── розбір ─────────────────────────────────────────────────────────────── }

procedure SkipSpace(const AText: string; var APos: Integer);
begin
  while (APos <= Length(AText)) and (AText[APos] = ' ') do
    Inc(APos);
end;

function ReadToken(const AText: string; var APos: Integer): string;
var
  Start: Integer;
begin
  SkipSpace(AText, APos);
  Start := APos;
  while (APos <= Length(AText)) and (AText[APos] <> ' ')
    and (AText[APos] <> '(') and (AText[APos] <> ')') do
    Inc(APos);
  Result := Copy(AText, Start, APos - Start);
end;

function IsNumberToken(const AToken: string): Boolean;
var
  I, Start: Integer;
begin
  Result := False;
  if AToken = '' then
    Exit;
  Start := 1;
  if AToken[1] = '-' then
    Start := 2;
  if Start > Length(AToken) then
    Exit;
  for I := Start to Length(AToken) do
    if not (AToken[I] in ['0'..'9']) then
      Exit;
  Result := True;
end;

function ParseExpr(M: TLisp; const AText: string; var APos: Integer): TCell;
var
  Token: string;
  Items: array of TCell;
  N, I: Integer;
  Tail: TCell;
begin
  SkipSpace(AText, APos);
  if APos > Length(AText) then
    raise ELispError.Create('Parse: neochikuvanyi kinets');

  if AText[APos] = ')' then
    raise ELispError.Create('Parse: zayva duzhka');

  if AText[APos] = #39 then
  begin
    Inc(APos);
    Exit(M.Cons(M.MakeSym('quote'), M.Cons(ParseExpr(M, AText, APos), NIL_CELL)));
  end;

  if AText[APos] = '(' then
  begin
    Inc(APos);
    SetLength(Items, 0);
    N := 0;
    while True do
    begin
      SkipSpace(AText, APos);
      if APos > Length(AText) then
        raise ELispError.Create('Parse: nezakryta duzhka');
      if AText[APos] = ')' then
      begin
        Inc(APos);
        Break;
      end;
      SetLength(Items, N + 1);
      Items[N] := ParseExpr(M, AText, APos);
      Inc(N);
    end;
    Tail := NIL_CELL;
    for I := N - 1 downto 0 do
      Tail := M.Cons(Items[I], Tail);
    Exit(Tail);
  end;

  Token := ReadToken(AText, APos);
  if Token = '' then
    raise ELispError.Create('Parse: porozhniy token');
  if IsNumberToken(Token) then
    Exit(M.MakeInt(StrToInt64(Token)));
  if Token = 'nil' then
    Exit(NIL_CELL);
  Result := M.MakeSym(Token);
end;

function TLisp.Parse(const AText: string): TCell;
var
  Pos: Integer;
begin
  Pos := 1;
  Result := ParseExpr(Self, AText, Pos);
  SkipSpace(AText, Pos);
  if Pos <= Length(AText) then
    raise ELispError.Create('Parse: zayvi symvoly pislya vyrazu');
end;

end.
