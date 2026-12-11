unit ULispCore;
{ Ядро Лісп-машини: теговані значення, символи, cons-комірки, Eval/Apply.

  Значення — це пара (тег, вантаж), а не вказівник. Для cons вантаж — це
  HANDLE у купі, тобто індекс, а не адреса. Тому ущільнення купи не ламає
  жодного посилання: handle лишається тим самим, змінюється лише таблиця
  всередині купи.

  Це не академічна дрібниця: саме через індекси замість покажчиків межа
  FFI лишається безпечною — назовні не витікає жодна адреса.

  Область видимості лексична: замикання зберігає своє середовище, а виклик
  розширює саме його, а не поточне середовище виклику.

  Реалізація незалежна: жодного рядка з оригінальних джерел Apple. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, UHeap;

const
  MAX_SYMBOLS = 512;
  MAX_CLOSURES = 256;
  MAX_NAME_LEN = 31;

type
  TTag = (tgNil, tgInt, tgSym, tgCons, tgPrim, tgClosure, tgBuf, tgFfi);

  TValue = record
    Tag: TTag;
    Payload: Int64;      { число, індекс символа, handle cons, індекс тощо }
  end;

  TPrimId = (prCons, prCar, prCdr, prEq, prAtom, prAdd, prSub, prMul,
             prDiv, prLt, prNull, prList, prPrint);

  TClosure = record
    Params: TValue;      { список символів }
    Body: TValue;        { список форм }
    Env: TValue;         { середовище визначення }
    Used: Boolean;
  end;

  PMachine = ^TMachine;
  TMachine = record
    Heap: THeap;
    Symbols: array[0..MAX_SYMBOLS - 1] of string[MAX_NAME_LEN];
    SymbolCount: Integer;
    Closures: array[0..MAX_CLOSURES - 1] of TClosure;
    Global: TValue;      { аліст глобальних зв'язувань }
    Steps: Int64;        { лічильник кроків Eval, захист від зациклення }
    StepLimit: Int64;
    Out: string;         { накопичений вивід print }
  end;

function MakeNil: TValue;
function MakeInt(V: Int64): TValue;
function MakeSym(Id: Integer): TValue;
function MakeCons(Handle: Integer): TValue;
{ Зовнішні функції викликаються через хук. Так ulisp_core не імпортує
  ulisp_ffi, і циклічної залежності між модулями не виникає. }
type
  TFfiHook = function(var M: TMachine; FnId: Integer;
    const Args: TValue): TValue;

var
  GFiHook: TFfiHook = nil;

function MakeFfi(Id: Integer): TValue;
function MakePrim(Id: TPrimId): TValue;

function IsNil(const V: TValue): Boolean;
function IsInt(const V: TValue): Boolean;
function IsSym(const V: TValue): Boolean;
function IsCons(const V: TValue): Boolean;

{ Ініціалізація машини. }
procedure MachineInit(var M: TMachine);

{ Встановлює вбудовані примітиви в глобальне середовище.
  Оголошено тут, бо нею користується і сам юніт, і міст FFI. }
procedure InstallGlobals(var M: TMachine);

{ Інтернування: повертає індекс символа, створюючи його за потреби. }
function Intern(var M: TMachine; const Name: string): Integer;

{ Базові операції над cons. }
function ConsNew(var M: TMachine; const A, D: TValue): TValue;
function CarOf(var M: TMachine; const V: TValue): TValue;
function CdrOf(var M: TMachine; const V: TValue): TValue;
function ConsSetCar(var M: TMachine; const V, NewCar: TValue): Boolean;
function ConsSetCdr(var M: TMachine; const V, NewCdr: TValue): Boolean;

{ Читання й друк. }
function ReadForm(var M: TMachine; const S: string): TValue;
function PrintForm(var M: TMachine; const V: TValue): string;

{ Обчислення. }
function Eval(var M: TMachine; const Form, Env: TValue): TValue;
function ApplyFn(var M: TMachine; const Fn, Args: TValue): TValue;

{ Додає зв'язування в середовище. Потрібне мосту FFI. }
function Bind(var M: TMachine; const Sym, Val, Env: TValue): TValue;

{ Розбір і обчислення одного виразу. Повертає результат друку. }
function EvalString(var M: TMachine; const Src: string; out Ok: Boolean): string;

{ Самоперевірка ядра. Порожній рядок означає успіх. }
function CoreSelfTest: string;

implementation

function MakeNil: TValue;
begin
  Result.Tag := tgNil;
  Result.Payload := 0;
end;

function MakeInt(V: Int64): TValue;
begin
  Result.Tag := tgInt;
  Result.Payload := V;
end;

function MakeSym(Id: Integer): TValue;
begin
  Result.Tag := tgSym;
  Result.Payload := Id;
end;

function MakeCons(Handle: Integer): TValue;
begin
  Result.Tag := tgCons;
  Result.Payload := Handle;
end;

function MakeFfi(Id: Integer): TValue;
begin
  Result.Tag := tgFfi;
  Result.Payload := Id;
end;

function MakePrim(Id: TPrimId): TValue;
begin
  Result.Tag := tgPrim;
  Result.Payload := Ord(Id);
end;

function IsNil(const V: TValue): Boolean;
begin
  Result := V.Tag = tgNil;
end;

function IsInt(const V: TValue): Boolean;
begin
  Result := V.Tag = tgInt;
end;

function IsSym(const V: TValue): Boolean;
begin
  Result := V.Tag = tgSym;
end;

function IsCons(const V: TValue): Boolean;
begin
  Result := V.Tag = tgCons;
end;

procedure MachineInit(var M: TMachine);
var
  I: Integer;
begin
  HeapInit;
  M.Heap := Default(THeap);
  { Обнуляємо купу вручну: Default дає нулі, але CellOwner має бути -1. }
  for I := 0 to MAX_CELLS - 1 do
    M.Heap.CellOwner[I] := -1;
  for I := 0 to MAX_HANDLES - 1 do
  begin
    M.Heap.HandleCell[I] := -1;
    M.Heap.HandleUsed[I] := False;
    M.Heap.HandleLocked[I] := False;
  end;
  M.Heap.UsedCells := 0;
  M.Heap.Moves := 0;
  M.Heap.Compactions := 0;

  M.SymbolCount := 0;
  for I := 0 to MAX_CLOSURES - 1 do
    M.Closures[I].Used := False;
  M.Global := MakeNil;
  M.Steps := 0;
  M.StepLimit := 1000000;
  M.Out := '';
end;

function Intern(var M: TMachine; const Name: string): Integer;
var
  I: Integer;
begin
  for I := 0 to M.SymbolCount - 1 do
    if M.Symbols[I] = Name then
      Exit(I);
  if M.SymbolCount >= MAX_SYMBOLS then
    Exit(-1);
  M.Symbols[M.SymbolCount] := Name;
  Result := M.SymbolCount;
  Inc(M.SymbolCount);
end;

{ Доступ до пари car/cdr усередині комірки купи.
  Розкладка: [0..7] tag car, [8..15] payload car,
             [16..23] tag cdr, [24..31] payload cdr. }
procedure GetPair(var M: TMachine; const V: TValue; out A, D: TValue);
var
  P: PByte;
begin
  A := MakeNil;
  D := MakeNil;
  P := HeapBytes(M.Heap, Integer(V.Payload));
  if P = nil then
    Exit;
  A.Tag := TTag(P[0]);
  Move(P[8], A.Payload, 8);
  D.Tag := TTag(P[16]);
  Move(P[24], D.Payload, 8);
end;

procedure SetPair(var M: TMachine; const V, A, D: TValue);
var
  P: PByte;
begin
  P := HeapBytes(M.Heap, Integer(V.Payload));
  if P = nil then
    Exit;
  P[0] := Ord(A.Tag);
  Move(A.Payload, P[8], 8);
  P[16] := Ord(D.Tag);
  Move(D.Payload, P[24], 8);
end;

function ConsNew(var M: TMachine; const A, D: TValue): TValue;
var
  H: Integer;
begin
  H := HeapAlloc(M.Heap);
  if H < 0 then
    Exit(MakeNil);
  Result := MakeCons(H);
  SetPair(M, Result, A, D);
end;

function CarOf(var M: TMachine; const V: TValue): TValue;
var
  A, D: TValue;
begin
  if not IsCons(V) then
    Exit(MakeNil);
  GetPair(M, V, A, D);
  Result := A;
end;

function CdrOf(var M: TMachine; const V: TValue): TValue;
var
  A, D: TValue;
begin
  if not IsCons(V) then
    Exit(MakeNil);
  GetPair(M, V, A, D);
  Result := D;
end;

function ConsSetCar(var M: TMachine; const V, NewCar: TValue): Boolean;
var
  A, D: TValue;
begin
  if not IsCons(V) then
    Exit(False);
  GetPair(M, V, A, D);
  SetPair(M, V, NewCar, D);
  Result := True;
end;

function ConsSetCdr(var M: TMachine; const V, NewCdr: TValue): Boolean;
var
  A, D: TValue;
begin
  if not IsCons(V) then
    Exit(False);
  GetPair(M, V, A, D);
  SetPair(M, V, A, NewCdr);
  Result := True;
end;

{ ---------------- Читання ---------------- }

type
  TReader = record
    S: string;
    Pos: Integer;
  end;

procedure SkipSpace(var R: TReader);
begin
  while (R.Pos <= Length(R.S)) and (R.S[R.Pos] in [' ', #9, #10, #13]) do
    Inc(R.Pos);
end;

function ReadValue(var M: TMachine; var R: TReader): TValue; forward;

function ReadList(var M: TMachine; var R: TReader): TValue;
var
  Items: array of TValue;
  N: Integer;
  V, Res: TValue;
begin
  Inc(R.Pos); { '(' }
  N := 0;
  SetLength(Items, 16);
  while True do
  begin
    SkipSpace(R);
    if R.Pos > Length(R.S) then
      Break;
    if R.S[R.Pos] = ')' then
    begin
      Inc(R.Pos);
      Break;
    end;
    V := ReadValue(M, R);
    if N >= Length(Items) then
      SetLength(Items, N * 2);
    Items[N] := V;
    Inc(N);
  end;
  Res := MakeNil;
  while N > 0 do
  begin
    Dec(N);
    Res := ConsNew(M, Items[N], Res);
  end;
  Result := Res;
end;

function ReadValue(var M: TMachine; var R: TReader): TValue;
var
  Start: Integer;
  Token: string;
  Num: Int64;
  IsNum: Boolean;
  I: Integer;
begin
  SkipSpace(R);
  if R.Pos > Length(R.S) then
    Exit(MakeNil);

  if R.S[R.Pos] = '(' then
    Exit(ReadList(M, R));
  if R.S[R.Pos] = '''' then
  begin
    Inc(R.Pos);
    Exit(ConsNew(M, MakeSym(Intern(M, 'quote')), ConsNew(M, ReadValue(M, R), MakeNil)));
  end;

  Start := R.Pos;
  while (R.Pos <= Length(R.S)) and
        not (R.S[R.Pos] in [' ', #9, #10, #13, '(', ')']) do
    Inc(R.Pos);
  Token := Copy(R.S, Start, R.Pos - Start);
  if Token = '' then
    Exit(MakeNil);

  IsNum := True;
  I := 1;
  if (Token[1] = '-') or (Token[1] = '+') then
    I := 2;
  if I > Length(Token) then
    IsNum := False
  else
    while I <= Length(Token) do
    begin
      if not (Token[I] in ['0'..'9']) then
      begin
        IsNum := False;
        Break;
      end;
      Inc(I);
    end;
  if IsNum then
  begin
    Num := StrToInt64Def(Token, 0);
    Exit(MakeInt(Num));
  end;
  Result := MakeSym(Intern(M, Token));
end;

function ReadForm(var M: TMachine; const S: string): TValue;
var
  R: TReader;
begin
  R.S := S;
  R.Pos := 1;
  Result := ReadValue(M, R);
end;

{ ---------------- Друк ---------------- }

function PrintForm(var M: TMachine; const V: TValue): string;
var
  A, D: TValue;
  First: Boolean;
begin
  case V.Tag of
    tgNil: Result := 'nil';
    tgInt: Result := IntToStr(V.Payload);
    tgSym:
      if (V.Payload >= 0) and (V.Payload < M.SymbolCount) then
        Result := M.Symbols[Integer(V.Payload)]
      else
        Result := '?';
    tgCons:
      begin
        Result := '(';
        First := True;
        A := V;
        while IsCons(A) do
        begin
          if not First then
            Result := Result + ' ';
          GetPair(M, A, D, A);
          Result := Result + PrintForm(M, D);
          First := False;
        end;
        if not IsNil(A) then
          Result := Result + ' . ' + PrintForm(M, A);
        Result := Result + ')';
      end;
    tgPrim: Result := '#<prim>';
    tgClosure: Result := '#<closure>';
    tgBuf: Result := '#<buf>';
    tgFfi: Result := '#<ffi>';
  else
    Result := '?';
  end;
end;

{ ---------------- Середовище ---------------- }

function Lookup(var M: TMachine; const Sym, Env: TValue): TValue;
var
  Frame, PairV: TValue;
  Name: TValue;
begin
  Frame := Env;
  while IsCons(Frame) do
  begin
    PairV := CarOf(M, Frame);
    if IsCons(PairV) then
    begin
      Name := CarOf(M, PairV);
      if IsSym(Name) and (Name.Payload = Sym.Payload) then
        Exit(CdrOf(M, PairV));
    end;
    Frame := CdrOf(M, Frame);
  end;
  Result := MakeNil;
end;

function Bind(var M: TMachine; const Sym, Val, Env: TValue): TValue;
begin
  Result := ConsNew(M, ConsNew(M, Sym, Val), Env);
end;

{ ---------------- Обчислення ---------------- }

function IsTrue(const V: TValue): Boolean;
begin
  Result := not IsNil(V);
end;

function SymIs(var M: TMachine; const V: TValue; const Name: string): Boolean;
begin
  Result := IsSym(V) and (Integer(V.Payload) >= 0) and
            (Integer(V.Payload) < M.SymbolCount) and
            (M.Symbols[Integer(V.Payload)] = Name);
end;

function EvalList(var M: TMachine; const Forms, Env: TValue): TValue;
var
  Head, Tail, V: TValue;
begin
  if not IsCons(Forms) then
    Exit(MakeNil);
  Head := Eval(M, CarOf(M, Forms), Env);
  Tail := EvalList(M, CdrOf(M, Forms), Env);
  V := ConsNew(M, Head, Tail);
  Result := V;
end;

function EvalArgs(var M: TMachine; const Forms, Env: TValue): TValue;
var
  Head, Tail, V: TValue;
begin
  if not IsCons(Forms) then
    Exit(MakeNil);
  Head := Eval(M, CarOf(M, Forms), Env);
  Tail := EvalArgs(M, CdrOf(M, Forms), Env);
  V := ConsNew(M, Head, Tail);
  Result := V;
end;

function EvalCond(var M: TMachine; const Clauses, Env: TValue): TValue;
var
  Clause, Test: TValue;
begin
  if not IsCons(Clauses) then
    Exit(MakeNil);
  Clause := CarOf(M, Clauses);
  if IsCons(Clause) then
  begin
    Test := Eval(M, CarOf(M, Clause), Env);
    if IsTrue(Test) then
    begin
      if IsNil(CdrOf(M, Clause)) then
        Exit(Test);
      Exit(Eval(M, CarOf(M, CdrOf(M, Clause)), Env));
    end;
  end;
  Result := EvalCond(M, CdrOf(M, Clauses), Env);
end;

function EvalBody(var M: TMachine; const Body, Env: TValue): TValue;
var
  Rest, V: TValue;
begin
  Rest := Body;
  Result := MakeNil;
  while IsCons(Rest) do
  begin
    V := CarOf(M, Rest);
    Result := Eval(M, V, Env);
    Rest := CdrOf(M, Rest);
  end;
end;

function Eval(var M: TMachine; const Form, Env: TValue): TValue;
var
  Head, Args, Evaluated, FnVal, Val, SymV: TValue;
  C: Integer;
  Body: TValue;
  Params, Rest, Name, Bindings: TValue;
  NewEnv: TValue;
begin
  Inc(M.Steps);
  if M.Steps > M.StepLimit then
    Exit(MakeNil);

  case Form.Tag of
    tgNil, tgInt, tgPrim, tgClosure, tgBuf, tgFfi:
      Exit(Form);
    tgSym:
      begin
        Result := Lookup(M, Form, Env);
        if IsNil(Result) and not SymIs(M, Form, 'nil') then
          Result := Lookup(M, Form, M.Global);
        Exit;
      end;
    tgCons:
      ;
  else
    Exit(MakeNil);
  end;

  Head := CarOf(M, Form);

  if SymIs(M, Head, 'quote') then
    Exit(CarOf(M, CdrOf(M, Form)));

  if SymIs(M, Head, 'if') then
  begin
    Val := Eval(M, CarOf(M, CdrOf(M, Form)), Env);
    if IsTrue(Val) then
      Exit(Eval(M, CarOf(M, CdrOf(M, CdrOf(M, Form))), Env));
    Body := CdrOf(M, CdrOf(M, CdrOf(M, Form)));
    if IsCons(Body) then
      Exit(Eval(M, CarOf(M, Body), Env));
    Exit(MakeNil);
  end;

  if SymIs(M, Head, 'cond') then
    Exit(EvalCond(M, CdrOf(M, Form), Env));

  if SymIs(M, Head, 'lambda') then
  begin
    for C := 0 to MAX_CLOSURES - 1 do
      if not M.Closures[C].Used then
      begin
        M.Closures[C].Used := True;
        M.Closures[C].Params := CarOf(M, CdrOf(M, Form));
        M.Closures[C].Body := CdrOf(M, CdrOf(M, Form));
        M.Closures[C].Env := Env;
        Result.Tag := tgClosure;
        Result.Payload := C;
        Exit;
      end;
    Exit(MakeNil);
  end;

  if SymIs(M, Head, 'define') then
  begin
    SymV := CarOf(M, CdrOf(M, Form));
    Val := Eval(M, CarOf(M, CdrOf(M, CdrOf(M, Form))), Env);
    M.Global := Bind(M, SymV, Val, M.Global);
    Exit(SymV);
  end;

  if SymIs(M, Head, 'set!') then
  begin
    SymV := CarOf(M, CdrOf(M, Form));
    Val := Eval(M, CarOf(M, CdrOf(M, CdrOf(M, Form))), Env);
    M.Global := Bind(M, SymV, Val, M.Global);
    Exit(Val);
  end;

  { Звичайний виклик: обчислити функцію й аргументи. }
  FnVal := Eval(M, Head, Env);
  Evaluated := EvalArgs(M, CdrOf(M, Form), Env);
  Result := ApplyFn(M, FnVal, Evaluated);
end;

function ApplyFn(var M: TMachine; const Fn, Args: TValue): TValue;
var
  A, D, Sum, P: TValue;
  Id: TPrimId;
  C: Integer;
  Cl: TClosure;
  NewEnv, Params, Values, SymV, ValV: TValue;
  Acc: Int64;
begin
  if Fn.Tag = tgPrim then
  begin
    Id := TPrimId(Fn.Payload);
    case Id of
      prCons: Exit(ConsNew(M, CarOf(M, Args), CarOf(M, CdrOf(M, Args))));
      prCar: Exit(CarOf(M, CarOf(M, Args)));
      prCdr: Exit(CdrOf(M, CarOf(M, Args)));
      prEq:
        begin
          A := CarOf(M, Args);
          D := CarOf(M, CdrOf(M, Args));
          if A.Tag <> D.Tag then
            Exit(MakeNil);
          if A.Payload = D.Payload then
            Exit(MakeSym(Intern(M, 't')));
          Exit(MakeNil);
        end;
      prAtom:
        begin
          A := CarOf(M, Args);
          if IsCons(A) then
            Exit(MakeNil);
          Exit(MakeSym(Intern(M, 't')));
        end;
      prNull:
        begin
          A := CarOf(M, Args);
          if IsNil(A) then
            Exit(MakeSym(Intern(M, 't')));
          Exit(MakeNil);
        end;
      prList: Exit(Args);
      prAdd, prSub, prMul, prDiv, prLt:
        begin
          Acc := 0;
          P := Args;
          if Id = prMul then
            Acc := 1
          else if Id = prSub then
          begin
            { Віднімання: перший аргумент мінус решта, а не 0 мінус усе. }
            A := CarOf(M, Args);
            if IsInt(A) then
              Acc := A.Payload;
            P := CdrOf(M, Args);
          end;
          Sum := MakeInt(0);
          while IsCons(P) do
          begin
            ValV := CarOf(M, P);
            if IsInt(ValV) then
            begin
              case Id of
                prAdd: Acc := Acc + ValV.Payload;
                prSub: Acc := Acc - ValV.Payload;
                prMul: Acc := Acc * ValV.Payload;
                prDiv:
                  if ValV.Payload <> 0 then
                    Acc := Acc div ValV.Payload;
                prLt: ;
              end;
            end;
            P := CdrOf(M, P);
          end;
          if Id = prLt then
          begin
            A := CarOf(M, Args);
            D := CarOf(M, CdrOf(M, Args));
            if IsInt(A) and IsInt(D) and (A.Payload < D.Payload) then
              Exit(MakeSym(Intern(M, 't')));
            Exit(MakeNil);
          end;
          Exit(MakeInt(Acc));
        end;
      prPrint:
        begin
          P := Args;
          while IsCons(P) do
          begin
            M.Out := M.Out + PrintForm(M, CarOf(M, P));
            P := CdrOf(M, P);
          end;
          Exit(CarOf(M, Args));
        end;
    end;
    Exit(MakeNil);
  end;

  if Fn.Tag = tgFfi then
  begin
    if GFiHook <> nil then
      Exit(GFiHook(M, Integer(Fn.Payload), Args));
    Exit(MakeNil);
  end;

  if Fn.Tag = tgClosure then
  begin
    C := Integer(Fn.Payload);
    if (C < 0) or (C >= MAX_CLOSURES) or not M.Closures[C].Used then
      Exit(MakeNil);
    Cl := M.Closures[C];
    NewEnv := Cl.Env;
    Params := Cl.Params;
    Values := Args;
    while IsCons(Params) do
    begin
      SymV := CarOf(M, Params);
      ValV := MakeNil;
      if IsCons(Values) then
      begin
        ValV := CarOf(M, Values);
        Values := CdrOf(M, Values);
      end;
      NewEnv := Bind(M, SymV, ValV, NewEnv);
      Params := CdrOf(M, Params);
    end;
    Exit(EvalBody(M, Cl.Body, NewEnv));
  end;

  Result := MakeNil;
end;

{ ---------------- Зручний вхід ---------------- }

procedure InstallGlobals(var M: TMachine);
begin
  M.Global := Bind(M, MakeSym(Intern(M, 'cons')), MakePrim(prCons), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'car')), MakePrim(prCar), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'cdr')), MakePrim(prCdr), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'eq')), MakePrim(prEq), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'atom')), MakePrim(prAtom), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'null')), MakePrim(prNull), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'list')), MakePrim(prList), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, '+')), MakePrim(prAdd), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, '-')), MakePrim(prSub), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, '*')), MakePrim(prMul), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, '/')), MakePrim(prDiv), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, '<')), MakePrim(prLt), M.Global);
  M.Global := Bind(M, MakeSym(Intern(M, 'print')), MakePrim(prPrint), M.Global);
  { t зв'язаний сам із собою; інакше (if t ...) завжди хибний. }
  M.Global := Bind(M, MakeSym(Intern(M, 't')), MakeSym(Intern(M, 't')), M.Global);
end;

function EvalString(var M: TMachine; const Src: string; out Ok: Boolean): string;
var
  Form, Res: TValue;
begin
  Ok := False;
  M.Steps := 0;
  M.Out := '';
  Form := ReadForm(M, Src);
  Res := Eval(M, Form, MakeNil);
  Ok := True;
  Result := PrintForm(M, Res);
  if M.Out <> '' then
    Result := M.Out + Result;
end;

function CoreSelfTest: string;
var
  M: PMachine;
  Ok: Boolean;
  S: string;

  procedure Check(const Name, Got, Want: string);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано «' + Got + '», очікувалось «' + Want + '»';
  end;

  procedure CheckNum(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;

begin
  Result := '';
  { TMachine — понад 100 КБ. На стеку це ризик і для глибокої рекурсії,
    і для bare-metal, де стек малий. Тримаємо в системній купі. }
  New(M);
  if M = nil then
    Exit('не вдалося виділити TMachine');
  MachineInit(M^);
  InstallGlobals(M^);

  { Атоми й числа }
  S := EvalString(M^, '42', Ok);           Check('число', S, '42');
  S := EvalString(M^, 'nil', Ok);          Check('nil', S, 'nil');
  S := EvalString(M^, '(quote foo)', Ok);   Check('символ', S, 'foo');

  { quote }
  S := EvalString(M^, '''(a b c)', Ok);    Check('quote', S, '(a b c)');
  S := EvalString(M^, '(quote (1 2))', Ok); Check('quote довгий', S, '(1 2)');

  { cons / car / cdr }
  S := EvalString(M^, '(cons 1 2)', Ok);   Check('cons', S, '(1 . 2)');
  S := EvalString(M^, '(car (cons 1 2))', Ok); Check('car', S, '1');
  S := EvalString(M^, '(cdr (cons 1 2))', Ok); Check('cdr', S, '2');
  S := EvalString(M^, '(car ''(a b))', Ok);    Check('car списку', S, 'a');
  S := EvalString(M^, '(cdr ''(a b))', Ok);    Check('cdr списку', S, '(b)');

  { арифметика }
  S := EvalString(M^, '(+ 1 2 3)', Ok);    Check('додавання', S, '6');
  S := EvalString(M^, '(- 10 4)', Ok);     Check('віднімання', S, '6');
  S := EvalString(M^, '(* 2 3 4)', Ok);    Check('множення', S, '24');
  S := EvalString(M^, '(< 1 2)', Ok);      Check('менше', S, 't');
  S := EvalString(M^, '(< 2 1)', Ok);      Check('не менше', S, 'nil');

  { предикати }
  S := EvalString(M^, '(atom 1)', Ok);     Check('atom числа', S, 't');
  S := EvalString(M^, '(atom ''(1))', Ok); Check('atom списку', S, 'nil');
  S := EvalString(M^, '(eq ''a ''a)', Ok); Check('eq рівні', S, 't');
  S := EvalString(M^, '(null nil)', Ok);   Check('null', S, 't');

  { if / cond }
  S := EvalString(M^, '(if t 1 2)', Ok);   Check('if істина', S, '1');
  S := EvalString(M^, '(if nil 1 2)', Ok); Check('if хиба', S, '2');
  S := EvalString(M^, '(cond (nil 1) (t 2))', Ok); Check('cond', S, '2');

  { lambda / define }
  S := EvalString(M^, '(define sq (lambda (x) (* x x)))', Ok);
  Check('define', S, 'sq');
  S := EvalString(M^, '(sq 7)', Ok);       Check('виклик замикання', S, '49');

  { Лексична область видимості: x із зовнішнього середовища }
  S := EvalString(M^, '(define addx (lambda (x) (lambda (y) (+ x y))))', Ok);
  S := EvalString(M^, '(define add5 (addx 5))', Ok);
  S := EvalString(M^, '(add5 3)', Ok);     Check('лексична видимість', S, '8');

  { Рекурсія через define }
  S := EvalString(M^, '(define fact (lambda (n) (if (< n 2) 1 (* n (fact (- n 1))))))', Ok);
  S := EvalString(M^, '(fact 5)', Ok);     Check('факторіал', S, '120');

  { Цілісність після ущільнення купи }
  S := EvalString(M^, '(define keep (cons 11 22))', Ok);
  HeapCompact(M^.Heap);
  S := EvalString(M^, '(car keep)', Ok);   Check('car після ущільнення', S, '11');
  S := EvalString(M^, '(cdr keep)', Ok);   Check('cdr після ущільнення', S, '22');
  S := EvalString(M^, '(fact 5)', Ok);     Check('факторіал після ущільнення', S, '120');
  Dispose(M);
end;

end.
