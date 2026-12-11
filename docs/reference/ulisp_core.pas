unit ulisp_core;
{ Ядро Лісп-машини: теговані слова, S-вирази, Eval/Apply.

  Clean room. Жодного рядка з історичних джерел: реалізація написана за
  специфікацією GUI-CLEANROOM-SPEC.uk.md.

  Головна властивість: cons-комірки живуть у купі (uheap.pas), а Лісп тримає
  на них HANDLE, не адреси. Тому ущільнення купи пересуває байти й оновлює
  master pointers, не ламаючи жодного посилання.

  Розкладка cons-блоку: два TValue підряд — car, потім cdr.
  Розкладка closure-блоку: три TValue — параметри, тіло, середовище.

  Жоден сирий покажчик не виходить за межі цього модуля: купа працює через
  handle, а байти кодуються й декодуються всередині.
}
interface

uses
  SysUtils, uheap;

type
  { Тег слова вирішує, як читати Bits. }
  TValueTag = (
    vtNil,     { порожній список }
    vtInt,     { ціле; Bits = значення }
    vtSymbol,  { інтернований атом; Bits = індекс }
    vtCons,    { пара; Bits = handle }
    vtPrim,    { вбудована функція; Bits = індекс }
    vtClosure  { замикання; Bits = handle }
  );

  TValue = record
    Tag: TValueTag;
    Bits: Int64;
  end;

  ELispError = class(Exception);

  TLispMachine = class
  private
    FHeap: THeap;
    FSymbols: array of string;
    FPrims: array of string;
    FGlobal: TValue;
    FSteps: Int64;

    function Intern(const AName: string): TValue;
    function SymbolName(AValue: TValue): string;

    function AllocCons(ACar, ACdr: TValue): TValue;
    function AllocClosure(AParams, ABody, AEnv: TValue): TValue;
    function ConsCar(AValue: TValue): TValue;
    function ConsCdr(AValue: TValue): TValue;
    procedure SetConsCar(AValue, ANew: TValue);
    procedure SetConsCdr(AValue, ANew: TValue);

    function EvalIn(AValue: TValue; AEnv: TValue): TValue;
    function EvalArgs(AArgs: TValue; AEnv: TValue): TValue;
    function ApplyValue(AFunction: TValue; AArgs: TValue): TValue;
    function ApplyPrim(AIndex: Integer; AArgs: TValue): TValue;
    function Lookup(AEnv: TValue; ASymbol: TValue): TValue;
    procedure Assign(AEnv: TValue; ASymbol, AValue: TValue);
    function ApplyClosure(AClosure: TValue; AArgs: TValue): TValue;
    function ArgValue(AArgs: TValue; AIndex: Integer): TValue;
    function ArgCount(AArgs: TValue): Integer;
    function IsTagged(AValue: TValue; ATag: TValueTag): Boolean;
    function IsSymbolNamed(AValue: TValue; const AName: string): Boolean;
    function Truthy(AValue: TValue): Boolean;

    function ReadFrom(var AText: string; var APos: Integer): TValue;
  public
    constructor Create(AHeapBytes: Integer);
    destructor Destroy; override;

    function Read(const AText: string): TValue;
    function Eval(AValue: TValue): TValue;
    function Run(const AText: string): TValue;

    function MakeInt(AValue: Int64): TValue;
    function MakeSymbol(const AName: string): TValue;
    function MakeCons(ACar, ACdr: TValue): TValue;
    function NilValue: TValue;

    function Car(AValue: TValue): TValue;
    function Cdr(AValue: TValue): TValue;
    function AsInt(AValue: TValue): Int64;
    function AsText(AValue: TValue): string;
    function ListLength(AValue: TValue): Integer;

    property Heap: THeap read FHeap;
    property Steps: Int64 read FSteps;
  end;

function ConsBytes: Integer;

implementation

function ConsBytes: Integer;
begin
  Result := 2 * SizeOf(TValue);
end;

function ClosureBytes: Integer;
begin
  Result := 3 * SizeOf(TValue);
end;

constructor TLispMachine.Create(AHeapBytes: Integer);
var
  i: Integer;
  prim: TValue;
begin
  inherited Create;
  FHeap := THeap.Create(AHeapBytes);
  FSymbols := nil;
  FPrims := nil;
  FGlobal := NilValue;
  FSteps := 0;

  SetLength(FPrims, 14);
  FPrims[0] := 'cons';
  FPrims[1] := 'car';
  FPrims[2] := 'cdr';
  FPrims[3] := 'eq';
  FPrims[4] := 'atom';
  FPrims[5] := '+';
  FPrims[6] := '-';
  FPrims[7] := '*';
  FPrims[8] := '<';
  FPrims[9] := '>';
  FPrims[10] := 'null';
  FPrims[11] := 'set-car!';
  FPrims[12] := 'set-cdr!';
  FPrims[13] := 'list';

  { Реєстрація назв — це ще не прив'язка. Без цього кроку (+ 1 2) шукав би
    символ '+' у середовищі й падав. }
  for i := 0 to High(FPrims) do
  begin
    prim.Tag := vtPrim;
    prim.Bits := i;
    FGlobal := AllocCons(AllocCons(Intern(FPrims[i]), prim), FGlobal);
  end;
end;

destructor TLispMachine.Destroy;
begin
  FHeap.Free;
  inherited Destroy;
end;

function TLispMachine.NilValue: TValue;
begin
  Result.Tag := vtNil;
  Result.Bits := 0;
end;

function TLispMachine.MakeInt(AValue: Int64): TValue;
begin
  Result.Tag := vtInt;
  Result.Bits := AValue;
end;

function TLispMachine.IsTagged(AValue: TValue; ATag: TValueTag): Boolean;
begin
  Result := AValue.Tag = ATag;
end;

function TLispMachine.Truthy(AValue: TValue): Boolean;
begin
  Result := AValue.Tag <> vtNil;
end;

function TLispMachine.Intern(const AName: string): TValue;
var
  i: Integer;
begin
  for i := 0 to High(FSymbols) do
    if FSymbols[i] = AName then
    begin
      Result.Tag := vtSymbol;
      Result.Bits := i;
      Exit;
    end;
  SetLength(FSymbols, Length(FSymbols) + 1);
  FSymbols[High(FSymbols)] := AName;
  Result.Tag := vtSymbol;
  Result.Bits := High(FSymbols);
end;

function TLispMachine.SymbolName(AValue: TValue): string;
begin
  if AValue.Tag <> vtSymbol then
    raise ELispError.Create('не символ');
  if (AValue.Bits < 0) or (AValue.Bits > High(FSymbols)) then
    raise ELispError.Create('символ поза таблицею');
  Result := FSymbols[AValue.Bits];
end;

function TLispMachine.MakeSymbol(const AName: string): TValue;
begin
  Result := Intern(AName);
end;

function TLispMachine.IsSymbolNamed(AValue: TValue; const AName: string): Boolean;
begin
  Result := (AValue.Tag = vtSymbol) and (SymbolName(AValue) = AName);
end;

function TLispMachine.AllocCons(ACar, ACdr: TValue): TValue;
var
  handle: Integer;
  buf: TBytes;
begin
  handle := FHeap.Alloc(ConsBytes);
  SetLength(buf, ConsBytes);
  Move(ACar, buf[0], SizeOf(TValue));
  Move(ACdr, buf[SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(handle, buf);
  Result.Tag := vtCons;
  Result.Bits := handle;
end;

function TLispMachine.AllocClosure(AParams, ABody, AEnv: TValue): TValue;
var
  handle: Integer;
  buf: TBytes;
begin
  handle := FHeap.Alloc(ClosureBytes);
  SetLength(buf, ClosureBytes);
  Move(AParams, buf[0], SizeOf(TValue));
  Move(ABody, buf[SizeOf(TValue)], SizeOf(TValue));
  Move(AEnv, buf[2 * SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(handle, buf);
  Result.Tag := vtClosure;
  Result.Bits := handle;
end;

function TLispMachine.ConsCar(AValue: TValue): TValue;
var
  buf: TBytes;
begin
  if AValue.Tag <> vtCons then
    raise ELispError.Create('car від не-пари');
  buf := FHeap.ReadBytes(AValue.Bits, ConsBytes);
  Move(buf[0], Result, SizeOf(TValue));
end;

function TLispMachine.ConsCdr(AValue: TValue): TValue;
var
  buf: TBytes;
begin
  if AValue.Tag <> vtCons then
    raise ELispError.Create('cdr від не-пари');
  buf := FHeap.ReadBytes(AValue.Bits, ConsBytes);
  Move(buf[SizeOf(TValue)], Result, SizeOf(TValue));
end;

procedure TLispMachine.SetConsCar(AValue, ANew: TValue);
var
  buf: TBytes;
  other: TValue;
begin
  if AValue.Tag <> vtCons then
    raise ELispError.Create('set-car! від не-пари');
  buf := FHeap.ReadBytes(AValue.Bits, ConsBytes);
  Move(buf[SizeOf(TValue)], other, SizeOf(TValue));
  Move(ANew, buf[0], SizeOf(TValue));
  Move(other, buf[SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(AValue.Bits, buf);
end;

procedure TLispMachine.SetConsCdr(AValue, ANew: TValue);
var
  buf: TBytes;
  other: TValue;
begin
  if AValue.Tag <> vtCons then
    raise ELispError.Create('set-cdr! від не-пари');
  buf := FHeap.ReadBytes(AValue.Bits, ConsBytes);
  Move(buf[0], other, SizeOf(TValue));
  Move(other, buf[0], SizeOf(TValue));
  Move(ANew, buf[SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(AValue.Bits, buf);
end;

function TLispMachine.MakeCons(ACar, ACdr: TValue): TValue;
begin
  Result := AllocCons(ACar, ACdr);
end;

{ Пошук символу: спершу ланцюг середовища, потім глобальне.

  Глобальне потрібне як ДРУГИЙ прохід, а не як частина ланцюга. Інакше
  рекурсія не працює: замикання захоплює глобальне середовище в момент
  define, коли імені ще немає, і (fact 5) не знайшло б fact. }
function TLispMachine.Lookup(AEnv: TValue; ASymbol: TValue): TValue;
var
  frame, binding: TValue;
  pass: Integer;
begin
  for pass := 0 to 1 do
  begin
    if pass = 0 then
      frame := AEnv
    else
      frame := FGlobal;
    while frame.Tag = vtCons do
    begin
      binding := ConsCar(frame);
      if (binding.Tag = vtCons) and (ConsCar(binding).Tag = vtSymbol)
        and (ConsCar(binding).Bits = ASymbol.Bits) then
      begin
        Result := ConsCdr(binding);
        Exit;
      end;
      frame := ConsCdr(frame);
    end;
  end;
  raise ELispError.Create('невизначений символ: ' + SymbolName(ASymbol));
end;

procedure TLispMachine.Assign(AEnv: TValue; ASymbol, AValue: TValue);
var
  frame, binding: TValue;
begin
  frame := AEnv;
  while frame.Tag = vtCons do
  begin
    binding := ConsCar(frame);
    if (binding.Tag = vtCons) and (ConsCar(binding).Tag = vtSymbol)
      and (ConsCar(binding).Bits = ASymbol.Bits) then
    begin
      SetConsCdr(binding, AValue);
      Exit;
    end;
    frame := ConsCdr(frame);
  end;
  raise ELispError.Create('set! невизначеного символу: ' + SymbolName(ASymbol));
end;

function TLispMachine.ArgCount(AArgs: TValue): Integer;
var
  cursor: TValue;
begin
  Result := 0;
  cursor := AArgs;
  while cursor.Tag = vtCons do
  begin
    Inc(Result);
    cursor := ConsCdr(cursor);
  end;
end;

function TLispMachine.ArgValue(AArgs: TValue; AIndex: Integer): TValue;
var
  cursor: TValue;
  i: Integer;
begin
  cursor := AArgs;
  for i := 0 to AIndex - 1 do
  begin
    if cursor.Tag <> vtCons then
      raise ELispError.Create('замало аргументів');
    cursor := ConsCdr(cursor);
  end;
  if cursor.Tag <> vtCons then
    raise ELispError.Create('замало аргументів');
  Result := ConsCar(cursor);
end;

function TLispMachine.EvalArgs(AArgs: TValue; AEnv: TValue): TValue;
var
  head, tail, item: TValue;
  cursor: TValue;
begin
  if AArgs.Tag = vtNil then
    Exit(NilValue);
  head := NilValue;
  tail := NilValue;
  cursor := AArgs;
  while cursor.Tag = vtCons do
  begin
    item := AllocCons(EvalIn(ConsCar(cursor), AEnv), NilValue);
    if head.Tag = vtNil then
    begin
      head := item;
      tail := item;
    end
    else
    begin
      SetConsCdr(tail, item);
      tail := item;
    end;
    cursor := ConsCdr(cursor);
  end;
  Result := head;
end;

function TLispMachine.ApplyPrim(AIndex: Integer; AArgs: TValue): TValue;
var
  a, b: TValue;
  n: Integer;
begin
  n := ArgCount(AArgs);
  case AIndex of
    0: { cons }
      begin
        Result := AllocCons(ArgValue(AArgs, 0), ArgValue(AArgs, 1));
      end;
    1: { car }
      Result := ConsCar(ArgValue(AArgs, 0));
    2: { cdr }
      Result := ConsCdr(ArgValue(AArgs, 0));
    3: { eq }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        if (a.Tag = vtInt) and (b.Tag = vtInt) then
        begin
          if a.Bits = b.Bits then Result := MakeInt(1) else Result := NilValue;
        end
        else if a.Tag = b.Tag then
        begin
          if a.Bits = b.Bits then Result := MakeInt(1) else Result := NilValue;
        end
        else
          Result := NilValue;
      end;
    4: { atom }
      begin
        a := ArgValue(AArgs, 0);
        if a.Tag <> vtCons then Result := MakeInt(1) else Result := NilValue;
      end;
    5: { + }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        Result := MakeInt(AsInt(a) + AsInt(b));
      end;
    6: { - }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        Result := MakeInt(AsInt(a) - AsInt(b));
      end;
    7: { * }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        Result := MakeInt(AsInt(a) * AsInt(b));
      end;
    8: { < }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        if AsInt(a) < AsInt(b) then Result := MakeInt(1) else Result := NilValue;
      end;
    9: { > }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        if AsInt(a) > AsInt(b) then Result := MakeInt(1) else Result := NilValue;
      end;
    10: { null }
      begin
        a := ArgValue(AArgs, 0);
        if a.Tag = vtNil then Result := MakeInt(1) else Result := NilValue;
      end;
    11: { set-car! }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        SetConsCar(a, b);
        Result := b;
      end;
    12: { set-cdr! }
      begin
        a := ArgValue(AArgs, 0);
        b := ArgValue(AArgs, 1);
        SetConsCdr(a, b);
        Result := b;
      end;
    13: { list }
      Result := AArgs;
  else
    raise ELispError.Create('невідомий примітив ' + IntToStr(AIndex));
  end;
  if n < 0 then
    raise ELispError.Create('негативна кількість аргументів');
end;

function TLispMachine.ApplyClosure(AClosure: TValue; AArgs: TValue): TValue;
var
  buf: TBytes;
  params, body, env, frame, tail, item: TValue;
  paramCursor, argCursor: TValue;
begin
  buf := FHeap.ReadBytes(AClosure.Bits, ClosureBytes);
  Move(buf[0], params, SizeOf(TValue));
  Move(buf[SizeOf(TValue)], body, SizeOf(TValue));
  Move(buf[2 * SizeOf(TValue)], env, SizeOf(TValue));

  frame := NilValue;
  tail := NilValue;
  paramCursor := params;
  argCursor := AArgs;
  while paramCursor.Tag = vtCons do
  begin
    if argCursor.Tag <> vtCons then
      raise ELispError.Create('замало аргументів для замикання');
    item := AllocCons(AllocCons(ConsCar(paramCursor), ConsCar(argCursor)), NilValue);
    if frame.Tag = vtNil then
    begin
      frame := item;
      tail := item;
    end
    else
    begin
      SetConsCdr(tail, item);
      tail := item;
    end;
    paramCursor := ConsCdr(paramCursor);
    argCursor := ConsCdr(argCursor);
  end;

  { Локальний кадр спирається на середовище визначення. }
  if tail.Tag = vtCons then
    SetConsCdr(tail, env)
  else
    frame := env;

  Result := EvalIn(body, frame);
end;

function TLispMachine.ApplyValue(AFunction: TValue; AArgs: TValue): TValue;
begin
  case AFunction.Tag of
    vtPrim: Result := ApplyPrim(AFunction.Bits, AArgs);
    vtClosure: Result := ApplyClosure(AFunction, AArgs);
  else
    raise ELispError.Create('не функція: ' + AsText(AFunction));
  end;
end;

function TLispMachine.EvalIn(AValue: TValue; AEnv: TValue): TValue;
var
  op, args, first, second, cursor, form, body: TValue;
begin
  Inc(FSteps);

  if AValue.Tag = vtSymbol then
  begin
    { nil — самозначущий: це не змінна, а порожній список. }
    if SymbolName(AValue) = 'nil' then
      Exit(NilValue);
    Exit(Lookup(AEnv, AValue));
  end;
  if AValue.Tag <> vtCons then
    Exit(AValue);

  op := ConsCar(AValue);
  args := ConsCdr(AValue);

  { Спеціальні форми. }
  if IsSymbolNamed(op, 'quote') then
    Exit(ConsCar(args));

  if IsSymbolNamed(op, 'if') then
  begin
    if Truthy(EvalIn(ConsCar(args), AEnv)) then
      Exit(EvalIn(ArgValue(args, 1), AEnv))
    else if ArgCount(args) >= 3 then
      Exit(EvalIn(ArgValue(args, 2), AEnv))
    else
      Exit(NilValue);
  end;

  if IsSymbolNamed(op, 'cond') then
  begin
    cursor := args;
    while cursor.Tag = vtCons do
    begin
      form := ConsCar(cursor);
      if Truthy(EvalIn(ConsCar(form), AEnv)) then
      begin
        body := ConsCdr(form);
        if body.Tag = vtNil then
          Exit(EvalIn(ConsCar(form), AEnv));
        Result := NilValue;
        while body.Tag = vtCons do
        begin
          Result := EvalIn(ConsCar(body), AEnv);
          body := ConsCdr(body);
        end;
        Exit;
      end;
      cursor := ConsCdr(cursor);
    end;
    Exit(NilValue);
  end;

  if IsSymbolNamed(op, 'lambda') then
    Exit(AllocClosure(ConsCar(args), ArgValue(args, 1), AEnv));

  if IsSymbolNamed(op, 'define') then
  begin
    first := ConsCar(args);
    second := ArgValue(args, 1);
    if first.Tag = vtCons then
      { (define (f . params) body) — цукор для lambda }
      FGlobal := AllocCons(
        AllocCons(ConsCar(first),
          AllocClosure(ConsCdr(first), second, FGlobal)),
        FGlobal)
    else
      FGlobal := AllocCons(
        AllocCons(first, EvalIn(second, AEnv)),
        FGlobal);
    Exit(NilValue);
  end;

  if IsSymbolNamed(op, 'set!') then
  begin
    first := ConsCar(args);
    Assign(AEnv, first, EvalIn(ArgValue(args, 1), AEnv));
    Exit(NilValue);
  end;

  if IsSymbolNamed(op, 'begin') then
  begin
    Result := NilValue;
    cursor := args;
    while cursor.Tag = vtCons do
    begin
      Result := EvalIn(ConsCar(cursor), AEnv);
      cursor := ConsCdr(cursor);
    end;
    Exit;
  end;

  { Звичайний виклик: обчислити функцію й аргументи, застосувати. }
  first := EvalIn(op, AEnv);
  Result := ApplyValue(first, EvalArgs(args, AEnv));
end;

function TLispMachine.ReadFrom(var AText: string; var APos: Integer): TValue;
var
  head, tail, item: TValue;
  startPos: Integer;
  token: string;
  ch: Char;
  isNumber: Boolean;
begin
  while (APos <= Length(AText)) and (AText[APos] <= ' ') do
    Inc(APos);
  if APos > Length(AText) then
    raise ELispError.Create('несподіваний кінець виразу');

  ch := AText[APos];

  if ch = '(' then
  begin
    Inc(APos);
    head := NilValue;
    tail := NilValue;
    while True do
    begin
      while (APos <= Length(AText)) and (AText[APos] <= ' ') do
        Inc(APos);
      if APos > Length(AText) then
        raise ELispError.Create('незакрита дужка');
      if AText[APos] = ')' then
      begin
        Inc(APos);
        Break;
      end;
      item := AllocCons(ReadFrom(AText, APos), NilValue);
      if head.Tag = vtNil then
      begin
        head := item;
        tail := item;
      end
      else
      begin
        SetConsCdr(tail, item);
        tail := item;
      end;
    end;
    Exit(head);
  end;

  if ch = ')' then
    raise ELispError.Create('зайва дужка');

  startPos := APos;
  while (APos <= Length(AText)) and (AText[APos] > ' ')
    and (AText[APos] <> '(') and (AText[APos] <> ')') do
    Inc(APos);
  token := Copy(AText, startPos, APos - startPos);
  if token = '' then
    raise ELispError.Create('порожній атом');

  isNumber := (token[1] >= '0') and (token[1] <= '9');
  if (token[1] = '-') and (Length(token) > 1) then
    isNumber := (token[2] >= '0') and (token[2] <= '9');

  if isNumber then
    Result := MakeInt(StrToInt64(token))
  else
    Result := Intern(token);
end;

function TLispMachine.Read(const AText: string): TValue;
var
  text: string;
  pos: Integer;
begin
  text := AText;
  pos := 1;
  Result := ReadFrom(text, pos);
end;

function TLispMachine.Eval(AValue: TValue): TValue;
begin
  Result := EvalIn(AValue, FGlobal);
end;

function TLispMachine.Run(const AText: string): TValue;
begin
  Result := Eval(Read(AText));
end;

function TLispMachine.Car(AValue: TValue): TValue;
begin
  Result := ConsCar(AValue);
end;

function TLispMachine.Cdr(AValue: TValue): TValue;
begin
  Result := ConsCdr(AValue);
end;

function TLispMachine.AsInt(AValue: TValue): Int64;
begin
  if AValue.Tag <> vtInt then
    raise ELispError.Create('не ціле: ' + AsText(AValue));
  Result := AValue.Bits;
end;

function TLispMachine.ListLength(AValue: TValue): Integer;
var
  cursor: TValue;
begin
  Result := 0;
  cursor := AValue;
  while cursor.Tag = vtCons do
  begin
    Inc(Result);
    cursor := ConsCdr(cursor);
  end;
end;

function TLispMachine.AsText(AValue: TValue): string;
begin
  case AValue.Tag of
    vtNil: Result := 'nil';
    vtInt: Result := IntToStr(AValue.Bits);
    vtSymbol: Result := SymbolName(AValue);
    vtPrim: Result := '#<prim ' + FPrims[AValue.Bits] + '>';
    vtCons: Result := '(cons . ' + IntToStr(AValue.Bits) + ')';
    vtClosure: Result := '#<closure ' + IntToStr(AValue.Bits) + '>';
  else
    Result := '#<unknown>';
  end;
end;

end.
