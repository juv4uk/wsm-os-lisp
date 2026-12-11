unit ulisp_core;
{$mode objfpc}{$H+}

{ Ядро Лісп-машини: теговані клітинки, таблиця символів, примітиви,
  Eval / Apply із лексичним замиканням.

  Clean room: власний код, без сторонніх залежностей.
  Клітинки адресуються ІНДЕКСАМИ, не покажчиками — тому пересування
  пам'яті не робить посилань невалідними. Це та сама властивість, що
  й Handle у купі: програма не має способу дістати сиру адресу.

  Межі Кроку 1 (свідомо): збирача сміття немає, клітинки не звільняються.
  GC — окремий крок, не змішується з цим. }

interface

uses
  SysUtils;

const
  MAX_CELLS     = 8192;
  MAX_SYMBOLS   = 512;
  MAX_FRAMES    = 1024;
  MAX_FRAME_VARS = 32;
  MAX_CLOSURES  = 512;

  { Ідентифікатори примітивів }
  PR_CONS = 0;
  PR_CAR  = 1;
  PR_CDR  = 2;
  PR_EQ   = 3;
  PR_ATOM = 4;
  PR_ADD  = 5;
  PR_SUB  = 6;
  PR_MUL  = 7;
  PR_LT   = 8;
  PR_NUMEQ = 9;
  PR_NULL = 10;
  PR_COUNT = 11;

type
  TTag = (tgNil, tgInt, tgSymbol, tgCons, tgPrim, tgClosure);

  TCell = record
    tag: TTag;
    ival: LongInt;      { ціле / id символу / id примітива / індекс замикання }
    carIdx: LongInt;
    cdrIdx: LongInt;
  end;

  TFrame = record
    syms: array[0..MAX_FRAME_VARS-1] of LongInt;
    vals: array[0..MAX_FRAME_VARS-1] of LongInt;
    count: LongInt;
    parent: LongInt;    { -1 = корінь }
  end;

  TClosure = record
    params: LongInt;    { список id символів }
    body: LongInt;      { список форм }
    env: LongInt;       { кадр, у якому створено }
  end;

  ELispError = class(Exception);

var
  cells: array[0..MAX_CELLS-1] of TCell;
  cellUsed: LongInt;
  symNames: array[0..MAX_SYMBOLS-1] of ShortString;
  symCount: LongInt;
  frames: array[0..MAX_FRAMES-1] of TFrame;
  frameUsed: LongInt;
  closures: array[0..MAX_CLOSURES-1] of TClosure;
  closureUsed: LongInt;
  NilCell: LongInt;
  SymNil, SymT, SymQuote, SymCond, SymLambda, SymDefine, SymSet: LongInt;

procedure LispInit;
function NewCell(tag: TTag): LongInt;
function Intern(const name: ShortString): LongInt;
function SymbolName(sym: LongInt): ShortString;
function MakeInt(v: LongInt): LongInt;
function MakeNil: LongInt;
function MakeSymbol(id: LongInt): LongInt;
function MakePrim(id: LongInt): LongInt;
function MakeClosure(params, body, env: LongInt): LongInt;
function Cons(a, b: LongInt): LongInt;
function Car(x: LongInt): LongInt;
function Cdr(x: LongInt): LongInt;
function NewFrame(parent: LongInt): LongInt;
function GlobalEnv: LongInt;
function Bind(frame, sym, val: LongInt): LongInt;
function Lookup(sym, env: LongInt): LongInt;
function Eval(x, env: LongInt): LongInt;
function Apply(fn, args, env: LongInt): LongInt;
function ListOf(const items: array of LongInt): LongInt;

function CellTag(x: LongInt): TTag;
function IsNil(x: LongInt): Boolean;
function IsInt(x: LongInt): Boolean;
function IsSymbol(x: LongInt): Boolean;
function IsCons(x: LongInt): Boolean;
function IntVal(x: LongInt): LongInt;

implementation

procedure LispInit;
var
  i: LongInt;
  p: LongInt;
begin
  cellUsed := 0;
  symCount := 0;
  frameUsed := 0;
  closureUsed := 0;

  { Клітинка 0 — це nil. Резервуємо її першою, щоб індекс 0 був nil. }
  NilCell := NewCell(tgNil);

  SymNil     := Intern('nil');
  SymT       := Intern('t');
  SymQuote   := Intern('quote');
  SymCond    := Intern('cond');
  SymLambda  := Intern('lambda');
  SymDefine  := Intern('define');
  SymSet     := Intern('set!');

  { Примітиви прив'язуємо в кореневому кадрі. }
  p := GlobalEnv;
  Bind(p, SymNil, NilCell);
  Bind(p, SymT, MakeSymbol(SymT));
  Bind(p, Intern('cons'), MakePrim(PR_CONS));
  Bind(p, Intern('car'),  MakePrim(PR_CAR));
  Bind(p, Intern('cdr'),  MakePrim(PR_CDR));
  Bind(p, Intern('eq'),   MakePrim(PR_EQ));
  Bind(p, Intern('atom'), MakePrim(PR_ATOM));
  Bind(p, Intern('+'),    MakePrim(PR_ADD));
  Bind(p, Intern('-'),    MakePrim(PR_SUB));
  Bind(p, Intern('*'),    MakePrim(PR_MUL));
  Bind(p, Intern('<'),    MakePrim(PR_LT));
  Bind(p, Intern('='),    MakePrim(PR_NUMEQ));
  Bind(p, Intern('null'), MakePrim(PR_NULL));

  for i := 0 to PR_COUNT - 1 do
    Bind(p, Intern('prim-' + IntToStr(i)), MakePrim(i));
end;

function NewCell(tag: TTag): LongInt;
begin
  if cellUsed >= MAX_CELLS then
    raise ELispError.Create('вичерпано клітинки');
  Result := cellUsed;
  cells[Result].tag := tag;
  cells[Result].ival := 0;
  cells[Result].carIdx := -1;
  cells[Result].cdrIdx := -1;
  Inc(cellUsed);
end;

function Intern(const name: ShortString): LongInt;
var
  i: LongInt;
begin
  for i := 0 to symCount - 1 do
    if symNames[i] = name then
      Exit(i);
  if symCount >= MAX_SYMBOLS then
    raise ELispError.Create('вичерпано таблицю символів');
  symNames[symCount] := name;
  Inc(symCount);
  Result := symCount - 1;
end;

function SymbolName(sym: LongInt): ShortString;
begin
  if (sym < 0) or (sym >= symCount) then
    raise ELispError.Create('неприпустимий id символу');
  Result := symNames[sym];
end;

function MakeInt(v: LongInt): LongInt;
begin
  Result := NewCell(tgInt);
  cells[Result].ival := v;
end;

function MakeNil: LongInt;
begin
  Result := NilCell;
end;

function MakeSymbol(id: LongInt): LongInt;
begin
  Result := NewCell(tgSymbol);
  cells[Result].ival := id;
end;

function MakePrim(id: LongInt): LongInt;
begin
  Result := NewCell(tgPrim);
  cells[Result].ival := id;
end;

function MakeClosure(params, body, env: LongInt): LongInt;
begin
  if closureUsed >= MAX_CLOSURES then
    raise ELispError.Create('вичерпано замикання');
  closures[closureUsed].params := params;
  closures[closureUsed].body := body;
  closures[closureUsed].env := env;
  Result := NewCell(tgClosure);
  cells[Result].ival := closureUsed;
  Inc(closureUsed);
end;

function Cons(a, b: LongInt): LongInt;
begin
  Result := NewCell(tgCons);
  cells[Result].carIdx := a;
  cells[Result].cdrIdx := b;
end;

function Car(x: LongInt): LongInt;
begin
  if cells[x].tag <> tgCons then
    raise ELispError.Create('car від не-cons');
  Result := cells[x].carIdx;
end;

function Cdr(x: LongInt): LongInt;
begin
  if cells[x].tag <> tgCons then
    raise ELispError.Create('cdr від не-cons');
  Result := cells[x].cdrIdx;
end;

function NewFrame(parent: LongInt): LongInt;
begin
  if frameUsed >= MAX_FRAMES then
    raise ELispError.Create('вичерпано кадри');
  Result := frameUsed;
  frames[Result].count := 0;
  frames[Result].parent := parent;
  Inc(frameUsed);
end;

function GlobalEnv: LongInt;
begin
  if frameUsed = 0 then
    Exit(NewFrame(-1));
  Result := 0;
end;

function Bind(frame, sym, val: LongInt): LongInt;
begin
  if frames[frame].count >= MAX_FRAME_VARS then
    raise ELispError.Create('вичерпано змінні кадру');
  Result := frame;
  frames[frame].syms[frames[frame].count] := sym;
  frames[frame].vals[frames[frame].count] := val;
  Inc(frames[frame].count);
end;

function Lookup(sym, env: LongInt): LongInt;
var
  f, i: LongInt;
begin
  f := env;
  while f >= 0 do
  begin
    for i := frames[f].count - 1 downto 0 do
      if frames[f].syms[i] = sym then
        Exit(frames[f].vals[i]);
    f := frames[f].parent;
  end;
  raise ELispError.Create('незв''язаний символ: ' + SymbolName(sym));
end;

function ListOf(const items: array of LongInt): LongInt;
var
  i: LongInt;
begin
  Result := NilCell;
  for i := High(items) downto Low(items) do
    Result := Cons(items[i], Result);
end;

function BoolCell(b: Boolean): LongInt;
begin
  if b then
    Result := SymT
  else
    Result := NilCell;
end;

function CellTag(x: LongInt): TTag;
begin
  if (x < 0) or (x >= cellUsed) then
    raise ELispError.Create('неприпустимий індекс клітинки');
  Result := cells[x].tag;
end;

function IsNil(x: LongInt): Boolean;
begin
  Result := (x = NilCell) or (cells[x].tag = tgNil);
end;

function IsInt(x: LongInt): Boolean;
begin
  Result := cells[x].tag = tgInt;
end;

function IsSymbol(x: LongInt): Boolean;
begin
  Result := cells[x].tag = tgSymbol;
end;

function IsCons(x: LongInt): Boolean;
begin
  Result := cells[x].tag = tgCons;
end;

function IntVal(x: LongInt): LongInt;
begin
  if cells[x].tag <> tgInt then
    raise ELispError.Create('очікувалося ціле');
  Result := cells[x].ival;
end;

{ ---- оцінювання ---- }

function Eval(x, env: LongInt): LongInt;
var
  head, rest, clause, cond_, body, sym, val, f, i, n: LongInt;
  t: TTag;
begin
  t := cells[x].tag;

  if t = tgSymbol then
    Exit(Lookup(cells[x].ival, env));
  if t <> tgCons then
    Exit(x);            { ціле, nil, примітив, замикання — самі собі значення }

  head := cells[x].carIdx;
  rest := cells[x].cdrIdx;

  if cells[head].tag = tgSymbol then
  begin
    sym := cells[head].ival;

    if sym = SymQuote then
      Exit(Car(rest));

    if sym = SymDefine then
    begin
      val := Eval(Car(Cdr(rest)), env);
      Bind(env, cells[Car(rest)].ival, val);
      Exit(val);
    end;

    if sym = SymSet then
    begin
      f := env;
      while f >= 0 do
      begin
        for i := frames[f].count - 1 downto 0 do
          if frames[f].syms[i] = cells[Car(rest)].ival then
          begin
            val := Eval(Car(Cdr(rest)), env);
            frames[f].vals[i] := val;
            Exit(val);
          end;
        f := frames[f].parent;
      end;
      raise ELispError.Create('set! незв''язаного символу');
    end;

    if sym = SymLambda then
      Exit(MakeClosure(Car(rest), Cdr(rest), env));

    if sym = SymCond then
    begin
      clause := rest;
      while not IsNil(clause) do
      begin
        cond_ := Car(clause);
        if not IsNil(Eval(Car(cond_), env)) then
        begin
          body := Cdr(cond_);
          val := NilCell;
          while not IsNil(body) do
          begin
            val := Eval(Car(body), env);
            body := Cdr(body);
          end;
          Exit(val);
        end;
        clause := Cdr(clause);
      end;
      Exit(NilCell);
    end;
  end;

  { звичайний виклик: оцінити голову й аргументи }
  f := Eval(head, env);
  n := 0;
  body := NilCell;
  clause := rest;
  while not IsNil(clause) do
  begin
    body := Cons(Eval(Car(clause), env), body);
    clause := Cdr(clause);
    Inc(n);
  end;
  { body зібрано у зворотному порядку — розвертаємо }
  val := NilCell;
  while not IsNil(body) do
  begin
    val := Cons(Car(body), val);
    body := Cdr(body);
  end;
  Result := Apply(f, val, env);
end;

function Apply(fn, args, env: LongInt): LongInt;
var
  id, p, a, newEnv, body, val, frame, cur: LongInt;
begin
  if cells[fn].tag = tgPrim then
  begin
    id := cells[fn].ival;
    case id of
      PR_CONS: Exit(Cons(Car(args), Car(Cdr(args))));
      PR_CAR:  Exit(Car(Car(args)));
      PR_CDR:  Exit(Cdr(Car(args)));
      PR_EQ:   Exit(BoolCell(Car(args) = Car(Cdr(args))));
      PR_ATOM: Exit(BoolCell(not IsCons(Car(args))));
      PR_NULL: Exit(BoolCell(IsNil(Car(args))));
      PR_ADD:  Exit(MakeInt(IntVal(Car(args)) + IntVal(Car(Cdr(args)))));
      PR_SUB:  Exit(MakeInt(IntVal(Car(args)) - IntVal(Car(Cdr(args)))));
      PR_MUL:  Exit(MakeInt(IntVal(Car(args)) * IntVal(Car(Cdr(args)))));
      PR_LT:   Exit(BoolCell(IntVal(Car(args)) < IntVal(Car(Cdr(args)))));
      PR_NUMEQ: Exit(BoolCell(IntVal(Car(args)) = IntVal(Car(Cdr(args)))));
    end;
    raise ELispError.Create('невідомий примітив');
  end;

  if cells[fn].tag = tgClosure then
  begin
    id := cells[fn].ival;
    frame := NewFrame(closures[id].env);
    p := closures[id].params;
    a := args;
    while not IsNil(p) do
    begin
      if IsNil(a) then
        raise ELispError.Create('замало аргументів');
      Bind(frame, cells[Car(p)].ival, Car(a));
      p := Cdr(p);
      a := Cdr(a);
    end;
    body := closures[id].body;
    val := NilCell;
    cur := body;
    while not IsNil(cur) do
    begin
      val := Eval(Car(cur), frame);
      cur := Cdr(cur);
    end;
    Exit(val);
  end;

  raise ELispError.Create('виклик не-функції');
end;

end.
