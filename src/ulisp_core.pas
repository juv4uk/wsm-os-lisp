unit ulisp_core;
{$mode objfpc}{$H+}

{
  Internal Lisp-machine value model for wsm-os-lisp.

  Every heap-resident object is reached through a THeap handle. No heap
  offset or raw address is stored in a Lisp value. THeap.Compact may move
  every block; all Lisp references remain stable because they store handles.

  TValue is an explicitly tagged VM cell:
    vtNil, vtInt, vtSymbol, vtCons, vtPrim, vtClosure, vtHandleBuf.

  This is the private GUI/Lisp VM cell representation. It is not a second
  definition of the SENS target ABI. SENS keeps semantic authority; later
  bytecode/FFI adapters must translate through the pinned target contract.

  HandleBuf values are opaque slot+generation identities. Releasing a buffer
  invalidates the old identity before the heap handle can be reused. The
  buffer API exposes copies of bytes, never pointers.
}

interface

uses
  SysUtils, uheap;

type
  TValueTag = (
    vtNil,
    vtInt,
    vtSymbol,
    vtCons,
    vtPrim,
    vtClosure,
    vtHandleBuf
  );

  TValue = packed record
    Tag: TValueTag;
    Bits: Int64;
  end;

  ELispError = class(Exception);
  ELispTypeError = class(ELispError);
  ELispArityError = class(ELispError);
  ELispNameError = class(ELispError);
  ELispNumericOverflow = class(ELispError);
  ELispBufferError = class(ELispError);

  TBufferEntry = record
    HeapHandle: Integer;
    ByteLength: Integer;
    Generation: Integer;
    Active: Boolean;
    Retired: Boolean;
  end;

  TLispMachine = class
  private
    FHeap: THeap;
    FSymbols: array of string;
    FPrims: array of string;
    FBuffers: array of TBufferEntry;
    FGlobal: TValue;             { stable root cell; bindings append after it }
    FTrue: TValue;
    FSteps: Int64;

    function Intern(const AName: string): TValue;
    procedure InstallPrimitives;
    function SymbolName(AValue: TValue): string;
    function IsSymbolNamed(AValue: TValue; const AName: string): Boolean;

    function AllocCons(ACar, ACdr: TValue): TValue;
    function AllocClosure(AParams, ABody, AEnv: TValue): TValue;
    procedure ReadClosure(AClosure: TValue; out AParams, ABody, AEnv: TValue);
    function ConsCar(AValue: TValue): TValue;
    function ConsCdr(AValue: TValue): TValue;
    procedure SetConsCar(AValue, ANew: TValue);
    procedure SetConsCdr(AValue, ANew: TValue);

    function FindBinding(AEnv, ASymbol: TValue; out ABinding: TValue): Boolean;
    function Lookup(AEnv, ASymbol: TValue): TValue;
    procedure Assign(AEnv, ASymbol, AValue: TValue);
    procedure BindGlobal(ASymbol, AValue: TValue);

    function ArgCount(AArgs: TValue): Integer;
    function ArgValue(AArgs: TValue; AIndex: Integer): TValue;
    procedure CheckArity(const AName: string; AActual, AMin, AMax: Integer);
    function EvalArgs(AArgs, AEnv: TValue): TValue;
    function EvalBody(ABody, AEnv: TValue): TValue;
    function EvalIn(AValue, AEnv: TValue): TValue;
    function ApplyValue(AFunction, AArgs: TValue): TValue;
    function ApplyPrim(AIndex: Integer; AArgs: TValue): TValue;
    function ApplyClosure(AClosure, AArgs: TValue): TValue;
    procedure ValidateParams(AParams: TValue);

    procedure SkipReaderSpace(var AText: string; var APos: Integer);
    function ReadFrom(var AText: string; var APos: Integer): TValue;
    function FormatValue(AValue: TValue; ADepth: Integer): string;

    function IsNumberToken(const AToken: string): Boolean;
    function IsDottedMarker(const AText: string; APos: Integer): Boolean;

    function ResolveBuffer(AValue: TValue; out ASlot: Integer): TBufferEntry;
    function NewBufferSlot: Integer;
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
    function IsNil(AValue: TValue): Boolean;
    function IsCons(AValue: TValue): Boolean;
    function IsAtom(AValue: TValue): Boolean;
    function Truthy(AValue: TValue): Boolean;
    function Equal(A, B: TValue): Boolean;
    function HeapOffsetOf(AValue: TValue): Integer;

    function AllocBuffer(AByteLength: Integer): TValue;
    procedure WriteBuffer(AHandle: TValue; AOffset: Integer; const AData: TBytes);
    function ReadBuffer(AHandle: TValue; AOffset, ACount: Integer): TBytes;
    procedure ReleaseBuffer(AHandle: TValue);
    function BufferSize(AHandle: TValue): Integer;

    property Heap: THeap read FHeap;
    property Steps: Int64 read FSteps;
  end;

function ConsBytes: Integer;
function ClosureBytes: Integer;

implementation

function ConsBytes: Integer;
begin
  Result := 2 * SizeOf(TValue);
end;

function ClosureBytes: Integer;
begin
  Result := 3 * SizeOf(TValue);
end;

function CheckedAdd(A, B: Int64): Int64;
begin
  if ((B > 0) and (A > High(Int64) - B)) or
     ((B < 0) and (A < Low(Int64) - B)) then
    raise ELispNumericOverflow.Create('переповнення під час додавання');
  Result := A + B;
end;

function CheckedSub(A, B: Int64): Int64;
begin
  if ((B > 0) and (A < Low(Int64) + B)) or
     ((B < 0) and (A > High(Int64) + B)) then
    raise ELispNumericOverflow.Create('переповнення під час віднімання');
  Result := A - B;
end;

function CheckedMul(A, B: Int64): Int64;
begin
  if (A = 0) or (B = 0) then
    Exit(0);
  if ((A = Low(Int64)) and (B = -1)) or
     ((B = Low(Int64)) and (A = -1)) then
    raise ELispNumericOverflow.Create('переповнення під час множення');
  if A > 0 then
  begin
    if (B > 0) and (A > High(Int64) div B) then
      raise ELispNumericOverflow.Create('переповнення під час множення');
    if (B < 0) and (B < Low(Int64) div A) then
      raise ELispNumericOverflow.Create('переповнення під час множення');
  end
  else
  begin
    if (B > 0) and (A < Low(Int64) div B) then
      raise ELispNumericOverflow.Create('переповнення під час множення');
    if (B < 0) and (A < High(Int64) div B) then
      raise ELispNumericOverflow.Create('переповнення під час множення');
  end;
  Result := A * B;
end;

function TLispMachine.NilValue: TValue;
begin
  Result.Tag := vtNil;
  Result.Bits := 0;
end;

constructor TLispMachine.Create(AHeapBytes: Integer);
begin
  inherited Create;
  FHeap := THeap.Create(AHeapBytes);
  FSymbols := nil;
  FPrims := nil;
  SetLength(FBuffers, 1);        { slot 0 is never issued }
  FSteps := 0;

  { A permanent anchor keeps the global environment identity stable.
    New global definitions are appended after this empty sentinel cell. }
  FGlobal := AllocCons(NilValue, NilValue);
  FTrue := Intern('t');
  BindGlobal(FTrue, FTrue);
  InstallPrimitives;
end;

destructor TLispMachine.Destroy;
begin
  FHeap.Free;
  inherited Destroy;
end;

function TLispMachine.MakeInt(AValue: Int64): TValue;
begin
  Result.Tag := vtInt;
  Result.Bits := AValue;
end;

function TLispMachine.Intern(const AName: string): TValue;
var
  I: Integer;
begin
  if AName = '' then
    raise ELispError.Create('порожнє ім''я символу');
  for I := 0 to High(FSymbols) do
    if FSymbols[I] = AName then
    begin
      Result.Tag := vtSymbol;
      Result.Bits := I;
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
    raise ELispTypeError.Create('очікувався символ');
  if (AValue.Bits < 0) or (AValue.Bits > High(FSymbols)) then
    raise ELispError.Create('ідентифікатор символу поза таблицею');
  Result := FSymbols[Integer(AValue.Bits)];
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
  Handle: Integer;
  Data: TBytes;
begin
  Handle := FHeap.Alloc(ConsBytes);
  SetLength(Data, ConsBytes);
  Move(ACar, Data[0], SizeOf(TValue));
  Move(ACdr, Data[SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(Handle, Data);
  Result.Tag := vtCons;
  Result.Bits := Handle;
end;

function TLispMachine.AllocClosure(AParams, ABody, AEnv: TValue): TValue;
var
  Handle: Integer;
  Data: TBytes;
begin
  Handle := FHeap.Alloc(ClosureBytes);
  SetLength(Data, ClosureBytes);
  Move(AParams, Data[0], SizeOf(TValue));
  Move(ABody, Data[SizeOf(TValue)], SizeOf(TValue));
  Move(AEnv, Data[2 * SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(Handle, Data);
  Result.Tag := vtClosure;
  Result.Bits := Handle;
end;

procedure TLispMachine.ReadClosure(AClosure: TValue;
  out AParams, ABody, AEnv: TValue);
var
  Data: TBytes;
begin
  if (AClosure.Tag <> vtClosure) or (AClosure.Bits <= 0) or
     (AClosure.Bits > High(Integer)) then
    raise ELispTypeError.Create('очікувалося замикання');
  Data := FHeap.ReadBytes(Integer(AClosure.Bits), ClosureBytes);
  Move(Data[0], AParams, SizeOf(TValue));
  Move(Data[SizeOf(TValue)], ABody, SizeOf(TValue));
  Move(Data[2 * SizeOf(TValue)], AEnv, SizeOf(TValue));
end;

function TLispMachine.ConsCar(AValue: TValue): TValue;
var
  Data: TBytes;
begin
  if (AValue.Tag <> vtCons) or (AValue.Bits <= 0) or
     (AValue.Bits > High(Integer)) then
    raise ELispTypeError.Create('car: очікувалася пара');
  Data := FHeap.ReadBytes(Integer(AValue.Bits), ConsBytes);
  Move(Data[0], Result, SizeOf(TValue));
end;

function TLispMachine.ConsCdr(AValue: TValue): TValue;
var
  Data: TBytes;
begin
  if (AValue.Tag <> vtCons) or (AValue.Bits <= 0) or
     (AValue.Bits > High(Integer)) then
    raise ELispTypeError.Create('cdr: очікувалася пара');
  Data := FHeap.ReadBytes(Integer(AValue.Bits), ConsBytes);
  Move(Data[SizeOf(TValue)], Result, SizeOf(TValue));
end;

procedure TLispMachine.SetConsCar(AValue, ANew: TValue);
var
  Data: TBytes;
begin
  if (AValue.Tag <> vtCons) or (AValue.Bits <= 0) or
     (AValue.Bits > High(Integer)) then
    raise ELispTypeError.Create('set-car!: очікувалася пара');
  Data := FHeap.ReadBytes(Integer(AValue.Bits), ConsBytes);
  Move(ANew, Data[0], SizeOf(TValue));
  FHeap.WriteBytes(Integer(AValue.Bits), Data);
end;

procedure TLispMachine.SetConsCdr(AValue, ANew: TValue);
var
  Data: TBytes;
begin
  if (AValue.Tag <> vtCons) or (AValue.Bits <= 0) or
     (AValue.Bits > High(Integer)) then
    raise ELispTypeError.Create('set-cdr!: очікувалася пара');
  Data := FHeap.ReadBytes(Integer(AValue.Bits), ConsBytes);
  Move(ANew, Data[SizeOf(TValue)], SizeOf(TValue));
  FHeap.WriteBytes(Integer(AValue.Bits), Data);
end;

function TLispMachine.MakeCons(ACar, ACdr: TValue): TValue;
begin
  Result := AllocCons(ACar, ACdr);
end;

function TLispMachine.Car(AValue: TValue): TValue;
begin
  Result := ConsCar(AValue);
end;

function TLispMachine.Cdr(AValue: TValue): TValue;
begin
  Result := ConsCdr(AValue);
end;

function TLispMachine.FindBinding(AEnv, ASymbol: TValue;
  out ABinding: TValue): Boolean;
var
  Frame, Binding: TValue;
  Count: Integer;
begin
  if ASymbol.Tag <> vtSymbol then
    raise ELispTypeError.Create('ім''я прив''язки має бути символом');
  Frame := AEnv;
  Count := 0;
  while Frame.Tag = vtCons do
  begin
    Inc(Count);
    if Count > FHeap.HandleCount + 1 then
      raise ELispError.Create('циклічне середовище');
    Binding := ConsCar(Frame);
    if (Binding.Tag = vtCons) then
      if (ConsCar(Binding).Tag = vtSymbol) and
         (ConsCar(Binding).Bits = ASymbol.Bits) then
      begin
        ABinding := Binding;
        Exit(True);
      end;
    Frame := ConsCdr(Frame);
  end;
  if Frame.Tag <> vtNil then
    raise ELispTypeError.Create('неправильний список середовища');
  ABinding := NilValue;
  Result := False;
end;

function TLispMachine.Lookup(AEnv, ASymbol: TValue): TValue;
var
  Binding: TValue;
begin
  if not FindBinding(AEnv, ASymbol, Binding) then
    raise ELispNameError.Create('невизначений символ: ' + SymbolName(ASymbol));
  Result := ConsCdr(Binding);
end;

procedure TLispMachine.Assign(AEnv, ASymbol, AValue: TValue);
var
  Binding: TValue;
begin
  if not FindBinding(AEnv, ASymbol, Binding) then
    raise ELispNameError.Create('set!: невизначений символ: ' + SymbolName(ASymbol));
  SetConsCdr(Binding, AValue);
end;

procedure TLispMachine.BindGlobal(ASymbol, AValue: TValue);
var
  Binding, Tail, Node: TValue;
begin
  if ASymbol.Tag <> vtSymbol then
    raise ELispTypeError.Create('define: ім''я має бути символом');
  if FindBinding(FGlobal, ASymbol, Binding) then
  begin
    SetConsCdr(Binding, AValue);
    Exit;
  end;

  Tail := FGlobal;
  while ConsCdr(Tail).Tag = vtCons do
    Tail := ConsCdr(Tail);
  Node := AllocCons(AllocCons(ASymbol, AValue), NilValue);
  SetConsCdr(Tail, Node);
end;

procedure TLispMachine.InstallPrimitives;
const
  Names: array[0..15] of string = (
    'cons', 'car', 'cdr', 'eq', 'atom', '+', '-', '*',
    '<', '>', 'null', 'set-car!', 'set-cdr!', 'list', '/', '='
  );
var
  I: Integer;
  Primitive: TValue;
begin
  SetLength(FPrims, Length(Names));
  for I := 0 to High(Names) do
  begin
    FPrims[I] := Names[I];
    Primitive.Tag := vtPrim;
    Primitive.Bits := I;
    BindGlobal(Intern(Names[I]), Primitive);
  end;
end;

function TLispMachine.ArgCount(AArgs: TValue): Integer;
var
  Cursor: TValue;
begin
  Result := 0;
  Cursor := AArgs;
  while Cursor.Tag = vtCons do
  begin
    Inc(Result);
    if Result > FHeap.HandleCount + 1 then
      raise ELispError.Create('циклічний список аргументів');
    Cursor := ConsCdr(Cursor);
  end;
  if Cursor.Tag <> vtNil then
    raise ELispTypeError.Create('очікувався правильний список аргументів');
end;

function TLispMachine.ArgValue(AArgs: TValue; AIndex: Integer): TValue;
var
  Cursor: TValue;
  I: Integer;
begin
  if AIndex < 0 then
    raise ELispError.Create('негативний індекс аргументу');
  Cursor := AArgs;
  for I := 0 to AIndex do
  begin
    if Cursor.Tag <> vtCons then
      raise ELispArityError.Create('замало аргументів');
    if I = AIndex then
      Exit(ConsCar(Cursor));
    Cursor := ConsCdr(Cursor);
  end;
  raise ELispArityError.Create('аргумент відсутній');
end;

procedure TLispMachine.CheckArity(const AName: string;
  AActual, AMin, AMax: Integer);
begin
  if (AActual < AMin) or ((AMax >= 0) and (AActual > AMax)) then
  begin
    if AMax < 0 then
      raise ELispArityError.CreateFmt('%s: очікувалося щонайменше %d аргументів, отримано %d',
        [AName, AMin, AActual])
    else if AMin = AMax then
      raise ELispArityError.CreateFmt('%s: очікувалося %d аргументів, отримано %d',
        [AName, AMin, AActual])
    else
      raise ELispArityError.CreateFmt('%s: очікувалося %d..%d аргументів, отримано %d',
        [AName, AMin, AMax, AActual]);
  end;
end;

function TLispMachine.EvalArgs(AArgs, AEnv: TValue): TValue;
var
  Head, Tail, Node, Cursor: TValue;
begin
  ArgCount(AArgs);                 { rejects dotted and cyclic argument lists }
  Head := NilValue;
  Tail := NilValue;
  Cursor := AArgs;
  while Cursor.Tag = vtCons do
  begin
    Node := AllocCons(EvalIn(ConsCar(Cursor), AEnv), NilValue);
    if Head.Tag = vtNil then
      Head := Node
    else
      SetConsCdr(Tail, Node);
    Tail := Node;
    Cursor := ConsCdr(Cursor);
  end;
  Result := Head;
end;

function TLispMachine.EvalBody(ABody, AEnv: TValue): TValue;
var
  Cursor: TValue;
  Count: Integer;
begin
  Result := NilValue;
  Cursor := ABody;
  Count := 0;
  while Cursor.Tag = vtCons do
  begin
    Inc(Count);
    if Count > FHeap.HandleCount + 1 then
      raise ELispError.Create('циклічне тіло форми');
    Result := EvalIn(ConsCar(Cursor), AEnv);
    Cursor := ConsCdr(Cursor);
  end;
  if Cursor.Tag <> vtNil then
    raise ELispTypeError.Create('тіло форми має бути правильним списком');
end;

procedure TLispMachine.ValidateParams(AParams: TValue);
var
  Cursor, NameCursor: TValue;
  Name: TValue;
  Count, Inner: Integer;
begin
  ArgCount(AParams);
  Cursor := AParams;
  Count := 0;
  while Cursor.Tag = vtCons do
  begin
    Name := ConsCar(Cursor);
    if Name.Tag <> vtSymbol then
      raise ELispTypeError.Create('lambda: параметр має бути символом');
    NameCursor := AParams;
    Inner := 0;
    while Inner < Count do
    begin
      if Equal(ConsCar(NameCursor), Name) then
        raise ELispError.Create('lambda: повторний параметр');
      NameCursor := ConsCdr(NameCursor);
      Inc(Inner);
    end;
    Inc(Count);
    Cursor := ConsCdr(Cursor);
  end;
end;

function TLispMachine.ApplyPrim(AIndex: Integer; AArgs: TValue): TValue;
var
  N, I: Integer;
  A, B: TValue;
  Sum, Product, Number: Int64;
begin
  N := ArgCount(AArgs);
  if (AIndex < 0) or (AIndex >= Length(FPrims)) then
    raise ELispError.Create('індекс примітиву поза таблицею');

  case AIndex of
    0: begin
      CheckArity('cons', N, 2, 2);
      Result := AllocCons(ArgValue(AArgs, 0), ArgValue(AArgs, 1));
    end;
    1: begin
      CheckArity('car', N, 1, 1);
      Result := ConsCar(ArgValue(AArgs, 0));
    end;
    2: begin
      CheckArity('cdr', N, 1, 1);
      Result := ConsCdr(ArgValue(AArgs, 0));
    end;
    3: begin
      CheckArity('eq', N, 2, 2);
      if Equal(ArgValue(AArgs, 0), ArgValue(AArgs, 1)) then
        Result := FTrue
      else
        Result := NilValue;
    end;
    4: begin
      CheckArity('atom', N, 1, 1);
      A := ArgValue(AArgs, 0);
      if A.Tag <> vtCons then
        Result := FTrue
      else
        Result := NilValue;
    end;
    5: begin
      CheckArity('+', N, 0, -1);
      Sum := 0;
      for I := 0 to N - 1 do
        Sum := CheckedAdd(Sum, AsInt(ArgValue(AArgs, I)));
      Result := MakeInt(Sum);
    end;
    6: begin
      CheckArity('-', N, 1, -1);
      Sum := AsInt(ArgValue(AArgs, 0));
      if N = 1 then
        Sum := CheckedSub(0, Sum)
      else
        for I := 1 to N - 1 do
          Sum := CheckedSub(Sum, AsInt(ArgValue(AArgs, I)));
      Result := MakeInt(Sum);
    end;
    7: begin
      CheckArity('*', N, 0, -1);
      Product := 1;
      for I := 0 to N - 1 do
        Product := CheckedMul(Product, AsInt(ArgValue(AArgs, I)));
      Result := MakeInt(Product);
    end;
    8: begin
      CheckArity('<', N, 2, 2);
      if AsInt(ArgValue(AArgs, 0)) < AsInt(ArgValue(AArgs, 1)) then
        Result := FTrue
      else
        Result := NilValue;
    end;
    9: begin
      CheckArity('>', N, 2, 2);
      if AsInt(ArgValue(AArgs, 0)) > AsInt(ArgValue(AArgs, 1)) then
        Result := FTrue
      else
        Result := NilValue;
    end;
    10: begin
      CheckArity('null', N, 1, 1);
      if ArgValue(AArgs, 0).Tag = vtNil then
        Result := FTrue
      else
        Result := NilValue;
    end;
    11: begin
      CheckArity('set-car!', N, 2, 2);
      A := ArgValue(AArgs, 0);
      B := ArgValue(AArgs, 1);
      SetConsCar(A, B);
      Result := B;
    end;
    12: begin
      CheckArity('set-cdr!', N, 2, 2);
      A := ArgValue(AArgs, 0);
      B := ArgValue(AArgs, 1);
      SetConsCdr(A, B);
      Result := B;
    end;
    13: begin
      Result := AArgs;
    end;
    14: begin
      CheckArity('/', N, 2, 2);
      A := MakeInt(AsInt(ArgValue(AArgs, 0)));
      B := MakeInt(AsInt(ArgValue(AArgs, 1)));
      if B.Bits = 0 then
        raise ELispError.Create('ділення на нуль');
      if (A.Bits = Low(Int64)) and (B.Bits = -1) then
        raise ELispNumericOverflow.Create('переповнення під час ділення');
      Result := MakeInt(A.Bits div B.Bits);
    end;
    15: begin
      CheckArity('=', N, 2, 2);
      Number := AsInt(ArgValue(AArgs, 0));
      if Number = AsInt(ArgValue(AArgs, 1)) then
        Result := FTrue
      else
        Result := NilValue;
    end;
  else
    raise ELispError.Create('невідомий примітив');
  end;
end;

function TLispMachine.ApplyClosure(AClosure, AArgs: TValue): TValue;
var
  Params, Body, Env, Frame, Binding, ParamCursor, ArgCursor: TValue;
  ParamCount, ActualCount: Integer;
begin
  ReadClosure(AClosure, Params, Body, Env);
  ParamCount := ArgCount(Params);
  ActualCount := ArgCount(AArgs);
  CheckArity('lambda', ActualCount, ParamCount, ParamCount);
  ValidateParams(Params);

  Frame := Env;
  ParamCursor := Params;
  ArgCursor := AArgs;
  while ParamCursor.Tag = vtCons do
  begin
    Binding := AllocCons(ConsCar(ParamCursor), ConsCar(ArgCursor));
    Frame := AllocCons(Binding, Frame);
    ParamCursor := ConsCdr(ParamCursor);
    ArgCursor := ConsCdr(ArgCursor);
  end;
  Result := EvalBody(Body, Frame);
end;

function TLispMachine.ApplyValue(AFunction, AArgs: TValue): TValue;
begin
  case AFunction.Tag of
    vtPrim:
      Result := ApplyPrim(Integer(AFunction.Bits), AArgs);
    vtClosure:
      Result := ApplyClosure(AFunction, AArgs);
  else
    raise ELispTypeError.Create('значення не є функцією: ' + AsText(AFunction));
  end;
end;

function TLispMachine.EvalIn(AValue, AEnv: TValue): TValue;
var
  Operator, Args, First, Second, Body, Cursor, Clause, TestValue: TValue;
  Count, ClauseIndex: Integer;
begin
  Inc(FSteps);

  if AValue.Tag = vtSymbol then
    Exit(Lookup(AEnv, AValue));
  if AValue.Tag <> vtCons then
    Exit(AValue);

  Operator := ConsCar(AValue);
  Args := ConsCdr(AValue);

  if IsSymbolNamed(Operator, 'quote') then
  begin
    Count := ArgCount(Args);
    CheckArity('quote', Count, 1, 1);
    Exit(ArgValue(Args, 0));
  end;

  if IsSymbolNamed(Operator, 'if') then
  begin
    Count := ArgCount(Args);
    CheckArity('if', Count, 2, 3);
    if Truthy(EvalIn(ArgValue(Args, 0), AEnv)) then
      Exit(EvalIn(ArgValue(Args, 1), AEnv));
    if Count = 3 then
      Exit(EvalIn(ArgValue(Args, 2), AEnv));
    Exit(NilValue);
  end;

  if IsSymbolNamed(Operator, 'cond') then
  begin
    ArgCount(Args);
    Cursor := Args;
    ClauseIndex := 0;
    while Cursor.Tag = vtCons do
    begin
      Inc(ClauseIndex);
      if ClauseIndex > FHeap.HandleCount + 1 then
        raise ELispError.Create('циклічний список COND');
      Clause := ConsCar(Cursor);
      Count := ArgCount(Clause);
      CheckArity('cond clause', Count, 1, -1);
      First := ArgValue(Clause, 0);
      if IsSymbolNamed(First, 'else') then
      begin
        if ConsCdr(Cursor).Tag <> vtNil then
          raise ELispError.Create('cond: else-клауза має бути останньою');
        TestValue := FTrue;
      end
      else
        TestValue := EvalIn(First, AEnv);
      if Truthy(TestValue) then
      begin
        Body := ConsCdr(Clause);
        if Body.Tag = vtNil then
          Exit(TestValue);
        Exit(EvalBody(Body, AEnv));
      end;
      Cursor := ConsCdr(Cursor);
    end;
    Exit(NilValue);
  end;

  if IsSymbolNamed(Operator, 'lambda') then
  begin
    Count := ArgCount(Args);
    CheckArity('lambda', Count, 2, -1);
    First := ArgValue(Args, 0);
    ValidateParams(First);
    Body := ConsCdr(Args);
    Exit(AllocClosure(First, Body, AEnv));
  end;

  if IsSymbolNamed(Operator, 'define') then
  begin
    Count := ArgCount(Args);
    CheckArity('define', Count, 2, -1);
    First := ArgValue(Args, 0);
    if First.Tag = vtSymbol then
    begin
      CheckArity('define', Count, 2, 2);
      Second := EvalIn(ArgValue(Args, 1), AEnv);
      BindGlobal(First, Second);
      Exit(Second);
    end;
    if First.Tag = vtCons then
    begin
      Operator := ConsCar(First);
      if Operator.Tag <> vtSymbol then
        raise ELispTypeError.Create('define: ім''я функції має бути символом');
      Body := ConsCdr(Args);
      First := ConsCdr(First);
      ValidateParams(First);
      Second := AllocClosure(First, Body, FGlobal);
      BindGlobal(Operator, Second);
      Exit(Second);
    end;
    raise ELispTypeError.Create('define: очікувався символ або заголовок функції');
  end;

  if IsSymbolNamed(Operator, 'set!') then
  begin
    Count := ArgCount(Args);
    CheckArity('set!', Count, 2, 2);
    First := ArgValue(Args, 0);
    if First.Tag <> vtSymbol then
      raise ELispTypeError.Create('set!: ім''я має бути символом');
    Second := EvalIn(ArgValue(Args, 1), AEnv);
    Assign(AEnv, First, Second);
    Exit(Second);
  end;

  if IsSymbolNamed(Operator, 'begin') then
  begin
    ArgCount(Args);
    Exit(EvalBody(Args, AEnv));
  end;

  First := EvalIn(Operator, AEnv);
  Result := ApplyValue(First, EvalArgs(Args, AEnv));
end;

function TLispMachine.Eval(AValue: TValue): TValue;
begin
  Result := EvalIn(AValue, FGlobal);
end;

function TLispMachine.Run(const AText: string): TValue;
begin
  Result := Eval(Read(AText));
end;

function TLispMachine.IsNumberToken(const AToken: string): Boolean;
var
  StartAt: Integer;
begin
  Result := False;
  if AToken = '' then
    Exit;
  StartAt := 1;
  if (AToken[1] = '-') or (AToken[1] = '+') then
    StartAt := 2;
  if StartAt > Length(AToken) then
    Exit;
  Result := (AToken[StartAt] >= '0') and (AToken[StartAt] <= '9');
end;

function TLispMachine.IsDottedMarker(const AText: string; APos: Integer): Boolean;
begin
  Result := False;
  if (APos > Length(AText)) or (AText[APos] <> '.') then
    Exit;
  if APos = Length(AText) then
    Exit(True);
  Result := (AText[APos + 1] <= ' ') or (AText[APos + 1] = ')') or
            (AText[APos + 1] = ';');
end;

procedure TLispMachine.SkipReaderSpace(var AText: string; var APos: Integer);
begin
  while APos <= Length(AText) do
  begin
    if AText[APos] <= ' ' then
      Inc(APos)
    else if AText[APos] = ';' then
    begin
      while (APos <= Length(AText)) and (AText[APos] <> #10) do
        Inc(APos);
    end
    else
      Break;
  end;
end;

function TLispMachine.ReadFrom(var AText: string; var APos: Integer): TValue;
var
  Head, Tail, Node, Item, DottedTail: TValue;
  StartAt: Integer;
  Token: string;
  Number: Int64;
begin
  SkipReaderSpace(AText, APos);
  if APos > Length(AText) then
    raise ELispError.Create('несподіваний кінець S-виразу');

  if AText[APos] = '(' then
  begin
    Inc(APos);
    Head := NilValue;
    Tail := NilValue;
    while True do
    begin
      SkipReaderSpace(AText, APos);
      if APos > Length(AText) then
        raise ELispError.Create('незакрита дужка');
      if AText[APos] = ')' then
      begin
        Inc(APos);
        Exit(Head);
      end;

      if IsDottedMarker(AText, APos) then
      begin
        if Tail.Tag = vtNil then
          raise ELispError.Create('крапка у списку без лівого елемента');
        Inc(APos);
        DottedTail := ReadFrom(AText, APos);
        SkipReaderSpace(AText, APos);
        if (APos > Length(AText)) or (AText[APos] <> ')') then
          raise ELispError.Create('після dotted tail очікувалася закривальна дужка');
        Inc(APos);
        SetConsCdr(Tail, DottedTail);
        Exit(Head);
      end;

      Item := ReadFrom(AText, APos);
      Node := AllocCons(Item, NilValue);
      if Head.Tag = vtNil then
        Head := Node
      else
        SetConsCdr(Tail, Node);
      Tail := Node;
    end;
  end;

  if AText[APos] = ')' then
    raise ELispError.Create('зайва закривальна дужка');

  if AText[APos] = '''' then
  begin
    Inc(APos);
    Item := ReadFrom(AText, APos);
    Exit(AllocCons(Intern('quote'), AllocCons(Item, NilValue)));
  end;

  StartAt := APos;
  while (APos <= Length(AText)) and (AText[APos] > ' ') and
        (AText[APos] <> '(') and (AText[APos] <> ')') and
        (AText[APos] <> ';') do
    Inc(APos);
  Token := Copy(AText, StartAt, APos - StartAt);
  if Token = '' then
    raise ELispError.Create('порожній токен');

  if (Token = 'nil') or (Token = '()') then
    Exit(NilValue);

  if IsNumberToken(Token) then
  begin
    if not TryStrToInt64(Token, Number) then
      raise ELispNumericOverflow.Create('числовий токен поза діапазоном Int64: ' + Token);
    Exit(MakeInt(Number));
  end;

  Result := Intern(Token);
end;

function TLispMachine.Read(const AText: string): TValue;
var
  TextCopy: string;
  Pos: Integer;
begin
  TextCopy := AText;
  Pos := 1;
  Result := ReadFrom(TextCopy, Pos);
  SkipReaderSpace(TextCopy, Pos);
  if Pos <= Length(TextCopy) then
    raise ELispError.Create('після S-виразу залишилися зайві символи');
end;

function TLispMachine.AsInt(AValue: TValue): Int64;
begin
  if AValue.Tag <> vtInt then
    raise ELispTypeError.Create('очікувалося ціле число');
  Result := AValue.Bits;
end;

function TLispMachine.IsNil(AValue: TValue): Boolean;
begin
  Result := AValue.Tag = vtNil;
end;

function TLispMachine.IsCons(AValue: TValue): Boolean;
begin
  Result := AValue.Tag = vtCons;
end;

function TLispMachine.IsAtom(AValue: TValue): Boolean;
begin
  Result := AValue.Tag <> vtCons;
end;

function TLispMachine.Truthy(AValue: TValue): Boolean;
begin
  Result := AValue.Tag <> vtNil;
end;

function TLispMachine.Equal(A, B: TValue): Boolean;
begin
  Result := (A.Tag = B.Tag) and (A.Bits = B.Bits);
end;

function TLispMachine.ListLength(AValue: TValue): Integer;
var
  Cursor: TValue;
begin
  Result := 0;
  Cursor := AValue;
  while Cursor.Tag = vtCons do
  begin
    Inc(Result);
    if Result > FHeap.HandleCount + 1 then
      raise ELispError.Create('циклічний список');
    Cursor := ConsCdr(Cursor);
  end;
  if Cursor.Tag <> vtNil then
    raise ELispTypeError.Create('неправильний список');
end;

function TLispMachine.FormatValue(AValue: TValue; ADepth: Integer): string;
var
  Cursor: TValue;
  First: Boolean;
  Count: Integer;
begin
  if ADepth > 64 then
    Exit('#<depth>');
  case AValue.Tag of
    vtNil: Exit('nil');
    vtInt: Exit(IntToStr(AValue.Bits));
    vtSymbol: Exit(SymbolName(AValue));
    vtPrim:
      begin
        if (AValue.Bits < 0) or (AValue.Bits >= Length(FPrims)) then
          Exit('#<invalid-prim>');
        Exit('#<prim ' + FPrims[Integer(AValue.Bits)] + '>');
      end;
    vtClosure: Exit('#<closure>');
    vtHandleBuf:
      Exit('#<buffer ' + IntToStr(AValue.Bits) + '>');
    vtCons:
      begin
        Result := '(';
        Cursor := AValue;
        First := True;
        Count := 0;
        while Cursor.Tag = vtCons do
        begin
          Inc(Count);
          if Count > FHeap.HandleCount + 1 then
          begin
            Result := Result + ' . #<cycle>';
            Break;
          end;
          if not First then
            Result := Result + ' ';
          Result := Result + FormatValue(ConsCar(Cursor), ADepth + 1);
          First := False;
          Cursor := ConsCdr(Cursor);
        end;
        if Cursor.Tag <> vtNil then
          Result := Result + ' . ' + FormatValue(Cursor, ADepth + 1);
        Result := Result + ')';
        Exit;
      end;
  end;
  Result := '#<invalid>';
end;

function TLispMachine.AsText(AValue: TValue): string;
begin
  Result := FormatValue(AValue, 0);
end;

function TLispMachine.HeapOffsetOf(AValue: TValue): Integer;
begin
  if (AValue.Tag <> vtCons) and (AValue.Tag <> vtClosure) then
    raise ELispTypeError.Create('значення не зберігається у heap як блок');
  if (AValue.Bits <= 0) or (AValue.Bits > High(Integer)) then
    raise ELispError.Create('некоректний heap handle');
  Result := FHeap.OffsetOf(Integer(AValue.Bits));
end;

function TLispMachine.NewBufferSlot: Integer;
var
  I: Integer;
begin
  for I := 1 to High(FBuffers) do
    if (not FBuffers[I].Active) and (not FBuffers[I].Retired) then
      Exit(I);
  if Length(FBuffers) >= High(Integer) then
    raise ELispBufferError.Create('таблиця буферів вичерпана');
  Result := Length(FBuffers);
  SetLength(FBuffers, Result + 1);
  FBuffers[Result].Generation := 1;
end;

function TLispMachine.AllocBuffer(AByteLength: Integer): TValue;
var
  Slot, Handle: Integer;
begin
  if AByteLength <= 0 then
    raise ELispBufferError.Create('розмір буфера має бути додатним');
  Slot := NewBufferSlot;
  Handle := FHeap.Alloc(AByteLength);
  FBuffers[Slot].HeapHandle := Handle;
  FBuffers[Slot].ByteLength := AByteLength;
  FBuffers[Slot].Active := True;
  Result.Tag := vtHandleBuf;
  Result.Bits := (Int64(FBuffers[Slot].Generation) shl 32) or Int64(Cardinal(Slot));
end;

function TLispMachine.ResolveBuffer(AValue: TValue; out ASlot: Integer): TBufferEntry;
var
  SlotValue, GenerationValue: QWord;
begin
  if AValue.Tag <> vtHandleBuf then
    raise ELispTypeError.Create('очікувався HandleBuf');
  SlotValue := QWord(AValue.Bits) and $FFFFFFFF;
  GenerationValue := QWord(AValue.Bits) shr 32;
  if (SlotValue = 0) or (SlotValue > QWord(High(Integer))) or
     (GenerationValue = 0) or (GenerationValue > QWord(High(Integer))) then
    raise ELispBufferError.Create('некоректний ідентифікатор буфера');
  ASlot := Integer(SlotValue);
  if ASlot > High(FBuffers) then
    raise ELispBufferError.Create('невідомий буфер');
  if (not FBuffers[ASlot].Active) or
     (FBuffers[ASlot].Generation <> Integer(GenerationValue)) then
    raise ELispBufferError.Create('застарілий або звільнений HandleBuf');
  Result := FBuffers[ASlot];
end;

function TLispMachine.BufferSize(AHandle: TValue): Integer;
var
  Slot: Integer;
  Entry: TBufferEntry;
begin
  Entry := ResolveBuffer(AHandle, Slot);
  Result := Entry.ByteLength;
end;

function TLispMachine.ReadBuffer(AHandle: TValue; AOffset, ACount: Integer): TBytes;
var
  Slot: Integer;
  Entry: TBufferEntry;
  FullData: TBytes;
begin
  Entry := ResolveBuffer(AHandle, Slot);
  if (AOffset < 0) or (ACount < 0) or (AOffset > Entry.ByteLength) or
     (ACount > Entry.ByteLength - AOffset) then
    raise ELispBufferError.Create('читання виходить за межі HandleBuf');
  FullData := FHeap.ReadBytes(Entry.HeapHandle, Entry.ByteLength);
  SetLength(Result, ACount);
  if ACount > 0 then
    Move(FullData[AOffset], Result[0], ACount);
end;

procedure TLispMachine.WriteBuffer(AHandle: TValue; AOffset: Integer;
  const AData: TBytes);
var
  Slot: Integer;
  Entry: TBufferEntry;
  FullData: TBytes;
begin
  Entry := ResolveBuffer(AHandle, Slot);
  if (AOffset < 0) or (AOffset > Entry.ByteLength) or
     (Length(AData) > Entry.ByteLength - AOffset) then
    raise ELispBufferError.Create('запис виходить за межі HandleBuf');
  FullData := FHeap.ReadBytes(Entry.HeapHandle, Entry.ByteLength);
  if Length(AData) > 0 then
    Move(AData[0], FullData[AOffset], Length(AData));
  FHeap.WriteBytes(Entry.HeapHandle, FullData);
end;

procedure TLispMachine.ReleaseBuffer(AHandle: TValue);
var
  Slot: Integer;
begin
  ResolveBuffer(AHandle, Slot);
  FHeap.Release(FBuffers[Slot].HeapHandle);
  FBuffers[Slot].HeapHandle := 0;
  FBuffers[Slot].ByteLength := 0;
  FBuffers[Slot].Active := False;
  if FBuffers[Slot].Generation = High(Integer) then
    FBuffers[Slot].Retired := True
  else
    Inc(FBuffers[Slot].Generation);
end;

end.
