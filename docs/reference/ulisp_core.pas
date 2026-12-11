unit ulisp_core;

{$mode objfpc}{$H+}

{
  ULisp core — clean-room tagged-word Lisp execution kernel.

  TCell is a 32-bit value. The three low bits are the tag; the remaining
  29 bits are an immediate signed integer, interned symbol id, primitive
  id, or opaque THeap handle. Cons cells, closures, lexical environments,
  and byte buffers live in uheap. No FFI-facing address or Pascal pointer
  is exposed.

  Heap compaction updates THeap master entries. Lisp words retain the same
  handle payload, including links stored inside cons/closure/environment
  blocks. This is the core identity invariant.

  Deliberate Step 1 boundary: no parser, collector, scheduler, FFI, or GUI.
  Values are created as S-expressions through the constructors below.
}

interface

uses
  SysUtils, uheap;

const
  TAG_MASK = 7;
  TAG_NIL = 0;
  TAG_INT = 1;
  TAG_SYMBOL = 2;
  TAG_CONS = 3;
  TAG_PRIM = 4;
  TAG_CLOSURE = 5;
  TAG_HANDLE = 6;

  LISP_INT_MAX = 268435455;
  LISP_INT_MIN = -268435456;
  LISP_MAX_SYMBOLS = 512;
  LISP_MAX_SYMBOL_NAME = 255;
  LISP_MAX_ENV_BINDINGS = 48;
  LISP_MAX_EVAL_DEPTH = 256;
  LISP_DEFAULT_HEAP_BYTES = 1024 * 1024;

  PR_CONS = 0;
  PR_CAR = 1;
  PR_CDR = 2;
  PR_EQ = 3;
  PR_ATOM = 4;
  PR_ADD = 5;
  PR_SUB = 6;
  PR_MUL = 7;
  PR_DIV = 8;
  PR_LT = 9;
  PR_NUMEQ = 10;
  PR_NULL = 11;
  PR_COUNT = 12;

  NIL_CELL: UInt32 = 0;

type
  TCell = UInt32;

  ELispError = class(Exception);

  { On-heap record layouts; these contain tagged words, never addresses. }
  TConsRec = packed record
    Car: TCell;
    Cdr: TCell;
  end;

  TClosureRec = packed record
    Params: TCell;
    Body: TCell;
    Env: TCell;
  end;

  TEnvEntry = packed record
    Name: TCell;
    Value: TCell;
  end;

  TEnvRec = packed record
    Magic: LongWord;
    Parent: TCell;
    Count: LongInt;
    Entries: array[0..LISP_MAX_ENV_BINDINGS - 1] of TEnvEntry;
  end;

  TBufferHeader = packed record
    Magic: LongWord;
    Size: LongInt;
  end;

  TLisp = class
  private
    FHeap: THeap;
    FAtoms: array of string;
    FGlobal: TCell;
    FEvalDepth: LongInt;

    function AllocateBlock(const AData; ASize: LongInt): LongInt;
    function AllocateBytes(const AData: TBytes): LongInt;
    procedure ReadBlock(AHandle: LongInt; var ADestination; ASize: LongInt);
    procedure WriteBlock(AHandle: LongInt; const ASource; ASize: LongInt);

    function NewEnvironment(AParent: TCell): TCell;
    function ReadEnvironment(AEnvironment: TCell): TEnvRec;
    procedure WriteEnvironment(AEnvironment: TCell; const AData: TEnvRec);
    function ReadCons(AValue: TCell): TConsRec;
    function ReadClosure(AValue: TCell): TClosureRec;
    function ReadBufferHeader(ABuffer: TCell): TBufferHeader;

    function NewClosure(AParams, ABody, AEnvironment: TCell): TCell;
    procedure ValidateParameters(AParams: TCell);
    function ListLength(AList: TCell): LongInt;
    function ListItem(AList: TCell; AIndex: LongInt): TCell;
    function ListTail(AList: TCell; ACount: LongInt): TCell;
    procedure RequireExact(AList: TCell; ACount: LongInt; const AName: string);
    procedure RequireAtLeast(AList: TCell; ACount: LongInt; const AName: string);

    function EvalInternal(AExpression, AEnvironment: TCell): TCell;
    function EvalBody(ABody, AEnvironment: TCell): TCell;
    function EvalCond(AClauses, AEnvironment: TCell): TCell;
    function EvalArguments(AArguments, AEnvironment: TCell): TCell;
    function ApplyList(AFunction, AArguments, AEnvironment: TCell): TCell;
    function ApplyPrimitive(AId: LongInt; AArguments: TCell): TCell;

    procedure SetExisting(AEnvironment, ASymbol, AValue: TCell);
    function LookupInternal(ASymbol, AEnvironment: TCell): TCell;
    function HandlePayload(AValue: TCell; AExpectedTag: LongInt): LongInt;
  public
    constructor Create(AHeapBytes: LongInt = LISP_DEFAULT_HEAP_BYTES);
    destructor Destroy; override;

    { Tagged words and interned atoms. }
    function MakeInt(AValue: Int64): TCell;
    function MakeNil: TCell;
    function MakeSym(const AName: string): TCell;
    function MakePrim(AId: LongInt): TCell;
    function TagOf(AValue: TCell): LongInt;
    function IsNil(AValue: TCell): Boolean;
    function IsInt(AValue: TCell): Boolean;
    function IsSym(AValue: TCell): Boolean;
    function IsCons(AValue: TCell): Boolean;
    function IsPrim(AValue: TCell): Boolean;
    function IsClosure(AValue: TCell): Boolean;
    function IsHandleBuf(AValue: TCell): Boolean;
    function IntValue(AValue: TCell): LongInt;
    function SymName(AValue: TCell): string;

    { Cons and list constructors. }
    function Cons(const ACar, ACdr: TCell): TCell;
    function Car(AValue: TCell): TCell;
    function Cdr(AValue: TCell): TCell;
    function ListOf(const AItems: array of TCell): TCell;

    { Lexical environment operations. }
    function NewFrame(AParent: TCell): TCell;
    function Bind(AEnvironment, ASymbol, AValue: TCell): TCell;
    function Lookup(ASymbol, AEnvironment: TCell): TCell;

    { Function objects and evaluator. }
    function MakeClosure(AParams, ABody, AEnvironment: TCell): TCell;
    function Eval(AExpression, AEnvironment: TCell): TCell;
    function Apply(AFunction: TCell; const AArguments: array of TCell;
      AEnvironment: TCell): TCell;
    procedure InstallPrimitives;

    { Opaque byte buffers. Release requires exclusive ownership: all copies
      of the buffer word must be discarded by the caller before release. }
    function MakeHandleBuf(ASize: LongInt): TCell;
    function HandleBufSize(ABuffer: TCell): LongInt;
    procedure HandleBufWrite(ABuffer: TCell; AOffset: LongInt;
      const AData: array of Byte);
    function HandleBufRead(ABuffer: TCell; AOffset, ACount: LongInt): TBytes;
    procedure ReleaseHandleBuf(var ABuffer: TCell);

    { Heap evidence and compaction. }
    function Compact: LongInt;
    procedure CheckHeap;
    function HeapUsed: LongInt;

    property Global: TCell read FGlobal;
  end;

implementation

const
  MAX_TAG_PAYLOAD = 536870911;
  ENV_MAGIC = $4C454E56;       { "LENV" }
  BUFFER_MAGIC = $4C425546;    { "LBUF" }

function MakeTagged(ATag, APayload: LongInt): TCell;
var
  PayloadBits: LongWord;
begin
  if (ATag < TAG_NIL) or (ATag > TAG_HANDLE) then
    raise ELispError.Create('невідомий тег Lisp-слова');
  if (APayload < 0) or (APayload > MAX_TAG_PAYLOAD) then
    raise ELispError.Create('payload не вміщується у 29-бітне поле');
  PayloadBits := LongWord(APayload);
  Result := TCell((PayloadBits shl 3) or LongWord(ATag));
end;

function TaggedPayload(AValue: TCell): LongInt;
begin
  Result := LongInt(AValue shr 3);
end;

function DecodeSmallInt(AValue: TCell): LongInt;
var
  Raw: LongWord;
begin
  Raw := AValue shr 3;
  if (Raw and $10000000) <> 0 then
    Raw := Raw or $E0000000;
  Result := LongInt(Raw);
end;

function CheckedSmallInt(AValue: Int64): LongInt;
begin
  if (AValue < LISP_INT_MIN) or (AValue > LISP_INT_MAX) then
    raise ELispError.Create('переповнення 29-бітного цілого');
  Result := LongInt(AValue);
end;

constructor TLisp.Create(AHeapBytes: LongInt);
begin
  inherited Create;
  if AHeapBytes < 4096 then
    raise ELispError.Create('розмір купи Lisp має бути не меншим за 4096 байтів');
  FHeap := THeap.Create(AHeapBytes);
  SetLength(FAtoms, 0);
  FEvalDepth := 0;
  FGlobal := NewEnvironment(NIL_CELL);
end;

destructor TLisp.Destroy;
begin
  FreeAndNil(FHeap);
  SetLength(FAtoms, 0);
  inherited Destroy;
end;

function TLisp.AllocateBlock(const AData; ASize: LongInt): LongInt;
begin
  Result := 0;
  if ASize <= 0 then
    raise ELispError.Create('розмір блоку Lisp має бути додатним');
  try
    Result := FHeap.Alloc(ASize);
    try
      WriteBlock(Result, AData, ASize);
    except
      try
        FHeap.Release(Result);
      except
        { Preserve the original allocation/write failure. }
      end;
      Result := 0;
      raise;
    end;
  except
    on E: EHeapError do
      raise ELispError.Create('купа Lisp: ' + E.Message);
  end;
end;

function TLisp.AllocateBytes(const AData: TBytes): LongInt;
begin
  Result := 0;
  if Length(AData) = 0 then
    raise ELispError.Create('порожній блок байтів не допускається');
  try
    Result := FHeap.Alloc(Length(AData));
    try
      FHeap.WriteBytes(Result, AData);
    except
      try
        FHeap.Release(Result);
      except
      end;
      Result := 0;
      raise;
    end;
  except
    on E: EHeapError do
      raise ELispError.Create('купа Lisp: ' + E.Message);
  end;
end;

procedure TLisp.ReadBlock(AHandle: LongInt; var ADestination; ASize: LongInt);
var
  Raw: TBytes;
begin
  if ASize <= 0 then
    raise ELispError.Create('неприпустимий розмір читання з купи');
  try
    Raw := FHeap.ReadBytes(AHandle, ASize);
  except
    on E: EHeapError do
      raise ELispError.Create('читання купи Lisp: ' + E.Message);
  end;
  if Length(Raw) <> ASize then
    raise ELispError.Create('неповний запис у купі Lisp');
  Move(Raw[0], ADestination, ASize);
end;

procedure TLisp.WriteBlock(AHandle: LongInt; const ASource; ASize: LongInt);
var
  Raw: TBytes;
begin
  if ASize <= 0 then
    raise ELispError.Create('неприпустимий розмір запису в купу');
  SetLength(Raw, ASize);
  Move(ASource, Raw[0], ASize);
  try
    FHeap.WriteBytes(AHandle, Raw);
  except
    on E: EHeapError do
      raise ELispError.Create('запис купи Lisp: ' + E.Message);
  end;
end;

function TLisp.TagOf(AValue: TCell): LongInt;
begin
  Result := LongInt(AValue and TCell(TAG_MASK));
  if Result > TAG_HANDLE then
    raise ELispError.Create('зарезервований або пошкоджений тег Lisp-слова');
end;

function TLisp.HandlePayload(AValue: TCell; AExpectedTag: LongInt): LongInt;
begin
  if TagOf(AValue) <> AExpectedTag then
    raise ELispError.Create('неправильний тег handle-значення');
  Result := TaggedPayload(AValue);
  if Result <= 0 then
    raise ELispError.Create('порожній або недійсний handle');
end;

function TLisp.MakeInt(AValue: Int64): TCell;
var
  Bits: LongWord;
begin
  CheckedSmallInt(AValue);
  Bits := LongWord(QWord(AValue) and QWord($FFFFFFFF));
  Result := TCell((Bits shl 3) or LongWord(TAG_INT));
end;

function TLisp.MakeNil: TCell;
begin
  Result := NIL_CELL;
end;

function TLisp.MakeSym(const AName: string): TCell;
var
  I, NewId: LongInt;
begin
  if (Length(AName) = 0) or (Length(AName) > LISP_MAX_SYMBOL_NAME) then
    raise ELispError.Create('ім''я символу має містити 1..255 байтів');
  for I := 0 to High(FAtoms) do
    if FAtoms[I] = AName then
      Exit(MakeTagged(TAG_SYMBOL, I));
  if Length(FAtoms) >= LISP_MAX_SYMBOLS then
    raise ELispError.Create('вичерпано таблицю інтернованих символів');
  NewId := Length(FAtoms);
  SetLength(FAtoms, NewId + 1);
  FAtoms[NewId] := AName;
  Result := MakeTagged(TAG_SYMBOL, NewId);
end;

function TLisp.MakePrim(AId: LongInt): TCell;
begin
  if (AId < 0) or (AId >= PR_COUNT) then
    raise ELispError.Create('неприпустимий ID примітиву');
  Result := MakeTagged(TAG_PRIM, AId);
end;

function TLisp.IsNil(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_NIL;
end;

function TLisp.IsInt(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_INT;
end;

function TLisp.IsSym(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_SYMBOL;
end;

function TLisp.IsCons(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_CONS;
end;

function TLisp.IsPrim(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_PRIM;
end;

function TLisp.IsClosure(AValue: TCell): Boolean;
begin
  Result := TagOf(AValue) = TAG_CLOSURE;
end;

function TLisp.IsHandleBuf(AValue: TCell): Boolean;
var
  Header: TBufferHeader;
begin
  Result := False;
  if TagOf(AValue) <> TAG_HANDLE then
    Exit;
  try
    Header := ReadBufferHeader(AValue);
    Result := Header.Magic = BUFFER_MAGIC;
  except
    on E: Exception do
      Result := False;
  end;
end;

function TLisp.IntValue(AValue: TCell): LongInt;
begin
  if TagOf(AValue) <> TAG_INT then
    raise ELispError.Create('очікувалося ціле Lisp-значення');
  Result := DecodeSmallInt(AValue);
end;

function TLisp.SymName(AValue: TCell): string;
var
  Id: LongInt;
begin
  if TagOf(AValue) <> TAG_SYMBOL then
    raise ELispError.Create('очікувався символ');
  Id := TaggedPayload(AValue);
  if (Id < 0) or (Id >= Length(FAtoms)) then
    raise ELispError.Create('пошкоджений ID інтернованого символу');
  Result := FAtoms[Id];
end;

function TLisp.ReadCons(AValue: TCell): TConsRec;
var
  Handle: LongInt;
begin
  Handle := HandlePayload(AValue, TAG_CONS);
  ReadBlock(Handle, Result, SizeOf(TConsRec));
end;

function TLisp.ReadClosure(AValue: TCell): TClosureRec;
var
  Handle: LongInt;
begin
  Handle := HandlePayload(AValue, TAG_CLOSURE);
  ReadBlock(Handle, Result, SizeOf(TClosureRec));
  if (TagOf(Result.Params) <> TAG_NIL) and
     (TagOf(Result.Params) <> TAG_CONS) then
    raise ELispError.Create('пошкоджений список параметрів замикання');
end;

function TLisp.ReadEnvironment(AEnvironment: TCell): TEnvRec;
var
  Handle: LongInt;
begin
  Handle := HandlePayload(AEnvironment, TAG_HANDLE);
  ReadBlock(Handle, Result, SizeOf(TEnvRec));
  if Result.Magic <> ENV_MAGIC then
    raise ELispError.Create('handle не є кадром середовища');
  if (Result.Count < 0) or (Result.Count > LISP_MAX_ENV_BINDINGS) then
    raise ELispError.Create('пошкоджений лічильник прив''язок середовища');
end;

procedure TLisp.WriteEnvironment(AEnvironment: TCell; const AData: TEnvRec);
var
  Handle: LongInt;
begin
  Handle := HandlePayload(AEnvironment, TAG_HANDLE);
  WriteBlock(Handle, AData, SizeOf(TEnvRec));
end;

function TLisp.ReadBufferHeader(ABuffer: TCell): TBufferHeader;
var
  Handle: LongInt;
begin
  Handle := HandlePayload(ABuffer, TAG_HANDLE);
  ReadBlock(Handle, Result, SizeOf(TBufferHeader));
  if Result.Magic <> BUFFER_MAGIC then
    raise ELispError.Create('handle не є HandleBuf');
  if Result.Size <= 0 then
    raise ELispError.Create('пошкоджений розмір HandleBuf');
end;

function TLisp.NewEnvironment(AParent: TCell): TCell;
var
  Data: TEnvRec;
  ParentData: TEnvRec;
  Handle: LongInt;
begin
  if not IsNil(AParent) then
    ParentData := ReadEnvironment(AParent);
  FillChar(Data, SizeOf(Data), 0);
  Data.Magic := ENV_MAGIC;
  Data.Parent := AParent;
  Data.Count := 0;
  Handle := AllocateBlock(Data, SizeOf(Data));
  Result := MakeTagged(TAG_HANDLE, Handle);
end;

function TLisp.NewFrame(AParent: TCell): TCell;
begin
  Result := NewEnvironment(AParent);
end;

function TLisp.Bind(AEnvironment, ASymbol, AValue: TCell): TCell;
var
  Data: TEnvRec;
  I: LongInt;
begin
  if TagOf(ASymbol) <> TAG_SYMBOL then
    raise ELispError.Create('ключ середовища має бути символом');
  TagOf(AValue);
  Data := ReadEnvironment(AEnvironment);
  for I := Data.Count - 1 downto 0 do
    if Data.Entries[I].Name = ASymbol then
    begin
      Data.Entries[I].Value := AValue;
      WriteEnvironment(AEnvironment, Data);
      Exit(AEnvironment);
    end;
  if Data.Count >= LISP_MAX_ENV_BINDINGS then
    raise ELispError.Create('вичерпано прив''язки кадру середовища');
  Data.Entries[Data.Count].Name := ASymbol;
  Data.Entries[Data.Count].Value := AValue;
  Inc(Data.Count);
  WriteEnvironment(AEnvironment, Data);
  Result := AEnvironment;
end;

function TLisp.LookupInternal(ASymbol, AEnvironment: TCell): TCell;
var
  Frame: TCell;
  Data: TEnvRec;
  I: LongInt;
begin
  if TagOf(ASymbol) <> TAG_SYMBOL then
    raise ELispError.Create('пошук у середовищі очікує символ');
  Frame := AEnvironment;
  while not IsNil(Frame) do
  begin
    Data := ReadEnvironment(Frame);
    for I := Data.Count - 1 downto 0 do
      if Data.Entries[I].Name = ASymbol then
        Exit(Data.Entries[I].Value);
    Frame := Data.Parent;
  end;
  raise ELispError.Create('незв''язаний символ: ' + SymName(ASymbol));
end;

function TLisp.Lookup(ASymbol, AEnvironment: TCell): TCell;
begin
  Result := LookupInternal(ASymbol, AEnvironment);
end;

procedure TLisp.SetExisting(AEnvironment, ASymbol, AValue: TCell);
var
  Frame: TCell;
  Data: TEnvRec;
  I: LongInt;
begin
  if TagOf(ASymbol) <> TAG_SYMBOL then
    raise ELispError.Create('set!: ціль має бути символом');
  TagOf(AValue);
  Frame := AEnvironment;
  while not IsNil(Frame) do
  begin
    Data := ReadEnvironment(Frame);
    for I := Data.Count - 1 downto 0 do
      if Data.Entries[I].Name = ASymbol then
      begin
        Data.Entries[I].Value := AValue;
        WriteEnvironment(Frame, Data);
        Exit;
      end;
    Frame := Data.Parent;
  end;
  raise ELispError.Create('set! незв''язаного символу: ' + SymName(ASymbol));
end;

function TLisp.ListLength(AList: TCell): LongInt;
var
  Current: TCell;
  Cell: TConsRec;
begin
  Result := 0;
  Current := AList;
  while not IsNil(Current) do
  begin
    Cell := ReadCons(Current);
    Inc(Result);
    if Result > FHeap.HandleCount + 1 then
      raise ELispError.Create('циклічний або пошкоджений список');
    Current := Cell.Cdr;
  end;
end;

function TLisp.ListItem(AList: TCell; AIndex: LongInt): TCell;
var
  Current: TCell;
  Cell: TConsRec;
  I: LongInt;
begin
  if AIndex < 0 then
    raise ELispError.Create('від''ємний індекс списку');
  Current := AList;
  for I := 0 to AIndex do
  begin
    Cell := ReadCons(Current);
    if I = AIndex then
      Exit(Cell.Car);
    Current := Cell.Cdr;
  end;
  raise ELispError.Create('індекс списку поза межами');
end;

function TLisp.ListTail(AList: TCell; ACount: LongInt): TCell;
var
  Current: TCell;
  Cell: TConsRec;
  I: LongInt;
begin
  if ACount < 0 then
    raise ELispError.Create('від''ємна довжина хвоста списку');
  Current := AList;
  for I := 1 to ACount do
  begin
    Cell := ReadCons(Current);
    Current := Cell.Cdr;
  end;
  Result := Current;
end;

procedure TLisp.RequireExact(AList: TCell; ACount: LongInt; const AName: string);
var
  Actual: LongInt;
begin
  Actual := ListLength(AList);
  if Actual <> ACount then
    raise ELispError.CreateFmt('%s: очікувалося %d аргумент(ів), отримано %d',
      [AName, ACount, Actual]);
end;

procedure TLisp.RequireAtLeast(AList: TCell; ACount: LongInt; const AName: string);
var
  Actual: LongInt;
begin
  Actual := ListLength(AList);
  if Actual < ACount then
    raise ELispError.CreateFmt('%s: потрібно щонайменше %d аргумент(ів), отримано %d',
      [AName, ACount, Actual]);
end;

function TLisp.MakeClosure(AParams, ABody, AEnvironment: TCell): TCell;
var
  Data: TClosureRec;
  EnvData: TEnvRec;
  Handle: LongInt;
begin
  ValidateParameters(AParams);
  if IsNil(ABody) then
    raise ELispError.Create('lambda: тіло не може бути порожнім');
  ListLength(ABody);
  EnvData := ReadEnvironment(AEnvironment);
  Data.Params := AParams;
  Data.Body := ABody;
  Data.Env := AEnvironment;
  Handle := AllocateBlock(Data, SizeOf(Data));
  Result := MakeTagged(TAG_CLOSURE, Handle);
end;

function TLisp.NewClosure(AParams, ABody, AEnvironment: TCell): TCell;
begin
  Result := MakeClosure(AParams, ABody, AEnvironment);
end;

procedure TLisp.ValidateParameters(AParams: TCell);
var
  Current: TCell;
  Cell: TConsRec;
  Seen: array of TCell;
  Candidate: TCell;
  I, J, Count: LongInt;
begin
  Count := ListLength(AParams);
  if Count > LISP_MAX_ENV_BINDINGS then
    raise ELispError.Create('lambda: забагато параметрів');
  SetLength(Seen, 0);
  Current := AParams;
  for I := 0 to Count - 1 do
  begin
    Cell := ReadCons(Current);
    Candidate := Cell.Car;
    if TagOf(Candidate) <> TAG_SYMBOL then
      raise ELispError.Create('lambda: кожен параметр має бути символом');
    for J := 0 to High(Seen) do
      if Seen[J] = Candidate then
        raise ELispError.Create('lambda: повторний параметр');
    SetLength(Seen, Length(Seen) + 1);
    Seen[High(Seen)] := Candidate;
    Current := Cell.Cdr;
  end;
end;

function TLisp.Cons(const ACar, ACdr: TCell): TCell;
var
  Data: TConsRec;
  Handle: LongInt;
begin
  TagOf(ACar);
  TagOf(ACdr);
  Data.Car := ACar;
  Data.Cdr := ACdr;
  Handle := AllocateBlock(Data, SizeOf(Data));
  Result := MakeTagged(TAG_CONS, Handle);
end;

function TLisp.Car(AValue: TCell): TCell;
var
  Data: TConsRec;
begin
  if IsNil(AValue) then
    Exit(NIL_CELL);
  Data := ReadCons(AValue);
  Result := Data.Car;
end;

function TLisp.Cdr(AValue: TCell): TCell;
var
  Data: TConsRec;
begin
  if IsNil(AValue) then
    Exit(NIL_CELL);
  Data := ReadCons(AValue);
  Result := Data.Cdr;
end;

function TLisp.ListOf(const AItems: array of TCell): TCell;
var
  I: LongInt;
begin
  Result := NIL_CELL;
  for I := High(AItems) downto Low(AItems) do
    Result := Cons(AItems[I], Result);
end;

function TLisp.EvalBody(ABody, AEnvironment: TCell): TCell;
var
  Current: TCell;
  Cell: TConsRec;
begin
  Result := NIL_CELL;
  Current := ABody;
  while not IsNil(Current) do
  begin
    Cell := ReadCons(Current);
    Result := Eval(Cell.Car, AEnvironment);
    Current := Cell.Cdr;
  end;
end;

function TLisp.EvalCond(AClauses, AEnvironment: TCell): TCell;
var
  CurrentClause: TCell;
  ClauseCell, TestCell: TConsRec;
  TestValue: TCell;
  IsElse: Boolean;
begin
  CurrentClause := AClauses;
  while not IsNil(CurrentClause) do
  begin
    ClauseCell := ReadCons(CurrentClause);
    if IsNil(ClauseCell.Car) then
      raise ELispError.Create('cond: порожня гілка');
    TestCell := ReadCons(ClauseCell.Car);
    IsElse := IsSym(TestCell.Car) and (SymName(TestCell.Car) = 'else');
    if IsElse then
      TestValue := MakeSym('t')
    else
      TestValue := Eval(TestCell.Car, AEnvironment);
    if not IsNil(TestValue) then
    begin
      if IsNil(TestCell.Cdr) then
        Exit(TestValue);
      Exit(EvalBody(TestCell.Cdr, AEnvironment));
    end;
    CurrentClause := ClauseCell.Cdr;
  end;
  Result := NIL_CELL;
end;

function TLisp.EvalArguments(AArguments, AEnvironment: TCell): TCell;
var
  Current, Reversed: TCell;
  Cell: TConsRec;
begin
  Current := AArguments;
  Reversed := NIL_CELL;
  while not IsNil(Current) do
  begin
    Cell := ReadCons(Current);
    Reversed := Cons(Eval(Cell.Car, AEnvironment), Reversed);
    Current := Cell.Cdr;
  end;

  Result := NIL_CELL;
  Current := Reversed;
  while not IsNil(Current) do
  begin
    Cell := ReadCons(Current);
    Result := Cons(Cell.Car, Result);
    Current := Cell.Cdr;
  end;
end;

function TLisp.EvalInternal(AExpression, AEnvironment: TCell): TCell;
var
  ExpressionCell, HeadCell: TConsRec;
  Head, Arguments, Name, Value: TCell;
  SpecialName: string;
begin
  { Validate the lexical frame even for self-evaluating expressions. }
  ReadEnvironment(AEnvironment);

  if IsSym(AExpression) then
    Exit(LookupInternal(AExpression, AEnvironment));
  if not IsCons(AExpression) then
    Exit(AExpression);

  ExpressionCell := ReadCons(AExpression);
  Head := ExpressionCell.Car;
  Arguments := ExpressionCell.Cdr;

  if IsSym(Head) then
  begin
    SpecialName := SymName(Head);

    if SpecialName = 'quote' then
    begin
      RequireExact(Arguments, 1, 'quote');
      Exit(ListItem(Arguments, 0));
    end;

    if SpecialName = 'cond' then
      Exit(EvalCond(Arguments, AEnvironment));

    if SpecialName = 'lambda' then
    begin
      RequireAtLeast(Arguments, 2, 'lambda');
      Name := ListItem(Arguments, 0);
      Exit(NewClosure(Name, ListTail(Arguments, 1), AEnvironment));
    end;

    if SpecialName = 'define' then
    begin
      RequireExact(Arguments, 2, 'define');
      Name := ListItem(Arguments, 0);
      if not IsSym(Name) then
        raise ELispError.Create('define: ім''я має бути символом');
      Value := Eval(ListItem(Arguments, 1), AEnvironment);
      Bind(AEnvironment, Name, Value);
      Exit(Value);
    end;

    if SpecialName = 'set!' then
    begin
      RequireExact(Arguments, 2, 'set!');
      Name := ListItem(Arguments, 0);
      if not IsSym(Name) then
        raise ELispError.Create('set!: ціль має бути символом');
      Value := Eval(ListItem(Arguments, 1), AEnvironment);
      SetExisting(AEnvironment, Name, Value);
      Exit(Value);
    end;

    if SpecialName = 'if' then
    begin
      RequireExact(Arguments, 3, 'if');
      if not IsNil(Eval(ListItem(Arguments, 0), AEnvironment)) then
        Exit(Eval(ListItem(Arguments, 1), AEnvironment));
      Exit(Eval(ListItem(Arguments, 2), AEnvironment));
    end;

    if SpecialName = 'begin' then
      Exit(EvalBody(Arguments, AEnvironment));
  end;

  Value := Eval(Head, AEnvironment);
  Arguments := EvalArguments(Arguments, AEnvironment);
  Result := ApplyList(Value, Arguments, AEnvironment);
end;

function TLisp.Eval(AExpression, AEnvironment: TCell): TCell;
begin
  if FEvalDepth >= LISP_MAX_EVAL_DEPTH then
    raise ELispError.Create('перевищено максимальну глибину Eval');
  Inc(FEvalDepth);
  try
    Result := EvalInternal(AExpression, AEnvironment);
  finally
    Dec(FEvalDepth);
  end;
end;

function TLisp.Apply(AFunction: TCell; const AArguments: array of TCell;
  AEnvironment: TCell): TCell;
var
  ArgumentList: TCell;
begin
  ReadEnvironment(AEnvironment);
  ArgumentList := ListOf(AArguments);
  Result := ApplyList(AFunction, ArgumentList, AEnvironment);
end;

function TLisp.ApplyList(AFunction, AArguments, AEnvironment: TCell): TCell;
var
  FunctionTag: LongInt;
  ClosureData: TClosureRec;
  NewEnvironmentRef, CurrentParams, CurrentArgs: TCell;
  ParamCell, ArgCell: TConsRec;
  ParamCount, ArgCount, I: LongInt;
begin
  FunctionTag := TagOf(AFunction);
  if FunctionTag = TAG_PRIM then
    Exit(ApplyPrimitive(TaggedPayload(AFunction), AArguments));

  if FunctionTag = TAG_CLOSURE then
  begin
    ClosureData := ReadClosure(AFunction);
    ParamCount := ListLength(ClosureData.Params);
    ArgCount := ListLength(AArguments);
    if ParamCount <> ArgCount then
      raise ELispError.CreateFmt('lambda: очікувалося %d аргумент(ів), отримано %d',
        [ParamCount, ArgCount]);

    NewEnvironmentRef := NewEnvironment(ClosureData.Env);
    CurrentParams := ClosureData.Params;
    CurrentArgs := AArguments;
    for I := 0 to ParamCount - 1 do
    begin
      ParamCell := ReadCons(CurrentParams);
      ArgCell := ReadCons(CurrentArgs);
      Bind(NewEnvironmentRef, ParamCell.Car, ArgCell.Car);
      CurrentParams := ParamCell.Cdr;
      CurrentArgs := ArgCell.Cdr;
    end;
    Exit(EvalBody(ClosureData.Body, NewEnvironmentRef));
  end;

  raise ELispError.Create('спроба викликати значення, яке не є функцією');
end;

function TLisp.ApplyPrimitive(AId: LongInt; AArguments: TCell): TCell;
var
  Count, I: LongInt;
  Accumulator, Operand: Int64;
  LeftValue, RightValue: LongInt;
begin
  Count := ListLength(AArguments);
  case AId of
    PR_CONS:
      begin
        RequireExact(AArguments, 2, 'cons');
        Exit(Cons(ListItem(AArguments, 0), ListItem(AArguments, 1)));
      end;
    PR_CAR:
      begin
        RequireExact(AArguments, 1, 'car');
        Exit(Car(ListItem(AArguments, 0)));
      end;
    PR_CDR:
      begin
        RequireExact(AArguments, 1, 'cdr');
        Exit(Cdr(ListItem(AArguments, 0)));
      end;
    PR_EQ:
      begin
        RequireExact(AArguments, 2, 'eq');
        if ListItem(AArguments, 0) = ListItem(AArguments, 1) then
          Exit(MakeSym('t'))
        else
          Exit(NIL_CELL);
      end;
    PR_ATOM:
      begin
        RequireExact(AArguments, 1, 'atom');
        if IsCons(ListItem(AArguments, 0)) then
          Exit(NIL_CELL)
        else
          Exit(MakeSym('t'));
      end;
    PR_NULL:
      begin
        RequireExact(AArguments, 1, 'null');
        if IsNil(ListItem(AArguments, 0)) then
          Exit(MakeSym('t'))
        else
          Exit(NIL_CELL);
      end;
    PR_ADD:
      begin
        Accumulator := 0;
        for I := 0 to Count - 1 do
        begin
          Accumulator := Accumulator + IntValue(ListItem(AArguments, I));
          CheckedSmallInt(Accumulator);
        end;
        Exit(MakeInt(Accumulator));
      end;
    PR_SUB:
      begin
        RequireAtLeast(AArguments, 1, '-');
        Accumulator := IntValue(ListItem(AArguments, 0));
        if Count = 1 then
          Accumulator := -Accumulator
        else
          for I := 1 to Count - 1 do
          begin
            Accumulator := Accumulator - IntValue(ListItem(AArguments, I));
            CheckedSmallInt(Accumulator);
          end;
        Exit(MakeInt(Accumulator));
      end;
    PR_MUL:
      begin
        Accumulator := 1;
        for I := 0 to Count - 1 do
        begin
          Accumulator := Accumulator * IntValue(ListItem(AArguments, I));
          CheckedSmallInt(Accumulator);
        end;
        Exit(MakeInt(Accumulator));
      end;
    PR_DIV:
      begin
        RequireAtLeast(AArguments, 2, '/');
        Accumulator := IntValue(ListItem(AArguments, 0));
        for I := 1 to Count - 1 do
        begin
          Operand := IntValue(ListItem(AArguments, I));
          if Operand = 0 then
            raise ELispError.Create('ділення на нуль');
          Accumulator := Accumulator div Operand;
          CheckedSmallInt(Accumulator);
        end;
        Exit(MakeInt(Accumulator));
      end;
    PR_LT:
      begin
        RequireExact(AArguments, 2, '<');
        LeftValue := IntValue(ListItem(AArguments, 0));
        RightValue := IntValue(ListItem(AArguments, 1));
        if LeftValue < RightValue then
          Exit(MakeSym('t'))
        else
          Exit(NIL_CELL);
      end;
    PR_NUMEQ:
      begin
        RequireExact(AArguments, 2, '=');
        LeftValue := IntValue(ListItem(AArguments, 0));
        RightValue := IntValue(ListItem(AArguments, 1));
        if LeftValue = RightValue then
          Exit(MakeSym('t'))
        else
          Exit(NIL_CELL);
      end;
  end;
  raise ELispError.CreateFmt('невідомий примітив %d', [AId]);
end;

procedure TLisp.InstallPrimitives;
begin
  Bind(FGlobal, MakeSym('nil'), NIL_CELL);
  Bind(FGlobal, MakeSym('t'), MakeSym('t'));
  Bind(FGlobal, MakeSym('cons'), MakePrim(PR_CONS));
  Bind(FGlobal, MakeSym('car'), MakePrim(PR_CAR));
  Bind(FGlobal, MakeSym('cdr'), MakePrim(PR_CDR));
  Bind(FGlobal, MakeSym('eq'), MakePrim(PR_EQ));
  Bind(FGlobal, MakeSym('atom'), MakePrim(PR_ATOM));
  Bind(FGlobal, MakeSym('null'), MakePrim(PR_NULL));
  Bind(FGlobal, MakeSym('+'), MakePrim(PR_ADD));
  Bind(FGlobal, MakeSym('-'), MakePrim(PR_SUB));
  Bind(FGlobal, MakeSym('*'), MakePrim(PR_MUL));
  Bind(FGlobal, MakeSym('/'), MakePrim(PR_DIV));
  Bind(FGlobal, MakeSym('<'), MakePrim(PR_LT));
  Bind(FGlobal, MakeSym('='), MakePrim(PR_NUMEQ));
end;

function TLisp.MakeHandleBuf(ASize: LongInt): TCell;
var
  Header: TBufferHeader;
  Raw: TBytes;
  TotalSize, Handle: LongInt;
begin
  if (ASize <= 0) or (ASize > High(LongInt) - SizeOf(TBufferHeader)) then
    raise ELispError.Create('неприпустимий розмір HandleBuf');
  TotalSize := SizeOf(TBufferHeader) + ASize;
  SetLength(Raw, TotalSize);
  FillChar(Raw[0], TotalSize, 0);
  Header.Magic := BUFFER_MAGIC;
  Header.Size := ASize;
  Move(Header, Raw[0], SizeOf(Header));
  Handle := AllocateBytes(Raw);
  Result := MakeTagged(TAG_HANDLE, Handle);
end;

function TLisp.HandleBufSize(ABuffer: TCell): LongInt;
begin
  Result := ReadBufferHeader(ABuffer).Size;
end;

procedure TLisp.HandleBufWrite(ABuffer: TCell; AOffset: LongInt;
  const AData: array of Byte);
var
  Header: TBufferHeader;
  Handle, TotalSize, I: LongInt;
  Raw: TBytes;
begin
  Header := ReadBufferHeader(ABuffer);
  if (AOffset < 0) or (AOffset > Header.Size) or
     (Length(AData) > Header.Size - AOffset) then
    raise ELispError.Create('запис HandleBuf поза межами');
  Handle := HandlePayload(ABuffer, TAG_HANDLE);
  TotalSize := SizeOf(TBufferHeader) + Header.Size;
  try
    Raw := FHeap.ReadBytes(Handle, TotalSize);
  except
    on E: EHeapError do
      raise ELispError.Create('читання HandleBuf: ' + E.Message);
  end;
  if Length(Raw) <> TotalSize then
    raise ELispError.Create('пошкоджений розмір блока HandleBuf');
  for I := 0 to High(AData) do
    Raw[SizeOf(TBufferHeader) + AOffset + I] := AData[I];
  try
    FHeap.WriteBytes(Handle, Raw);
  except
    on E: EHeapError do
      raise ELispError.Create('запис HandleBuf: ' + E.Message);
  end;
end;

function TLisp.HandleBufRead(ABuffer: TCell; AOffset, ACount: LongInt): TBytes;
var
  Header: TBufferHeader;
  Handle, TotalSize, I: LongInt;
  Raw: TBytes;
begin
  Header := ReadBufferHeader(ABuffer);
  if (AOffset < 0) or (ACount < 0) or (AOffset > Header.Size) or
     (ACount > Header.Size - AOffset) then
    raise ELispError.Create('читання HandleBuf поза межами');
  Handle := HandlePayload(ABuffer, TAG_HANDLE);
  TotalSize := SizeOf(TBufferHeader) + Header.Size;
  try
    Raw := FHeap.ReadBytes(Handle, TotalSize);
  except
    on E: EHeapError do
      raise ELispError.Create('читання HandleBuf: ' + E.Message);
  end;
  if Length(Raw) <> TotalSize then
    raise ELispError.Create('пошкоджений розмір блока HandleBuf');
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
    Result[I] := Raw[SizeOf(TBufferHeader) + AOffset + I];
end;

procedure TLisp.ReleaseHandleBuf(var ABuffer: TCell);
var
  Handle: LongInt;
  Header: TBufferHeader;
begin
  Header := ReadBufferHeader(ABuffer);
  if Header.Magic <> BUFFER_MAGIC then
    raise ELispError.Create('звільнити можна лише HandleBuf');
  Handle := HandlePayload(ABuffer, TAG_HANDLE);
  try
    FHeap.Release(Handle);
  except
    on E: EHeapError do
      raise ELispError.Create('звільнення HandleBuf: ' + E.Message);
  end;
  ABuffer := NIL_CELL;
end;

function TLisp.Compact: LongInt;
var
  Moves: TMoves;
begin
  Moves := FHeap.Compact;
  FHeap.CheckInvariants;
  Result := Length(Moves);
end;

procedure TLisp.CheckHeap;
begin
  FHeap.CheckInvariants;
end;

function TLisp.HeapUsed: LongInt;
begin
  Result := FHeap.UsedBytes;
end;

initialization
  { Юніт сам ініціалізує себе при завантаженні. Інакше будь-який
    виклик, що забув LispInit, отримує незв'язані примітиви й падає
    на першому ж виразі — саме це сталося з lisp_core_test.pas. }
  LispInit;

end.
