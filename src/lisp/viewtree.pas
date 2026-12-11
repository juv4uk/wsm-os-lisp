unit ViewTree;
{ Дерево вікон і обчислення видимої області.

  Вузли лежать у плоскому масиві, зв'язки — індексами, а не вказівниками.
  Це свідоме рішення для bare-metal: немає динамічного виділення на кожне
  вікно, немає висячих вказівників, уся структура — один блок пам'яті, який
  можна скопіювати або зберегти на диск як є.

  Порядок дітей у списку — це z-порядок: остання дитина малюється поверх
  попередніх і першою отримує клік.

  Реалізація незалежна: жодного рядка з оригінальних джерел Apple. }
{$mode objfpc}{$H+}

interface

uses, SysUtils;
  Region;

const
  MAX_VIEWS = 64;
  NO_VIEW = -1;

type
  TViewNode = record
    Bounds: TWsmRect;      { у координатах батька }
    Parent: Integer;
    FirstChild: Integer;   { найнижча дитина }
    LastChild: Integer;    { найвища дитина }
    NextSibling: Integer;
    PrevSibling: Integer;
    Visible: Boolean;
    IsWindow: Boolean;     { вікна беруть участь у відсіканні одне одного }
  end;

  TViewTree = record
    Nodes: array[0..MAX_VIEWS - 1] of TViewNode;
    Count: Integer;
    Root: Integer;
  end;

{ Порожнє дерево з коренем, що займає весь екран. }
function InitTree(ScreenW, ScreenH: Integer): TViewTree;

{ Додає вузол. Повертає індекс або NO_VIEW, якщо місця немає. }
function AddView(var T: TViewTree; AParent, X, Y, W, H: Integer;
  AIsWindow: Boolean): Integer;

{ Піднімає вузол на верх z-порядку серед його братів. }
procedure BringToFront(var T: TViewTree; Idx: Integer);

{ Абсолютний прямокутник вузла в координатах екрана. }
function AbsoluteRect(const T: TViewTree; Idx: Integer): TWsmRect;

{ Найглибший видимий вузол під точкою екрана, або NO_VIEW.
  Обхід — від верхніх дітей до нижніх. }
function HitTest(const T: TViewTree; ScreenX, ScreenY: Integer): Integer;

{ Видима частина вузла: його прямокутник мінус усі вікна, що лежать вище
  і не є його нащадками. Саме це і є CalcVisRgn. }
function VisibleRegion(const T: TViewTree; Idx: Integer): TWsmRegion;

{ Самоперевірка. Порожній рядок означає успіх. }
function SelfTest: string;

implementation

function InitTree(ScreenW, ScreenH: Integer): TViewTree;
var
  I: Integer;
begin
  Result.Count := 0;
  for I := 0 to MAX_VIEWS - 1 do
  begin
    Result.Nodes[I].Parent := NO_VIEW;
    Result.Nodes[I].FirstChild := NO_VIEW;
    Result.Nodes[I].LastChild := NO_VIEW;
    Result.Nodes[I].NextSibling := NO_VIEW;
    Result.Nodes[I].PrevSibling := NO_VIEW;
    Result.Nodes[I].Visible := False;
    Result.Nodes[I].IsWindow := False;
  end;
  Result.Root := 0;
  Result.Nodes[0].Bounds.X := 0;
  Result.Nodes[0].Bounds.Y := 0;
  Result.Nodes[0].Bounds.W := ScreenW;
  Result.Nodes[0].Bounds.H := ScreenH;
  Result.Nodes[0].Visible := True;
  Result.Nodes[0].IsWindow := False;
  Result.Count := 1;
end;

function AddView(var T: TViewTree; AParent, X, Y, W, H: Integer;
  AIsWindow: Boolean): Integer;
var
  Idx: Integer;
begin
  if (T.Count >= MAX_VIEWS) or (AParent < 0) or (AParent >= T.Count) then
    Exit(NO_VIEW);
  Idx := T.Count;
  T.Nodes[Idx].Bounds.X := X;
  T.Nodes[Idx].Bounds.Y := Y;
  T.Nodes[Idx].Bounds.W := W;
  T.Nodes[Idx].Bounds.H := H;
  T.Nodes[Idx].Parent := AParent;
  T.Nodes[Idx].FirstChild := NO_VIEW;
  T.Nodes[Idx].LastChild := NO_VIEW;
  T.Nodes[Idx].NextSibling := NO_VIEW;
  T.Nodes[Idx].PrevSibling := T.Nodes[AParent].LastChild;
  T.Nodes[Idx].Visible := True;
  T.Nodes[Idx].IsWindow := AIsWindow;
  if T.Nodes[AParent].LastChild <> NO_VIEW then
    T.Nodes[T.Nodes[AParent].LastChild].NextSibling := Idx
  else
    T.Nodes[AParent].FirstChild := Idx;
  T.Nodes[AParent].LastChild := Idx;
  Inc(T.Count);
  Result := Idx;
end;

procedure UnlinkFromParent(var T: TViewTree; Idx: Integer);
var
  P: Integer;
begin
  P := T.Nodes[Idx].Parent;
  if P = NO_VIEW then
    Exit;
  if T.Nodes[Idx].PrevSibling <> NO_VIEW then
    T.Nodes[T.Nodes[Idx].PrevSibling].NextSibling := T.Nodes[Idx].NextSibling
  else
    T.Nodes[P].FirstChild := T.Nodes[Idx].NextSibling;
  if T.Nodes[Idx].NextSibling <> NO_VIEW then
    T.Nodes[T.Nodes[Idx].NextSibling].PrevSibling := T.Nodes[Idx].PrevSibling
  else
    T.Nodes[P].LastChild := T.Nodes[Idx].PrevSibling;
  T.Nodes[Idx].PrevSibling := NO_VIEW;
  T.Nodes[Idx].NextSibling := NO_VIEW;
end;

procedure BringToFront(var T: TViewTree; Idx: Integer);
var
  P: Integer;
begin
  if (Idx <= T.Root) or (Idx >= T.Count) then
    Exit;
  P := T.Nodes[Idx].Parent;
  if P = NO_VIEW then
    Exit;
  if T.Nodes[P].LastChild = Idx then
    Exit; { уже зверху }
  UnlinkFromParent(T, Idx);
  T.Nodes[Idx].PrevSibling := T.Nodes[P].LastChild;
  T.Nodes[Idx].NextSibling := NO_VIEW;
  if T.Nodes[P].LastChild <> NO_VIEW then
    T.Nodes[T.Nodes[P].LastChild].NextSibling := Idx
  else
    T.Nodes[P].FirstChild := Idx;
  T.Nodes[P].LastChild := Idx;
end;

function AbsoluteRect(const T: TViewTree; Idx: Integer): TWsmRect;
var
  Cur: Integer;
begin
  Result.X := 0;
  Result.Y := 0;
  Result.W := 0;
  Result.H := 0;
  if (Idx < 0) or (Idx >= T.Count) then
    Exit;
  Result := T.Nodes[Idx].Bounds;
  Cur := T.Nodes[Idx].Parent;
  while Cur <> NO_VIEW do
  begin
    Inc(Result.X, T.Nodes[Cur].Bounds.X);
    Inc(Result.Y, T.Nodes[Cur].Bounds.Y);
    Cur := T.Nodes[Cur].Parent;
  end;
end;

function PointInRect(const R: TWsmRect; X, Y: Integer): Boolean;
begin
  Result := (X >= R.X) and (Y >= R.Y) and
            (X < R.X + R.W) and (Y < R.Y + R.H);
end;

function HitIn(const T: TViewTree; Idx, ScreenX, ScreenY: Integer): Integer;
var
  Child, Hit: Integer;
  Abs: TWsmRect;
begin
  Result := NO_VIEW;
  if (Idx < 0) or (Idx >= T.Count) or not T.Nodes[Idx].Visible then
    Exit;
  Abs := AbsoluteRect(T, Idx);
  if not PointInRect(Abs, ScreenX, ScreenY) then
    Exit;
  { Від верхньої дитини до нижньої: остання в списку — найвища. }
  Child := T.Nodes[Idx].LastChild;
  while Child <> NO_VIEW do
  begin
    Hit := HitIn(T, Child, ScreenX, ScreenY);
    if Hit <> NO_VIEW then
      Exit(Hit);
    Child := T.Nodes[Child].PrevSibling;
  end;
  Result := Idx;
end;

function HitTest(const T: TViewTree; ScreenX, ScreenY: Integer): Integer;
begin
  Result := HitIn(T, T.Root, ScreenX, ScreenY);
end;

{ Чи є A нащадком B (або самим B). }
function IsAncestorOf(const T: TViewTree; A, B: Integer): Boolean;
var
  Cur: Integer;
begin
  Cur := B;
  while Cur <> NO_VIEW do
  begin
    if Cur = A then
      Exit(True);
    Cur := T.Nodes[Cur].Parent;
  end;
  Result := False;
end;

function VisibleRegion(const T: TViewTree; Idx: Integer): TWsmRegion;
var
  Abs: TWsmRect;
  Cur, Other: Integer;
  Above: TWsmRegion;
begin
  Result := EmptyRegion;
  if (Idx < 0) or (Idx >= T.Count) or not T.Nodes[Idx].Visible then
    Exit;
  Abs := AbsoluteRect(T, Idx);
  Result := RectRegion(Abs.X, Abs.Y, Abs.W, Abs.H);
  if IsEmpty(Result) then
    Exit;

  { Віднімаємо всі вікна, які лежать вище в z-порядку і не є нащадками
    цього вузла. Для вікон-братів це рівно ті, що йдуть далі в списку. }
  Cur := Idx;
  while Cur <> NO_VIEW do
  begin
    Other := T.Nodes[Cur].NextSibling;
    while Other <> NO_VIEW do
    begin
      if T.Nodes[Other].IsWindow and T.Nodes[Other].Visible and
         not IsAncestorOf(T, Idx, Other) then
      begin
        Above := RectRegion(AbsoluteRect(T, Other).X, AbsoluteRect(T, Other).Y,
                            AbsoluteRect(T, Other).W, AbsoluteRect(T, Other).H);
        Result := Combine(Result, Above, roDiff);
        if IsEmpty(Result) then
          Exit;
      end;
      Other := T.Nodes[Other].NextSibling;
    end;
    Cur := T.Nodes[Cur].Parent;
  end;
end;

function SelfTest: string;
var
  T: TViewTree;
  W1, W2, W3: Integer;
  R: TWsmRegion;
  Before: Int64;

  procedure Check(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;

begin
  Result := '';
  T := InitTree(80, 40);

  W1 := AddView(T, T.Root, 0, 0, 30, 20, True);
  W2 := AddView(T, T.Root, 20, 10, 30, 20, True);
  Check('кількість вузлів', T.Count, 3);

  { W2 додано пізніше, тож воно зверху. }
  Check('клік у перекритті -> верхнє', HitTest(T, 25, 15), W2);
  Check('клік лише в нижньому', HitTest(T, 5, 5), W1);
  Check('клік поза вікнами -> корінь', HitTest(T, 70, 35), T.Root);

  { Видима частина W1: 30x20 мінус перекриття 10x10 = 500. }
  R := VisibleRegion(T, W1);
  Check('видима частина нижнього', RegionArea(R), 500);

  { Видима частина W2 не перекрита нічим — повна. }
  Check('видима частина верхнього', RegionArea(VisibleRegion(T, W2)), 600);

  { Підняття W1 наверх міняє і z-порядок, і видимі області. }
  BringToFront(T, W1);
  Check('після підняття клік -> W1', HitTest(T, 25, 15), W1);
  Check('після підняття W1 повна', RegionArea(VisibleRegion(T, W1)), 600);
  Check('після підняття W2 обрізана', RegionArea(VisibleRegion(T, W2)), 500);

  { Третє вікно, що повністю накриває W2. }
  W3 := AddView(T, T.Root, 20, 10, 30, 20, True);
  Check('повне накриття', RegionArea(VisibleRegion(T, W2)), 0);
  Check('верхнє недоторкане', RegionArea(VisibleRegion(T, W3)), 600);

  { Вкладеність: дитина вікна не обрізає батька. Порівнюємо до і після,
    бо конкретне число залежить від того, наскільки W1 перекрите W3 —
    писати тут сталу означало б закодувати випадковий збіг. }
  Before := RegionArea(VisibleRegion(T, W1));
  AddView(T, W1, 2, 2, 10, 10, False);
  Check('дитина не обрізає батька', RegionArea(VisibleRegion(T, W1)), Before);
end;

end.
