program menubar_test;
{ ===========================================================================
  menubar_test.pas -- ті самі тести, що й у menubar_ref.py, але на Pascal.

  КОМПІЛЯЦІЯ: NOT_VERIFIED
  У цьому середовищі компілятора Free Pascal (fpc) немає, тому ні unit, ні цю
  програму не скомпільовано й не запущено. Логіка тестів дзеркалить
  menubar_ref.py, який прогнано: 11/11 PASS.

  Запуск (коли fpc є):
      fpc menubar_test.pas && ./menubar_test
  Друкує "PASS <назва>" на кожен тест, у кінці "N tests passed".
  Код виходу 1, якщо хоч один тест упав.
  =========================================================================== }

{$mode objfpc}{$H+}

uses
  SysUtils, umenubar;

type
  TTestProc = procedure;
  TIntArray = array of Integer;
  TBoolArray = array of Boolean;

var
  { Лічильники: ініціалізуються в головному блоці, щоб не залежати від
    підтримки ініціалізованих глобальних змінних. }
  Failures: Integer;
  TotalTests: Integer;

{ --------------------------------------------------------------------------
  Дрібні помічники
  -------------------------------------------------------------------------- }

{ Гарантує: якщо умова хибна -- лічить помилку й друкує причину. }
procedure Check(Cond: Boolean; const Msg: string);
begin
  if not Cond then
  begin
    Inc(Failures);
    WriteLn('  причина: ', Msg);
  end;
end;

{ Гарантує: запускає тест і друкує PASS, якщо за час тесту не додалося помилок. }
procedure RunTest(const Name: string; Proc: TTestProc);
var
  Before: Integer;
begin
  Before := Failures;
  Inc(TotalTests);
  Proc;
  if Failures = Before then
    WriteLn('PASS ', Name)
  else
    WriteLn('FAIL ', Name);
end;

{ Гарантує: у Flags дописано Enabled усіх пунктів меню, потім підменю. }
procedure CollectMenuFlags(Menu: PMenu; var Flags: TBoolArray);
var
  I, N: Integer;
begin
  for I := 0 to High(Menu^.Items) do
  begin
    N := Length(Flags);
    SetLength(Flags, N + 1);
    Flags[N] := Menu^.Items[I].Enabled;
  end;
  if Menu^.Submenu <> nil then
    CollectMenuFlags(Menu^.Submenu, Flags);
end;

{ Гарантує: прапорці Enabled усіх пунктів ресурсу в порядку обходу. }
function CollectFlags(Resource: PMenuResource): TBoolArray;
var
  I: Integer;
begin
  SetLength(Result, 0);
  for I := 0 to High(Resource^.Menus) do
    CollectMenuFlags(@Resource^.Menus[I], Result);
end;

{ Гарантує: підпис лише з заголовків меню й пунктів (порядок показу). }
procedure AppendTitles(Menu: PMenu; var S: string);
var
  I: Integer;
begin
  S := S + '[' + Menu^.Title + ']';
  for I := 0 to High(Menu^.Items) do
    S := S + Menu^.Items[I].Title + '|';
  if Menu^.Submenu <> nil then
  begin
    S := S + '<sub>';
    AppendTitles(Menu^.Submenu, S);
    S := S + '</sub>';
  end;
end;

function TitlesSignature(Resource: PMenuResource): string;
var
  I: Integer;
  S: string;
begin
  S := '';
  for I := 0 to High(Resource^.Menus) do
    AppendTitles(@Resource^.Menus[I], S);
  Result := S;
end;

{ Гарантує: індекс першого роздільника в меню з індексом MenuIndex або -1. }
function FirstSeparatorIndex(Resource: PMenuResource; MenuIndex: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(Resource^.Menus[MenuIndex].Items) do
    if Resource^.Menus[MenuIndex].Items[I].Separator then
    begin
      Result := I;
      Exit;
    end;
end;

{ --------------------------------------------------------------------------
  1. Той самий ресурс -> False, перемальовування не потрібне
  -------------------------------------------------------------------------- }
procedure TestSetFocusSameResourceReturnsFalse;
var
  Res: PMenuResource;
  State: TMenuBarState;
begin
  Res := BuildStandardResource(100);
  State := NewMenuBarState;
  Check(SetFocus(State, 1, Res), 'перший фокус мусить змінити вказівник');
  ClearRedraw(State);
  Check(not SetFocus(State, 2, Res), 'той самий ресурс -> False');
  Check(not State.NeedsRedraw, 'прапорець перемальовування не має виставитись');
  Check(State.ActiveWindowId = 2, 'активне вікно все одно оновлюється');
  Check(State.Current = Res, 'вказівник лишився на тому самому об''єкті');
end;

{ --------------------------------------------------------------------------
  2. Інший ресурс -> True і NeedsRedraw True
  -------------------------------------------------------------------------- }
procedure TestSetFocusOtherResourceReturnsTrue;
var
  ResA, ResB: PMenuResource;
  State: TMenuBarState;
begin
  ResA := BuildStandardResource(100);
  ResB := BuildReadonlyResource(200);
  State := NewMenuBarState;
  SetFocus(State, 1, ResA);
  ClearRedraw(State);
  Check(SetFocus(State, 2, ResB), 'інший ресурс -> True');
  Check(State.NeedsRedraw, 'меню треба перемалювати');
  Check(State.Current = ResB, 'поточний -- ресурс B');
  Check(State.ActiveWindowId = 2, 'активне вікно -- 2');
end;

{ --------------------------------------------------------------------------
  3. Вікно, що втратило фокус, не знищує свій ресурс
  -------------------------------------------------------------------------- }
procedure TestLostFocusKeepsResource;
var
  ResA, ResB: PMenuResource;
  State: TMenuBarState;
  Before: string;
begin
  ResA := BuildStandardResource(100);
  ResB := BuildReadonlyResource(200);
  Before := ResourceSignature(ResA);
  State := NewMenuBarState;
  SetFocus(State, 1, ResA);
  SetFocus(State, 2, ResB);            { вікно 1 втратило фокус }
  Check(ResourceSignature(ResA) = Before, 'ресурс вікна 1 не має змінитися');
  SetFocus(State, 1, ResA);            { фокус повернувся }
  Check(State.Current = ResA, 'той самий вказівник ресурсу');
  Check(ResourceSignature(ResA) = Before, 'вміст ресурсу той самий');
  Check(ResA^.ResourceId = 100, 'ідентифікатор ресурсу не змінився');
end;

{ --------------------------------------------------------------------------
  4. Два документи одного типу ділять один ресурс
  -------------------------------------------------------------------------- }
procedure TestSameDocTypeSharesResource;
var
  Lib: TResourceLibrary;
  Res, Doc1, Doc2: PMenuResource;
  State: TMenuBarState;
begin
  LibraryInit(Lib);
  Res := BuildStandardResource(300);
  LibraryRegister(Lib, 'text', Res);
  Doc1 := LibraryGet(Lib, 'text');
  Doc2 := LibraryGet(Lib, 'text');
  Check(Doc1 = Doc2, 'це має бути той самий вказівник');
  Check(Doc1^.ResourceId = 300, 'ідентифікатор ресурсу 300');
  Check(Doc2^.ResourceId = 300, 'ідентифікатор ресурсу 300 (другий документ)');
  { Перемикання між двома документами одного типу не потребує перемальовування. }
  State := NewMenuBarState;
  Check(SetFocus(State, 1, Doc1), 'перший фокус змінює вказівник');
  ClearRedraw(State);
  Check(not SetFocus(State, 2, Doc2),
    'спільний ресурс -> перемальовування не треба');
end;

{ --------------------------------------------------------------------------
  5. EnableItem вимикає один пункт, решта не змінюються
  -------------------------------------------------------------------------- }
procedure TestEnableItemAffectsOnlyOneItem;
var
  Res: PMenuResource;
  BeforeFlags, AfterFlags: TBoolArray;
  I, DiffCount, DiffIndex: Integer;
begin
  Res := BuildStandardResource(100);
  BeforeFlags := CollectFlags(Res);
  Check(EnableItem(Res, 1, 0, False), 'пункт був доступний, отже зміна відбулася');
  AfterFlags := CollectFlags(Res);
  Check(Length(BeforeFlags) = Length(AfterFlags), 'кількість пунктів не змінилась');

  DiffCount := 0;
  DiffIndex := -1;
  for I := 0 to High(BeforeFlags) do
    if BeforeFlags[I] <> AfterFlags[I] then
    begin
      Inc(DiffCount);
      DiffIndex := I;
    end;
  Check(DiffCount = 1, 'змінився рівно один пункт');
  { Порядок обходу: System/About = 0, File/New = 1. }
  Check(DiffIndex = 1, 'змінився саме File/New');
  Check(BeforeFlags[1], 'New був доступний');
  Check(not AfterFlags[1], 'New став недоступним');
  Check(not EnableItem(Res, 1, 0, False), 'повторне вимкнення нічого не міняє');
end;

{ --------------------------------------------------------------------------
  6. update_availability: без виділення Copy вимкнений, з виділенням -- увімкнений
  -------------------------------------------------------------------------- }
procedure TestUpdateAvailabilityCopyFollowsSelection;
var
  Res: PMenuResource;
  CopyItem, CutItem: PMenuItem;
begin
  Res := BuildStandardResource(100);
  CopyItem := FindAction(Res, ACT_COPY);
  Check(CopyItem <> nil, 'Copy мусить існувати');
  Check(not CopyItem^.Enabled, 'на старті виділення немає');

  UpdateAvailability(Res, MakeContext(False, False, False, False));
  Check(not CopyItem^.Enabled, 'без виділення Copy вимкнений');

  UpdateAvailability(Res, MakeContext(True, False, False, False));
  Check(CopyItem^.Enabled, 'з виділенням Copy доступний');
  CutItem := FindAction(Res, ACT_CUT);
  Check((CutItem <> nil) and CutItem^.Enabled, 'Cut теж залежить від виділення');

  UpdateAvailability(Res, MakeContext(False, False, False, False));
  Check(not CopyItem^.Enabled, 'виділення зникло -> Copy знову вимкнений');
end;

{ --------------------------------------------------------------------------
  7. Порядок меню зберігається після всіх операцій
  -------------------------------------------------------------------------- }
procedure TestMenuOrderPreserved;
var
  Res: PMenuResource;
  Before, After: string;
begin
  Res := BuildStandardResource(100);
  Before := TitlesSignature(Res);
  Check(Res^.Menus[0].Title = 'System', 'перше меню -- системне');
  Check(Res^.Menus[3].Title = 'Text', 'четверте меню -- Text');

  EnableItem(Res, 2, 1, True);
  EnableItem(Res, 2, 1, False);
  UpdateAvailability(Res, MakeContext(True, True, True, True));
  UpdateAvailability(Res, MakeContext(False, False, False, False));
  FindAction(Res, ACT_BOLD);

  After := TitlesSignature(Res);
  Check(After = Before, 'порядок меню і пунктів не змінився');
  Check(Res^.Menus[3].Submenu^.Title = 'Style', 'підменю Style на місці');
  Check(Res^.Menus[3].Submenu^.Items[0].Title = 'Bold', 'перший у Style -- Bold');
  Check(Res^.Menus[3].Submenu^.Items[1].Title = 'Italic', 'другий у Style -- Italic');
end;

{ --------------------------------------------------------------------------
  8. find_action знаходить пункт у підменю, не лише в корені
  -------------------------------------------------------------------------- }
procedure TestFindActionSearchesSubmenu;
var
  Res: PMenuResource;
  Bold, Italic, Quit: PMenuItem;
begin
  Res := BuildStandardResource(100);
  Bold := FindAction(Res, ACT_BOLD);
  Italic := FindAction(Res, ACT_ITALIC);
  Check(Bold <> nil, 'Bold живе в підменю Style');
  if Bold <> nil then
    Check(Bold^.Title = 'Bold', 'знайдено саме Bold');
  Check((Italic <> nil) and (Italic^.Title = 'Italic'), 'знайдено Italic');
  Check(Bold <> @Res^.Menus[3].Items[0], 'це різні пункти: ручка Style і Bold');
  Check(FindAction(Res, 9999) = nil, 'невідома дія -> nil');
  Check(FindAction(Res, ACT_NONE) = nil, 'ACT_NONE не шукається');
  Quit := FindAction(Res, ACT_QUIT);
  Check((Quit <> nil) and (Quit^.Title = 'Quit'), 'пункт у корені теж знаходиться');
end;

{ --------------------------------------------------------------------------
  9. Роздільник не має дії й ніколи не Enabled
  -------------------------------------------------------------------------- }
procedure TestSeparatorNeverEnabled;
var
  Res: PMenuResource;
  SepIndex: Integer;
  Sep: PMenuItem;
  Probe: PMenu;
  Forced: TMenuItem;
  CopyItem: PMenuItem;
begin
  Res := BuildStandardResource(100);
  SepIndex := FirstSeparatorIndex(Res, 1);          { меню File }
  Check(SepIndex >= 0, 'у меню File мусить бути роздільник');
  if SepIndex < 0 then
    Exit;
  Sep := @Res^.Menus[1].Items[SepIndex];
  Check(Sep^.Separator, 'пункт справді роздільник');
  Check(Sep^.ActionId = ACT_NONE, 'роздільник не має дії');
  Check(not Sep^.Enabled, 'роздільник недоступний');

  { Спроба увімкнути роздільник нічого не дає. }
  Check(not EnableItem(Res, 1, SepIndex, True), 'увімкнути роздільник не вдалося');
  Check(not Sep^.Enabled, 'роздільник лишається недоступним');

  { update_availability теж не робить його доступним. }
  UpdateAvailability(Res, MakeContext(True, True, True, True));
  Check(not Sep^.Enabled, 'update_availability не чіпає роздільник');

  { Інваріант тримає й MenuAddItem: додамо навмисно зіпсований пункт. }
  Probe := NewMenu('Probe');
  Forced := MakeItem('---', ACT_COPY, True);
  Forced.Separator := True;                { Enabled=True і дія -- навмисно }
  MenuAddItem(Probe, Forced);
  Check(not Probe^.Items[0].Enabled, 'MenuAddItem примушує Enabled = False');
  Check(Probe^.Items[0].ActionId = ACT_NONE, 'MenuAddItem примушує ActionId = ACT_NONE');

  CopyItem := FindAction(Res, ACT_COPY);
  Check((CopyItem <> nil) and (not CopyItem^.Separator), 'пошук не віддає роздільник');
end;

{ --------------------------------------------------------------------------
  10. update_availability не чіпає пунктів без правила
  -------------------------------------------------------------------------- }
procedure TestUpdateAvailabilityLeavesUnrelatedItems;
var
  Res: PMenuResource;
  NewItem, QuitItem, PasteItem, UndoItem, SaveItem: PMenuItem;
begin
  Res := BuildStandardResource(100);
  NewItem := FindAction(Res, ACT_NEW);
  QuitItem := FindAction(Res, ACT_QUIT);
  Check((NewItem <> nil) and NewItem^.Enabled, 'New доступний на старті');
  Check((QuitItem <> nil) and QuitItem^.Enabled, 'Quit доступний на старті');

  UpdateAvailability(Res, MakeContext(True, True, True, True));

  Check(NewItem^.Enabled, 'New без правила -> лишається доступним');
  Check(QuitItem^.Enabled, 'Quit без правила -> лишається доступним');
  PasteItem := FindAction(Res, ACT_PASTE);
  UndoItem := FindAction(Res, ACT_UNDO);
  SaveItem := FindAction(Res, ACT_SAVE);
  Check((PasteItem <> nil) and PasteItem^.Enabled, 'Paste залежить від буфера');
  Check((UndoItem <> nil) and UndoItem^.Enabled, 'Undo залежить від CanUndo');
  Check((SaveItem <> nil) and SaveItem^.Enabled, 'Save залежить від IsModified');
end;

{ --------------------------------------------------------------------------
  11. Кожен роздільник без дії; жодна дія не дублюється
  -------------------------------------------------------------------------- }
procedure TestNoDuplicateActions;
var
  Res: PMenuResource;
  Ids: TIntArray;
  I, J, N: Integer;
  Item: PMenuItem;
  Duplicate: Boolean;

  procedure AddId(ActionId: Integer);
  var
    K: Integer;
  begin
    K := Length(Ids);
    SetLength(Ids, K + 1);
    Ids[K] := ActionId;
  end;

  procedure WalkMenu(Menu: PMenu);
  var
    K: Integer;
    It: PMenuItem;
  begin
    for K := 0 to High(Menu^.Items) do
    begin
      It := @Menu^.Items[K];
      if It^.Separator then
      begin
        Check(It^.ActionId = ACT_NONE, 'роздільник без дії');
        Check(not It^.Enabled, 'роздільник недоступний');
        Continue;
      end;
      if It^.ActionId = ACT_NONE then
        Continue;
      AddId(It^.ActionId);
    end;
    if Menu^.Submenu <> nil then
      WalkMenu(Menu^.Submenu);
  end;

begin
  Res := BuildStandardResource(100);
  SetLength(Ids, 0);
  for I := 0 to High(Res^.Menus) do
    WalkMenu(@Res^.Menus[I]);

  { 15 унікальних дій: System 1 + File 6 + Edit 6 + підменю 2. }
  Check(Length(Ids) = 15, 'очікували 15 пунктів з дією');

  Duplicate := False;
  for I := 0 to High(Ids) do
    for J := I + 1 to High(Ids) do
      if Ids[I] = Ids[J] then
        Duplicate := True;
  Check(not Duplicate, 'жодна дія не дублюється');

  N := 0;
  for I := 0 to High(Ids) do
    if Ids[I] > 0 then
      Inc(N);
  Check(N = Length(Ids), 'усі зібрані дії -- додатні ідентифікатори');

  { Про всяк випадок: FindAction за кожною дією щось знаходить. }
  for I := 0 to High(Ids) do
  begin
    Item := FindAction(Res, Ids[I]);
    Check(Item <> nil, 'FindAction знаходить кожну зібрану дію');
  end;
end;

{ ==========================================================================
  Запуск
  ========================================================================== }
begin
  Failures := 0;
  TotalTests := 0;
  WriteLn('umenubar: тести рядка меню як ресурсу');
  RunTest('set_focus_same_resource_returns_false', @TestSetFocusSameResourceReturnsFalse);
  RunTest('set_focus_other_resource_returns_true', @TestSetFocusOtherResourceReturnsTrue);
  RunTest('lost_focus_keeps_resource', @TestLostFocusKeepsResource);
  RunTest('same_doc_type_shares_resource', @TestSameDocTypeSharesResource);
  RunTest('enable_item_affects_only_one_item', @TestEnableItemAffectsOnlyOneItem);
  RunTest('update_availability_copy_follows_selection', @TestUpdateAvailabilityCopyFollowsSelection);
  RunTest('menu_order_preserved', @TestMenuOrderPreserved);
  RunTest('find_action_searches_submenu', @TestFindActionSearchesSubmenu);
  RunTest('separator_never_enabled', @TestSeparatorNeverEnabled);
  RunTest('update_availability_leaves_unrelated_items', @TestUpdateAvailabilityLeavesUnrelatedItems);
  RunTest('no_duplicate_actions', @TestNoDuplicateActions);

  if Failures > 0 then
  begin
    WriteLn(Format('%d tests passed, %d failed', [TotalTests - Failures, Failures]));
    Halt(1);
  end;
  WriteLn(Format('%d tests passed', [TotalTests]));
  Halt(0);
end.
