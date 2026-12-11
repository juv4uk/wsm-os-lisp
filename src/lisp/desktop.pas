unit Desktop;
{ Робочий стіл: фокус, пошкоджені області, рядок меню, перемальовування.

  Головна ідея шару: обробник події не малює. Він лише позначає область
  пошкодженою. Малювання відбувається одним заходом наприкінці проходу,
  і тільки для того, що справді змінилося. Це прибирає миготіння й дає
  змогу об'єднати кілька дрібних змін в одне перемальовування.

  Меню належить не вікну, а робочому столу. Вікно лише вказує, який набір
  пунктів показувати, коли воно у фокусі. Підміна відбувається при зміні
  фокуса.

  Реалізація незалежна: жодного рядка з оригінальних джерел Apple. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Region, Surface, ViewTree;

type
  TEventKind = (ekNone, ekMouseDown, ekMouseUp, ekMouseMove,
                ekKeyDown, ekCommand);

  TEvent = record
    Kind: TEventKind;
    X, Y: Integer;        { координати екрана для миші }
    Key: LongWord;        { код клавіші }
    CmdID: LongWord;      { ідентифікатор команди меню }
  end;

  { Викликається для кожного вікна, яке треба перемалювати.
    Clip — те, що реально видно й пошкоджено. }
  TDrawProc = procedure(Surf: TSurface; ViewIdx: Integer;
    const Clip: TWsmRegion);

  TDesktop = record
    Tree: TViewTree;
    Dirty: TWsmRegion;      { накопичені пошкодження в координатах екрана }
    Focused: Integer;       { вікно у фокусі, NO_VIEW якщо немає }
    MenuOwner: Integer;     { чиє меню зараз показано }
    MenuOf: array[0..MAX_VIEWS - 1] of LongWord;  { набір меню кожного вікна }
    BarHeight: Integer;
    FullRepaint: Boolean;   { перший прохід або зміна розміру екрана }
  end;

{ Подія-команда від меню або від SENS. }
function MakeCommandEvent(CmdID: LongWord): TEvent;

function InitDesktop(ScreenW, ScreenH, ABarHeight: Integer): TDesktop;

{ Позначає прямокутник пошкодженим. }
procedure MarkDirtyRect(var D: TDesktop; X, Y, W, H: Integer);

{ Позначає пошкодженим усе, що видно від вузла. }
procedure MarkDirtyView(var D: TDesktop; Idx: Integer);

{ Позначає весь екран. }
procedure MarkDirtyAll(var D: TDesktop);

{ Чи є що перемальовувати. }
function HasDirty(const D: TDesktop): Boolean;

{ Передає фокус вікну: піднімає його, підмінює меню, позначає пошкодження.
  Повертає True, якщо фокус справді змінився. }
function FocusView(var D: TDesktop; Idx: Integer): Boolean;

{ Обробляє подію. Повертає вузол, якому вона дісталася, або NO_VIEW.
  Нічого не малює — лише змінює стан і позначає пошкодження. }
function Dispatch(var D: TDesktop; const E: TEvent): Integer;

{ Перемальовує все пошкоджене. Для кожного вікна знизу вгору викликає
  Draw із регіоном «видиме ∩ пошкоджене». Наприкінці очищає пошкодження. }
procedure Repaint(var D: TDesktop; var Surf: TSurface; Draw: TDrawProc);

function SelfTest: string;

implementation

{ Не вкладена: FPC не дозволяє передавати вкладену процедуру як значення
  типу TDrawProc — їй потрібен прихований кадр. }
procedure NullDraw(S: TSurface; ViewIdx: Integer; const Clip: TWsmRegion);
begin
end;

function MakeCommandEvent(CmdID: LongWord): TEvent;
begin
  Result.Kind := ekCommand;
  Result.X := 0;
  Result.Y := 0;
  Result.Key := 0;
  Result.CmdID := CmdID;
end;

function InitDesktop(ScreenW, ScreenH, ABarHeight: Integer): TDesktop;
var
  I: Integer;
begin
  Result.Tree := InitTree(ScreenW, ScreenH);
  Result.Dirty := EmptyRegion;
  Result.Focused := NO_VIEW;
  Result.MenuOwner := NO_VIEW;
  Result.BarHeight := ABarHeight;
  Result.FullRepaint := True;
  for I := 0 to MAX_VIEWS - 1 do
    Result.MenuOf[I] := 0;
end;

procedure MarkDirtyRect(var D: TDesktop; X, Y, W, H: Integer);
var
  R: TWsmRegion;
begin
  if (W <= 0) or (H <= 0) then
    Exit;
  R := RectRegion(X, Y, W, H);
  if IsEmpty(D.Dirty) then
    D.Dirty := R
  else
    D.Dirty := Combine(D.Dirty, R, roUnion);
end;

procedure MarkDirtyView(var D: TDesktop; Idx: Integer);
var
  R: TWsmRegion;
begin
  R := VisibleRegion(D.Tree, Idx);
  if IsEmpty(R) then
    Exit;
  if IsEmpty(D.Dirty) then
    D.Dirty := R
  else
    D.Dirty := Combine(D.Dirty, R, roUnion);
end;

procedure MarkDirtyAll(var D: TDesktop);
var
  Abs: TWsmRect;
begin
  Abs := AbsoluteRect(D.Tree, D.Tree.Root);
  MarkDirtyRect(D, Abs.X, Abs.Y, Abs.W, Abs.H);
end;

function HasDirty(const D: TDesktop): Boolean;
begin
  Result := D.FullRepaint or not IsEmpty(D.Dirty);
end;

function FocusView(var D: TDesktop; Idx: Integer): Boolean;
var
  Old: Integer;
begin
  Result := False;
  if (Idx < 0) or (Idx >= D.Tree.Count) then
    Exit;
  Old := D.Focused;
  if Old = Idx then
    Exit;
  { Старе вікно втрачає меню — позначаємо його, бо смуга могла належати
    йому і тепер показує інше. }
  if Old <> NO_VIEW then
    MarkDirtyRect(D, 0, 0, AbsoluteRect(D.Tree, D.Tree.Root).W, D.BarHeight);
  D.Focused := Idx;
  D.MenuOwner := Idx;
  BringToFront(D.Tree, Idx);
  MarkDirtyView(D, Idx);
  { Смуга меню має бути перемальована завжди: вміст змінився. }
  MarkDirtyRect(D, 0, 0, AbsoluteRect(D.Tree, D.Tree.Root).W, D.BarHeight);
  Result := True;
end;

function Dispatch(var D: TDesktop; const E: TEvent): Integer;
var
  Hit: Integer;
begin
  Result := NO_VIEW;
  case E.Kind of
    ekMouseDown:
      begin
        Hit := HitTest(D.Tree, E.X, E.Y);
        if Hit <> NO_VIEW then
        begin
          { Клік по вікну піднімає його й віддає фокус. }
          if D.Tree.Nodes[Hit].IsWindow then
            FocusView(D, Hit);
          Result := Hit;
        end;
      end;
    ekMouseUp, ekMouseMove:
      begin
        Result := HitTest(D.Tree, E.X, E.Y);
      end;
    ekKeyDown:
      begin
        { Клавіатура йде у фокус без геометричного пошуку. }
        Result := D.Focused;
      end;
    ekCommand:
      begin
        { Команда піднімається від фокуса до кореня. }
        Result := D.Focused;
      end;
  end;
end;

procedure Repaint(var D: TDesktop; var Surf: TSurface; Draw: TDrawProc);
var
  Idx: Integer;
  Vis, Part: TWsmRegion;
begin
  if not HasDirty(D) then
    Exit;

  { Малюємо від нижніх вікон до верхніх: кожне наступне перекриває
    попереднє, і саме тому видимий регіон кожного вже враховує верхні. }
  for Idx := 1 to D.Tree.Count - 1 do
  begin
    if not D.Tree.Nodes[Idx].IsWindow then
      Continue;
    if not D.Tree.Nodes[Idx].Visible then
      Continue;
    Vis := VisibleRegion(D.Tree, Idx);
    if IsEmpty(Vis) then
      Continue;
    if D.FullRepaint then
      Part := Vis
    else
    begin
      Part := Combine(Vis, D.Dirty, roIntersect);
      if IsEmpty(Part) then
        Continue;
    end;
    if Draw <> nil then
      Draw(Surf, Idx, Part);
  end;

  { Смуга меню малюється останньою: вона завжди зверху. }
  if D.FullRepaint then
    MarkDirtyRect(D, 0, 0, AbsoluteRect(D.Tree, D.Tree.Root).W, D.BarHeight);

  D.Dirty := EmptyRegion;
  D.FullRepaint := False;
end;

function SelfTest: string;
var
  D: TDesktop;
  W1, W2: Integer;
  Buf: array of Byte;
  Surf: TSurface;
  E: TEvent;

  procedure Check(const Name: string; Got, Want: Int64);
  begin
    if Result <> '' then
      Exit;
    if Got <> Want then
      Result := Name + ': отримано ' + IntToStr(Got) + ', очікувалось ' + IntToStr(Want);
  end;


  function MakeEvent(Kind: TEventKind; AX, AY: Integer): TEvent;
  begin
    Result.Kind := Kind;
    Result.X := AX;
    Result.Y := AY;
    Result.Key := 0;
    Result.CmdID := 0;
  end;

begin
  Result := '';
  D := InitDesktop(80, 40, 1);

  W1 := AddView(D.Tree, D.Tree.Root, 0, 0, 30, 20, True);
  W2 := AddView(D.Tree, D.Tree.Root, 20, 10, 30, 20, True);

  SetLength(Buf, 80 * 40 * 3);
  Surf := InitSurface(@Buf[0], 80, 40, 80 * 3, 3);

  Check('спочатку повне перемалювання', Ord(D.FullRepaint), 1);
  Repaint(D, Surf, @NullDraw);
  Check('після проходу не повне', Ord(D.FullRepaint), 0);
  Check('пошкоджень не лишилось', RegionArea(D.Dirty), 0);
  Check('нема що малювати', Ord(HasDirty(D)), 0);

  { Позначення прямокутників накопичується. }
  MarkDirtyRect(D, 0, 0, 10, 10);
  MarkDirtyRect(D, 20, 0, 10, 10);
  Check('два прямокутники', RegionArea(D.Dirty), 200);
  Check('є що малювати', Ord(HasDirty(D)), 1);

  { Перекриття зливається, а не додається. }
  MarkDirtyRect(D, 5, 0, 20, 10);
  Check('перекриття злито', RegionArea(D.Dirty), 300);

  { Фокус піднімає вікно і підмінює меню. }
  Check('фокус на W1', Ord(FocusView(D, W1)), 1);
  Check('меню належить W1', D.MenuOwner, W1);
  Check('повторний фокус нічого не міняє', Ord(FocusView(D, W1)), 0);
  Check('фокус на W2', Ord(FocusView(D, W2)), 1);
  Check('меню перейшло до W2', D.MenuOwner, W2);

  { Клік по нижньому вікну піднімає його. }
  E := MakeEvent(ekMouseDown, 5, 5);
  Check('клік по W1', Dispatch(D, E), W1);
  Check('після кліку меню W1', D.MenuOwner, W1);
  Check('W1 тепер зверху', HitTest(D.Tree, 25, 15), W1);

  { Клавіатура йде у фокус, а не у вікно під точкою. }
  E := MakeEvent(ekKeyDown, 0, 0);
  Check('клавіатура у фокус', Dispatch(D, E), W1);
end;

end.
