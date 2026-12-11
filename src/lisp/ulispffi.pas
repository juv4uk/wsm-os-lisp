unit ULispFfi;
{ Міст між Лісп-машиною і графічним шаром.

  Усі 27 функцій — це тонка обгортка над уже наявними модулями
  Region, Surface, ViewTree і Desktop. Жодної нової графічної логіки
  тут немає: міст лише перекладає S-вирази у виклики.

  Головне правило: через межу FFI не проходить жоден сирий покажчик.
  Назовні віддаються ЦІЛІ індекси — id вікна, id регіону, id буфера.
  Таблиці регіонів і буферів живуть усередині моста; Lisp бачить лише
  числа й ніколи не може зіпсувати чужу пам'ять.

  Залежності: UHeap -> ULispCore -> ULispFfi. Графічні модулі від
  Ліспа не залежать. Циклів немає. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, UHeap, Region, Surface, ViewTree, Desktop, ULispCore;

const
  FFI_COUNT = 27;
  MAX_RGN = 256;
  MAX_BUF = 16;

  { Ідентифікатори функцій. Порядок фіксований: він же індекс у таблиці
    експорту для SENS. }
  ffWCreate        = 0;
  ffWDestroy       = 1;
  ffWMove          = 2;
  ffWResize        = 3;
  ffWShow          = 4;
  ffWHide          = 5;
  ffWFocus         = 6;
  ffWRaise         = 7;
  ffWList          = 8;
  ffWVisibleArea   = 9;
  ffWVisibleRegion = 10;
  ffMenuSet        = 11;
  ffMenuOwner      = 12;
  ffCmdDispatch    = 13;
  ffRgnRect        = 14;
  ffRgnUnion       = 15;
  ffRgnDiff        = 16;
  ffRgnIntersect   = 17;
  ffRgnXor         = 18;
  ffRgnArea        = 19;
  ffRgnContains    = 20;
  ffBufCreate      = 21;
  ffBufFree        = 22;
  ffBufSet         = 23;
  ffBufFillRect    = 24;
  ffBufFillRegion  = 25;
  ffBufPixel       = 26;

type
  TBuf = record
    Data: array of Byte;
    Surf: TSurface;
    Used: Boolean;
  end;

  TFFI = record
    Desk: TDesktop;
    Regions: array[0..MAX_RGN - 1] of TWsmRegion;
    RgnUsed: array[0..MAX_RGN - 1] of Boolean;
    Buffers: array[0..MAX_BUF - 1] of TBuf;
  end;

  PFFI = ^TFFI;

  { Запис таблиці експорту для байткоду SENS. }
  TFFIEntry = record
    Name: PChar;
    Arity: Integer;
    Id: Integer;
  end;

var
  { Таблиця експорту. SENS шукає функцію за іменем і отримує Id,
    з яким далі працює Лісп-машина. }
  FFITable: array[0..FFI_COUNT - 1] of TFFIEntry;

{ Створює міст і підключає його до машини. Повертає False, якщо не
  вдалося виділити стан. }
function FFIInit(var M: TMachine; ScreenW, ScreenH, BarHeight: Integer): Boolean;

{ Звільняє стан моста й відчіпляє хук. }
procedure FFIDone(var M: TMachine);

{ Виклик за ідентифікатором. Використовується і хуком Ліспа,
  і безпосередньо з SENS. }
function FFICall(var M: TMachine; FnId: Integer; const Args: TValue): TValue;

{ Індекс функції за іменем, або -1. }
function FFIFind(const Name: string): Integer;

{ Самоперевірка моста. Порожній рядок означає успіх. }
function FFISelfTest: string;

implementation

var
  GState: PFFI = nil;

function FFICall(var M: TMachine; FnId: Integer; const Args: TValue): TValue;
var
  S: PFFI;
  A, P: TValue;
  Idx, X, Y, W, H, C: Integer;
  Color: LongWord;
  RgnId, A1, A2: Integer;
  Acc: TWsmRegion;
  Res: TValue;
  Head, Tail: TValue;
  Area: Int64;
begin
  Result := MakeNil;
  S := GState;
  if S = nil then
    Exit;

  case FnId of
    ffWCreate:
      begin
        X := 0; Y := 0; W := 10; H := 10;
        P := Args;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then X := A.Payload; P := CdrOf(M, P); end;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then Y := A.Payload; P := CdrOf(M, P); end;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then W := A.Payload; P := CdrOf(M, P); end;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then H := A.Payload; end;
        Idx := AddView(S^.Desk.Tree, S^.Desk.Tree.Root, X, Y, W, H, True);
        if Idx < 0 then
          Exit(MakeNil);
        Result := MakeInt(Idx);
      end;

    ffWDestroy:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        Idx := A.Payload;
        if (Idx <= S^.Desk.Tree.Root) or (Idx >= S^.Desk.Tree.Count) then Exit;
        S^.Desk.Tree.Nodes[Idx].Visible := False;
        S^.Desk.Tree.Nodes[Idx].IsWindow := False;
        MarkDirtyAll(S^.Desk);
        Result := MakeInt(1);
      end;

    ffWMove:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; X := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Y := A.Payload;
        if (Idx <= S^.Desk.Tree.Root) or (Idx >= S^.Desk.Tree.Count) then Exit;
        MarkDirtyView(S^.Desk, Idx);
        S^.Desk.Tree.Nodes[Idx].Bounds.X := X;
        S^.Desk.Tree.Nodes[Idx].Bounds.Y := Y;
        MarkDirtyView(S^.Desk, Idx);
        Result := MakeInt(1);
      end;

    ffWResize:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; W := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; H := A.Payload;
        if (Idx <= S^.Desk.Tree.Root) or (Idx >= S^.Desk.Tree.Count) then Exit;
        MarkDirtyView(S^.Desk, Idx);
        S^.Desk.Tree.Nodes[Idx].Bounds.W := W;
        S^.Desk.Tree.Nodes[Idx].Bounds.H := H;
        MarkDirtyView(S^.Desk, Idx);
        Result := MakeInt(1);
      end;

    ffWShow, ffWHide:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        Idx := A.Payload;
        if (Idx <= S^.Desk.Tree.Root) or (Idx >= S^.Desk.Tree.Count) then Exit;
        S^.Desk.Tree.Nodes[Idx].Visible := (FnId = ffWShow);
        MarkDirtyAll(S^.Desk);
        Result := MakeInt(1);
      end;

    ffWFocus:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        if FocusView(S^.Desk, A.Payload) then
          Result := MakeInt(1)
        else
          Result := MakeInt(0);
      end;

    ffWRaise:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        BringToFront(S^.Desk.Tree, A.Payload);
        MarkDirtyAll(S^.Desk);
        Result := MakeInt(1);
      end;

    ffWList:
      begin
        Res := MakeNil;
        for Idx := S^.Desk.Tree.Count - 1 downto 1 do
          if S^.Desk.Tree.Nodes[Idx].IsWindow then
            Res := ConsNew(M, MakeInt(Idx), Res);
        Result := Res;
      end;

    ffWVisibleArea:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        Area := RegionArea(VisibleRegion(S^.Desk.Tree, A.Payload));
        Result := MakeInt(Area);
      end;

    ffWVisibleRegion:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        for Idx := 0 to MAX_RGN - 1 do
          if not S^.RgnUsed[Idx] then
          begin
            S^.RgnUsed[Idx] := True;
            S^.Regions[Idx] := VisibleRegion(S^.Desk.Tree, A.Payload);
            Exit(MakeInt(Idx));
          end;
        Result := MakeNil;
      end;

    ffMenuSet:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit;
        if (Idx < 0) or (Idx >= MAX_VIEWS) then Exit;
        S^.Desk.MenuOf[Idx] := A.Payload;
        Result := MakeInt(1);
      end;

    ffMenuOwner:
      Result := MakeInt(S^.Desk.MenuOwner);

    ffCmdDispatch:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        Result := MakeInt(Dispatch(S^.Desk, MakeCommandEvent(A.Payload)));
      end;

    ffRgnRect, ffRgnUnion, ffRgnDiff, ffRgnIntersect, ffRgnXor:
      begin
        if FnId = ffRgnRect then
        begin
          X := 0; Y := 0; W := 0; H := 0;
          P := Args;
          if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then X := A.Payload; P := CdrOf(M, P); end;
          if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then Y := A.Payload; P := CdrOf(M, P); end;
          if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then W := A.Payload; P := CdrOf(M, P); end;
          if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then H := A.Payload; end;
          Acc := RectRegion(X, Y, W, H);
        end
        else
        begin
          P := Args;
          A := CarOf(M, P); if not IsInt(A) then Exit; A1 := A.Payload; P := CdrOf(M, P);
          A := CarOf(M, P); if not IsInt(A) then Exit; A2 := A.Payload;
          if (A1 < 0) or (A1 >= MAX_RGN) or not S^.RgnUsed[A1] then Exit;
          if (A2 < 0) or (A2 >= MAX_RGN) or not S^.RgnUsed[A2] then Exit;
          case FnId of
            ffRgnUnion:     Acc := Combine(S^.Regions[A1], S^.Regions[A2], roUnion);
            ffRgnDiff:      Acc := Combine(S^.Regions[A1], S^.Regions[A2], roDiff);
            ffRgnIntersect: Acc := Combine(S^.Regions[A1], S^.Regions[A2], roIntersect);
          else
            Acc := Combine(S^.Regions[A1], S^.Regions[A2], roXor);
          end;
        end;
        for Idx := 0 to MAX_RGN - 1 do
          if not S^.RgnUsed[Idx] then
          begin
            S^.RgnUsed[Idx] := True;
            S^.Regions[Idx] := Acc;
            Exit(MakeInt(Idx));
          end;
        Result := MakeNil;
      end;

    ffRgnArea:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        RgnId := A.Payload;
        if (RgnId < 0) or (RgnId >= MAX_RGN) or not S^.RgnUsed[RgnId] then Exit;
        Result := MakeInt(RegionArea(S^.Regions[RgnId]));
      end;

    ffRgnContains:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; RgnId := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; X := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Y := A.Payload;
        if (RgnId < 0) or (RgnId >= MAX_RGN) or not S^.RgnUsed[RgnId] then Exit;
        if ContainsPoint(S^.Regions[RgnId], X, Y) then
          Result := MakeSym(Intern(M, 't'))
        else
          Result := MakeNil;
      end;

    ffBufCreate:
      begin
        W := 0; H := 0;
        P := Args;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then W := A.Payload; P := CdrOf(M, P); end;
        if IsCons(P) then begin A := CarOf(M, P); if IsInt(A) then H := A.Payload; end;
        if (W <= 0) or (H <= 0) then Exit;
        for Idx := 0 to MAX_BUF - 1 do
          if not S^.Buffers[Idx].Used then
          begin
            S^.Buffers[Idx].Used := True;
            SetLength(S^.Buffers[Idx].Data, W * H * 3);
            FillChar(S^.Buffers[Idx].Data[0], W * H * 3, 0);
            S^.Buffers[Idx].Surf := InitSurface(@S^.Buffers[Idx].Data[0], W, H, W * 3, 3);
            Exit(MakeInt(Idx));
          end;
        Result := MakeNil;
      end;

    ffBufFree:
      begin
        A := CarOf(M, Args);
        if not IsInt(A) then Exit;
        Idx := A.Payload;
        if (Idx < 0) or (Idx >= MAX_BUF) or not S^.Buffers[Idx].Used then Exit;
        S^.Buffers[Idx].Used := False;
        SetLength(S^.Buffers[Idx].Data, 0);
        S^.Buffers[Idx].Surf := InitSurface(nil, 0, 0, 0, 3);
        Result := MakeInt(1);
      end;

    ffBufSet:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; X := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Y := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Color := LongWord(A.Payload);
        if (Idx < 0) or (Idx >= MAX_BUF) or not S^.Buffers[Idx].Used then Exit;
        PutPixel(S^.Buffers[Idx].Surf, X, Y, Color);
        Result := MakeInt(1);
      end;

    ffBufFillRect:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; X := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Y := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; W := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; H := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Color := LongWord(A.Payload);
        if (Idx < 0) or (Idx >= MAX_BUF) or not S^.Buffers[Idx].Used then Exit;
        FillRectClipped(S^.Buffers[Idx].Surf, RectRegion(0, 0, S^.Buffers[Idx].Surf.Width,
          S^.Buffers[Idx].Surf.Height), X, Y, W, H, Color);
        Result := MakeInt(1);
      end;

    ffBufFillRegion:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; RgnId := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Color := LongWord(A.Payload);
        if (Idx < 0) or (Idx >= MAX_BUF) or not S^.Buffers[Idx].Used then Exit;
        if (RgnId < 0) or (RgnId >= MAX_RGN) or not S^.RgnUsed[RgnId] then Exit;
        FillRegion(S^.Buffers[Idx].Surf, S^.Regions[RgnId], Color);
        Result := MakeInt(1);
      end;

    ffBufPixel:
      begin
        P := Args;
        A := CarOf(M, P); if not IsInt(A) then Exit; Idx := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; X := A.Payload; P := CdrOf(M, P);
        A := CarOf(M, P); if not IsInt(A) then Exit; Y := A.Payload;
        if (Idx < 0) or (Idx >= MAX_BUF) or not S^.Buffers[Idx].Used then Exit;
        Result := MakeInt(GetPixel(S^.Buffers[Idx].Surf, X, Y));
      end;
  end;
end;

function FFIHook(var M: TMachine; FnId: Integer; const Args: TValue): TValue;
begin
  Result := FFICall(M, FnId, Args);
end;

procedure BuildTable;
begin
  FFITable[0].Name := 'w-create';        FFITable[0].Arity := 4; FFITable[0].Id := ffWCreate;
  FFITable[1].Name := 'w-destroy';       FFITable[1].Arity := 1; FFITable[1].Id := ffWDestroy;
  FFITable[2].Name := 'w-move';          FFITable[2].Arity := 3; FFITable[2].Id := ffWMove;
  FFITable[3].Name := 'w-resize';        FFITable[3].Arity := 3; FFITable[3].Id := ffWResize;
  FFITable[4].Name := 'w-show';          FFITable[4].Arity := 1; FFITable[4].Id := ffWShow;
  FFITable[5].Name := 'w-hide';          FFITable[5].Arity := 1; FFITable[5].Id := ffWHide;
  FFITable[6].Name := 'w-focus';         FFITable[6].Arity := 1; FFITable[6].Id := ffWFocus;
  FFITable[7].Name := 'w-raise';         FFITable[7].Arity := 1; FFITable[7].Id := ffWRaise;
  FFITable[8].Name := 'w-list';          FFITable[8].Arity := 0; FFITable[8].Id := ffWList;
  FFITable[9].Name := 'w-visible-area';  FFITable[9].Arity := 1; FFITable[9].Id := ffWVisibleArea;
  FFITable[10].Name := 'w-visible-region'; FFITable[10].Arity := 1; FFITable[10].Id := ffWVisibleRegion;
  FFITable[11].Name := 'menu-set';       FFITable[11].Arity := 2; FFITable[11].Id := ffMenuSet;
  FFITable[12].Name := 'menu-owner';     FFITable[12].Arity := 0; FFITable[12].Id := ffMenuOwner;
  FFITable[13].Name := 'cmd-dispatch';   FFITable[13].Arity := 1; FFITable[13].Id := ffCmdDispatch;
  FFITable[14].Name := 'rgn-rect';       FFITable[14].Arity := 4; FFITable[14].Id := ffRgnRect;
  FFITable[15].Name := 'rgn-union';      FFITable[15].Arity := 2; FFITable[15].Id := ffRgnUnion;
  FFITable[16].Name := 'rgn-diff';       FFITable[16].Arity := 2; FFITable[16].Id := ffRgnDiff;
  FFITable[17].Name := 'rgn-intersect';  FFITable[17].Arity := 2; FFITable[17].Id := ffRgnIntersect;
  FFITable[18].Name := 'rgn-xor';        FFITable[18].Arity := 2; FFITable[18].Id := ffRgnXor;
  FFITable[19].Name := 'rgn-area';       FFITable[19].Arity := 1; FFITable[19].Id := ffRgnArea;
  FFITable[20].Name := 'rgn-contains';   FFITable[20].Arity := 3; FFITable[20].Id := ffRgnContains;
  FFITable[21].Name := 'buf-create';     FFITable[21].Arity := 2; FFITable[21].Id := ffBufCreate;
  FFITable[22].Name := 'buf-free';       FFITable[22].Arity := 1; FFITable[22].Id := ffBufFree;
  FFITable[23].Name := 'buf-set';        FFITable[23].Arity := 4; FFITable[23].Id := ffBufSet;
  FFITable[24].Name := 'buf-fill-rect';  FFITable[24].Arity := 6; FFITable[24].Id := ffBufFillRect;
  FFITable[25].Name := 'buf-fill-region'; FFITable[25].Arity := 3; FFITable[25].Id := ffBufFillRegion;
  FFITable[26].Name := 'buf-pixel';      FFITable[26].Arity := 3; FFITable[26].Id := ffBufPixel;
end;

function FFIFind(const Name: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FFI_COUNT - 1 do
    if string(FFITable[I].Name) = Name then
      Exit(FFITable[I].Id);
end;

function FFIInit(var M: TMachine; ScreenW, ScreenH, BarHeight: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  BuildTable;
  New(GState);
  if GState = nil then
    Exit;
  GState^.Desk := InitDesktop(ScreenW, ScreenH, BarHeight);
  for I := 0 to MAX_RGN - 1 do
  begin
    GState^.RgnUsed[I] := False;
    GState^.Regions[I] := EmptyRegion;
  end;
  for I := 0 to MAX_BUF - 1 do
  begin
    GState^.Buffers[I].Used := False;
    SetLength(GState^.Buffers[I].Data, 0);
    GState^.Buffers[I].Surf := InitSurface(nil, 0, 0, 0, 3);
  end;
  { Реєструємо всі 27 функцій як глобальні зв'язування Ліспа. }
  for I := 0 to FFI_COUNT - 1 do
    M.Global := Bind(M, MakeSym(Intern(M, string(FFITable[I].Name))),
                     MakeFfi(FFITable[I].Id), M.Global);
  GFiHook := @FFIHook;
  Result := True;
end;

procedure FFIDone(var M: TMachine);
begin
  GFiHook := nil;
  if GState <> nil then
  begin
    Dispose(GState);
    GState := nil;
  end;
end;

function FFISelfTest: string;
var
  M: PMachine;
  Ok: Boolean;
  S: string;
  I: Integer;

  procedure Check(const Name, Got, Want: string);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано «' + Got + '», очікувалось «' + Want + '»';
  end;

  { Де конкретне значення не документоване, але важливо, що результат є. }
  procedure CheckNotNil(const Name, Got: string);
  begin
    if Result <> '' then
      Exit;
    if Got = 'nil' then
      Result := Name + ': отримано nil, очікувалось значення'
  end;

begin
  Result := '';

  { Таблицю треба побудувати ДО перевірки. BuildTable викликається з
    FFIInit, а перевірка йде раніше — без цього рядка таблиця порожня і
    перший же рядок (Id=0 проти індексу 1) валить тест. }
  BuildTable;

  { Таблиця експорту: 27 записів, імена унікальні, Id збігається з індексом. }
  if FFI_COUNT <> 27 then
    Exit('у таблиці не 27 функцій');
  for I := 0 to FFI_COUNT - 1 do
    if FFITable[I].Id <> I then
      Exit('Id не збігається з індексом у рядку ' + IntToStr(I));

  New(M);
  if M = nil then
    Exit('не вдалося виділити машину');
  MachineInit(M^);
  InstallGlobals(M^);
  if not FFIInit(M^, 80, 40, 1) then
  begin
    Dispose(M);
    Exit('FFIInit не вдався');
  end;

  { Вікна }
  S := EvalString(M^, '(define w1 (w-create 0 0 30 20))', Ok);
  Check('створення вікна', S, 'w1');
  S := EvalString(M^, '(define w2 (w-create 20 10 30 20))', Ok);
  S := EvalString(M^, '(w-visible-area w1)', Ok);   Check('видима площа w1', S, '500');
  S := EvalString(M^, '(w-visible-area w2)', Ok);   Check('видима площа w2', S, '600');
  S := EvalString(M^, '(w-focus w1)', Ok);          Check('фокус', S, '1');
  S := EvalString(M^, '(menu-owner)', Ok);          Check('меню перейшло', S, '1');

  { Регіони }
  S := EvalString(M^, '(define r1 (rgn-rect 0 0 10 10))', Ok);
  Check('створення регіону', S, 'r1');
  S := EvalString(M^, '(rgn-area r1)', Ok);         Check('площа регіону', S, '100');
  S := EvalString(M^, '(rgn-contains r1 5 5)', Ok); Check('точка в регіоні', S, 't');
  S := EvalString(M^, '(rgn-contains r1 50 5)', Ok); Check('точка поза', S, 'nil');
  S := EvalString(M^, '(define r2 (rgn-rect 5 5 10 10))', Ok);
  S := EvalString(M^, '(rgn-area (rgn-intersect r1 r2))', Ok); Check('перетин', S, '25');
  S := EvalString(M^, '(rgn-area (rgn-union r1 r2))', Ok);     Check('об''єднання', S, '175');
  S := EvalString(M^, '(rgn-area (rgn-diff r1 r2))', Ok);      Check('різниця', S, '75');

  { Буфери }
  S := EvalString(M^, '(define b (buf-create 8 8))', Ok);
  Check('створення буфера', S, 'b');
  S := EvalString(M^, '(buf-set b 1 1 255)', Ok);   Check('запис пікселя', S, '1');
  S := EvalString(M^, '(buf-pixel b 1 1)', Ok);     Check('читання пікселя', S, '255');
  S := EvalString(M^, '(buf-fill-rect b 0 0 8 8 16711680)', Ok);
  S := EvalString(M^, '(buf-pixel b 7 7)', Ok);     Check('заливка прямокутника', S, '16711680');
  S := EvalString(M^, '(buf-free b)', Ok);          Check('звільнення буфера', S, '1');

  { Вікна: переміщення, розмір, показ, сховання, підняття, перелік, знищення.
    Де повернене значення задане кодом — звіряємо його; де важливіший стан —
    звіряємо видиму площу ДО і ПІСЛЯ. }
  S := EvalString(M^, '(w-move w1 5 5)', Ok);       Check('переміщення вікна', S, '1');
  { w1 піднято вище викликом w-focus раніше, тому переміщення не міняє його
    видиму площу: 30×20 = 600, і ніщо його не закриває. }
  S := EvalString(M^, '(w-visible-area w1)', Ok);   Check('площа після переміщення', S, '600');
  S := EvalString(M^, '(w-resize w1 10 10)', Ok);   Check('зміна розміру', S, '1');
  S := EvalString(M^, '(w-visible-area w1)', Ok);   Check('площа після зміни розміру', S, '100');
  S := EvalString(M^, '(w-raise w1)', Ok);          Check('підняття вікна', S, '1');
  S := EvalString(M^, '(w-hide w2)', Ok);
  S := EvalString(M^, '(w-visible-area w2)', Ok);   Check('сховане вікно не видно', S, '0');
  S := EvalString(M^, '(w-show w2)', Ok);
  S := EvalString(M^, '(w-visible-area w2)', Ok);   Check('показане вікно видно', S, '600');
  S := EvalString(M^, '(w-list)', Ok);              CheckNotNil('перелік вікон', S);
  S := EvalString(M^, '(w-visible-region w1)', Ok); CheckNotNil('видимий регіон', S);
  S := EvalString(M^, '(w-destroy w2)', Ok);        Check('знищення вікна', S, '1');

  { Меню й команди }
  S := EvalString(M^, '(menu-set w1 7)', Ok);       Check('виставлення меню', S, '1');
  S := EvalString(M^, '(cmd-dispatch 42)', Ok);     CheckNotNil('надсилання команди', S);

  { Симетрична різниця: (100 + 100) − 2·25 = 150 }
  S := EvalString(M^, '(rgn-area (rgn-xor r1 r2))', Ok);
  Check('симетрична різниця', S, '150');

  { Заливка регіону в буфер }
  S := EvalString(M^, '(define b2 (buf-create 16 16))', Ok);
  S := EvalString(M^, '(buf-fill-region b2 r1 255)', Ok);
  Check('заливка регіону', S, '1');
  S := EvalString(M^, '(buf-pixel b2 3 3)', Ok);    Check('регіон залив піксель', S, '255');
  S := EvalString(M^, '(buf-pixel b2 12 12)', Ok);  Check('поза регіоном не залито', S, '0');
  S := EvalString(M^, '(buf-free b2)', Ok);

  { Помилки не валять машину: некоректні id просто дають nil. }
  S := EvalString(M^, '(rgn-area 999)', Ok);        Check('чужий id регіону', S, 'nil');
  S := EvalString(M^, '(buf-pixel 99 0 0)', Ok);    Check('чужий id буфера', S, 'nil');
  S := EvalString(M^, '(+ 1 2)', Ok);               Check('ядро живеться', S, '3');

  FFIDone(M^);
  Dispose(M);
end;

end.
