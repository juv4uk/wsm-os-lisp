unit umenubar;
{ ===========================================================================
  umenubar.pas -- рядок меню як РЕСУРС (Global Menu Bar) для GUI Lisp-машини.
  Порт еталонної реалізації menubar_ref.py на Free Pascal.

  HOST CI: VERIFIED (2026-12-16 UTC; Free Pascal 3.3.1).
  Evidence: workflow run 49926929484, job 153880116664; 11/11 Pascal
  assertions passed. This proves hosted x86_64 Linux compilation/execution
  of this reference unit only; embedded/UEFI and production event-loop
  integration remain NOT_VERIFIED.

  Ідея (з текстового опису завдання, clean-room, без жодного рядка з
  оригінального коду Apple):
    * рядок меню належить системі, а не вікну, але його вміст залежить від
      АКТИВНОГО вікна;
    * перемикання фокусу лише міняє вказівник на поточний ресурс;
    * один опис меню (TMenuResource) ДІЛИТЬСЯ між усіма документами одного
      типу;
    * вікно, що втратило фокус, свій ресурс НЕ знищує;
    * недоступність пункту -- це прапорець Enabled у ресурсі, а не
      перебудова меню.

  Домовленості:
    * індекси меню й пунктів -- 0-базові (як у Python-еталоні);
    * роздільник завжди має ActionId = ACT_NONE і Enabled = False -- це
      інваріант структури, його тримає MakeItem/MakeSeparator;
    * пункти живуть у динамічному масиві ВСЕРЕДИНІ меню (TMenuItemArray),
      тому вказівник PMenuItem, який віддає FindAction, чинний лише поки в
      це меню не додають нових пунктів (SetLength може перемістити масив).
      Будуйте меню повністю, потім беріть вказівники;
    * ресурси й меню, створені через NewResource/NewMenu, живуть до кінця
      роботи програми (у навчальному коді їх не звільняємо).
  =========================================================================== }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  { Ідентифікатори дій. ACT_NONE = "немає дії" (роздільники, пункти-ручки). }
  ACT_NONE     = 0;
  ACT_ABOUT    = 1;
  ACT_NEW      = 2;
  ACT_OPEN     = 3;
  ACT_CLOSE    = 4;
  ACT_SAVE     = 5;
  ACT_SAVE_AS  = 6;
  ACT_QUIT     = 7;
  ACT_UNDO     = 8;
  ACT_CUT      = 9;
  ACT_COPY     = 10;
  ACT_PASTE    = 11;
  ACT_CLEAR    = 12;
  ACT_SELECT_ALL = 13;
  ACT_BOLD     = 14;
  ACT_ITALIC   = 15;

  SEPARATOR_TITLE = '-';

  { "Немає активного вікна" -- початкове значення ActiveWindowId. }
  NO_WINDOW = 0;

  { Місткість таблиці "тип документа -> ресурс" у TResourceLibrary. }
  MAX_DOC_TYPES = 16;

type
  { --- MenuItem: один пункт меню ---------------------------------------- }
  PMenuItem = ^TMenuItem;
  TMenuItem = record
    Title: string;      { підпис пункту }
    Enabled: Boolean;   { доступний? }
    Checked: Boolean;   { позначений прапорцем? }
    ActionId: Integer;  { ідентифікатор дії; ACT_NONE = немає дії }
    Separator: Boolean; { це роздільник? }
  end;
  TMenuItemArray = array of TMenuItem;

  { --- Menu: меню (заголовок + пункти + необов'язкове підменю) ---------- }
  PMenu = ^TMenu;
  TMenu = record
    Title: string;
    Items: TMenuItemArray;
    Submenu: PMenu;     { каскадне підменю або nil }
  end;
  TMenuArray = array of TMenu;

  { --- MenuResource: описаний ресурс, спільний для документів одного типу - }
  PMenuResource = ^TMenuResource;
  TMenuResource = record
    Menus: TMenuArray;  { меню в порядку рядка; перше зазвичай системне }
    ResourceId: Integer;
  end;

  { --- Контекст доступності: простий набір прапорців -------------------- }
  TAvailabilityContext = record
    HasSelection: Boolean;
    HasClipboard: Boolean;
    CanUndo: Boolean;
    IsModified: Boolean;
  end;

  { --- MenuBarState: стан рядка меню ----------------------------------- }
  TMenuBarState = record
    Current: PMenuResource; { поточний ресурс (той самий об'єкт, не копія) }
    ActiveWindowId: Integer;
    NeedsRedraw: Boolean;   { меню треба перемалювати }
  end;

  { --- Таблиця "тип документа -> ресурс" -------------------------------- }
  TResourceLibrary = record
    DocTypes: array[0..MAX_DOC_TYPES - 1] of string;
    Resources: array[0..MAX_DOC_TYPES - 1] of PMenuResource;
    Count: Integer;
  end;

{ ---------------------------------------------------------------------------
  Побудова структур
  --------------------------------------------------------------------------- }

{ Гарантує: повертає звичайний (не роздільник) пункт із заданими полями.
  Роздільник будуйте через MakeSeparator: інваріант "без дії й недоступний"
  тримає MakeSeparator, а також MenuAddItem -- він примусово чистить
  ActionId/Enabled у будь-якого пункту з Separator = True. }
function MakeItem(const Title: string; ActionId: Integer;
  Enabled: Boolean = True): TMenuItem;

{ Гарантує: повертає роздільник -- недоступний пункт без дії. }
function MakeSeparator: TMenuItem;

{ Гарантує: виділяє нове меню з порожнім списком пунктів і Submenu = nil. }
function NewMenu(const Title: string): PMenu;

{ Гарантує: виділяє новий ресурс із порожнім списком меню. }
function NewResource(ResourceId: Integer): PMenuResource;

{ Гарантує: пункт додано в КІНЕЦЬ списку, порядок додавання = порядок показу. }
procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);

{ Гарантує: у кінець додано роздільник. }
procedure MenuAddSeparator(Menu: PMenu);

{ Гарантує: Submenu меню замінено на задане (попереднє, якщо було, відкинуто). }
procedure MenuAttachSubmenu(Menu: PMenu; Submenu: PMenu);

{ Гарантує: меню додано в кінець рядка (порядок меню збережено). }
procedure ResourceAddMenu(Resource: PMenuResource; Menu: PMenu);

{ Гарантує: кількість пунктів у ресурсі, включно з підменю (для тестів). }
function CountItems(Resource: PMenuResource): Integer;

{ ---------------------------------------------------------------------------
  Операції
  --------------------------------------------------------------------------- }

{ Змінює доступність ОДНОГО пункту без перебудови меню.
  Гарантії:
    * змінюється рівно пункт Menus[MenuIndex].Items[ItemIndex];
    * порядок пунктів і решта полів не змінюються;
    * роздільник лишається недоступним навіть при Enabled = True;
    * повертає True, якщо значення справді змінилося (інакше False);
    * кидає виняток, якщо індексів немає. }
function EnableItem(Resource: PMenuResource; MenuIndex, ItemIndex: Integer;
  Enabled: Boolean): Boolean;

{ Проходить ресурс (усі меню і всі підменю) і виставляє Enabled за станом.
  Гарантії:
    * жодного пункту не додано, не видалено, не переставлено;
    * Cut/Copy/Clear залежать від HasSelection, Paste -- від HasClipboard,
      Undo -- від CanUndo, Save -- від IsModified;
    * пункти без правила лишаються з тим Enabled, що був;
    * роздільники не змінюються;
    * повертає кількість пунктів, чий Enabled змінився. }
function UpdateAvailability(Resource: PMenuResource;
  const Context: TAvailabilityContext): Integer;

{ Шукає пункт за ідентифікатором дії по всьому ресурсу.
  Гарантії:
    * обхід: меню в порядку рядка, пункти в порядку меню, потім підменю
      (рекурсивно) -- тобто знаходиться і пункт у підменю, не лише в корені;
    * повертає ПЕРШИЙ знайдений пункт або nil;
    * роздільники не знаходяться ніколи; ActionId = ACT_NONE не шукається. }
function FindAction(Resource: PMenuResource; ActionId: Integer): PMenuItem;

{ ---------------------------------------------------------------------------
  Стан рядка меню
  --------------------------------------------------------------------------- }

{ Гарантує: початковий стан -- без ресурсу, без вікна, без перемальовування. }
function NewMenuBarState: TMenuBarState;

{ Перемикає фокус на (WindowId, Resource).
  Повертає True, якщо ВКАЗІВНИК на ресурс справді змінився (меню треба
  перемалювати), і False, якщо це той самий об'єкт ресурсу.
  Гарантії:
    * результат = (Resource <> попередній Current);
    * ActiveWindowId оновлюється завжди -- активне вікно могло змінитися,
      навіть коли обидва вікна ділять один ресурс;
    * NeedsRedraw виставляється в True лише разом із результатом True;
    * попередній ресурс не знищується і не змінюється;
    * кидає виняток, якщо Resource = nil. }
function SetFocus(var State: TMenuBarState; WindowId: Integer;
  Resource: PMenuResource): Boolean;

{ Гарантує: NeedsRedraw = False. }
procedure ClearRedraw(var State: TMenuBarState);

{ ---------------------------------------------------------------------------
  Бібліотека ресурсів: один ресурс ділиться між документами одного типу
  --------------------------------------------------------------------------- }

{ Гарантує: таблиця порожня, Count = 0. }
procedure LibraryInit(var Lib: TResourceLibrary);

{ Гарантує: DocType пов'язано з Resource (попередній зв'язок замінено). }
procedure LibraryRegister(var Lib: TResourceLibrary; const DocType: string;
  Resource: PMenuResource);

{ Гарантує: для зареєстрованого типу повертає ТОЙ САМИЙ вказівник щоразу;
  для незареєстрованого -- кидає виняток. }
function LibraryGet(var Lib: TResourceLibrary; const DocType: string): PMenuResource;

{ ---------------------------------------------------------------------------
  Готові ресурси (для тестів і як приклад)
  --------------------------------------------------------------------------- }

{ Гарантує: ресурс із меню System, File, Edit, Text (системне -- перше);
  меню Text має каскадне підменю Style з пунктами Bold та Italic; пункти
  редагування на старті вимкнені (виділення ще немає). }
function BuildStandardResource(ResourceId: Integer): PMenuResource;

{ Гарантує: інший ресурс із меню System, File, View; жодного пункту Edit. }
function BuildReadonlyResource(ResourceId: Integer): PMenuResource;

{ Гарантує: заповнений контекст доступності. }
function MakeContext(HasSelection, HasClipboard, CanUndo,
  IsModified: Boolean): TAvailabilityContext;

{ Гарантує: рядковий підпис ресурсу (заголовки меню й пунктів у порядку,
  плюс Enabled/Checked/ActionId) -- зручно для порівняння "до/після". }
function ResourceSignature(Resource: PMenuResource): string;

implementation

{ --------------------------------------------------------------------------
  Побудова
  -------------------------------------------------------------------------- }

function MakeItem(const Title: string; ActionId: Integer;
  Enabled: Boolean): TMenuItem;
begin
  Result.Title := Title;
  Result.Checked := False;
  Result.Separator := False;
  Result.ActionId := ActionId;
  Result.Enabled := Enabled;
end;

function MakeSeparator: TMenuItem;
begin
  { Інваріант: роздільник без дії й недоступний. }
  Result.Title := SEPARATOR_TITLE;
  Result.Checked := False;
  Result.Separator := True;
  Result.ActionId := ACT_NONE;
  Result.Enabled := False;
end;

function NewMenu(const Title: string): PMenu;
begin
  New(Result);
  Result^.Title := Title;
  SetLength(Result^.Items, 0);
  Result^.Submenu := nil;
end;

function NewResource(ResourceId: Integer): PMenuResource;
begin
  New(Result);
  Result^.ResourceId := ResourceId;
  SetLength(Result^.Menus, 0);
end;

procedure MenuAddItem(Menu: PMenu; const Item: TMenuItem);
var
  N: Integer;
begin
  if Menu = nil then
    raise Exception.Create('MenuAddItem: меню не створене');
  N := Length(Menu^.Items);
  SetLength(Menu^.Items, N + 1);
  { Копіюємо з дотриманням інваріанта роздільника. }
  Menu^.Items[N] := Item;
  if Menu^.Items[N].Separator then
  begin
    Menu^.Items[N].ActionId := ACT_NONE;
    Menu^.Items[N].Enabled := False;
  end;
end;

procedure MenuAddSeparator(Menu: PMenu);
begin
  MenuAddItem(Menu, MakeSeparator);
end;

procedure MenuAttachSubmenu(Menu: PMenu; Submenu: PMenu);
begin
  if Menu = nil then
    raise Exception.Create('MenuAttachSubmenu: меню не створене');
  Menu^.Submenu := Submenu;
end;

procedure ResourceAddMenu(Resource: PMenuResource; Menu: PMenu);
var
  N: Integer;
begin
  if Resource = nil then
    raise Exception.Create('ResourceAddMenu: ресурс не створений');
  if Menu = nil then
    raise Exception.Create('ResourceAddMenu: меню не створене');
  N := Length(Resource^.Menus);
  SetLength(Resource^.Menus, N + 1);
  { Копіюємо вміст меню у масив; Submenu лишається вказівником. }
  Resource^.Menus[N] := Menu^;
end;

function CountMenuItems(Menu: PMenu): Integer;
begin
  Result := Length(Menu^.Items);
  if Menu^.Submenu <> nil then
    Result := Result + CountMenuItems(Menu^.Submenu);
end;

function CountItems(Resource: PMenuResource): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Resource^.Menus) do
    Result := Result + CountMenuItems(@Resource^.Menus[I]);
end;

{ --------------------------------------------------------------------------
  Операції
  -------------------------------------------------------------------------- }

function EnableItem(Resource: PMenuResource; MenuIndex, ItemIndex: Integer;
  Enabled: Boolean): Boolean;
var
  Item: PMenuItem;
begin
  if (Resource = nil) or (MenuIndex < 0) or (MenuIndex > High(Resource^.Menus)) then
    raise Exception.CreateFmt('EnableItem: немає меню з індексом %d', [MenuIndex]);
  if (ItemIndex < 0) or (ItemIndex > High(Resource^.Menus[MenuIndex].Items)) then
    raise Exception.CreateFmt('EnableItem: немає пункту з індексом %d', [ItemIndex]);

  Item := @Resource^.Menus[MenuIndex].Items[ItemIndex];

  { Роздільник не буває доступним -- інваріант, а не наслідок виклику. }
  if Item^.Separator then
  begin
    Result := False;
    Exit;
  end;

  if Item^.Enabled = Enabled then
    Result := False
  else
  begin
    Item^.Enabled := Enabled;
    Result := True;
  end;
end;

{ Гарантує: якщо для дії є правило, то Value отримує потрібне значення, а
  результат True; якщо правила немає -- результат False і Value не чіпаємо. }
function AvailabilityValue(ActionId: Integer; const Context: TAvailabilityContext;
  out Value: Boolean): Boolean;
begin
  Value := False;
  Result := True;
  case ActionId of
    ACT_CUT, ACT_COPY, ACT_CLEAR: Value := Context.HasSelection;
    ACT_PASTE: Value := Context.HasClipboard;
    ACT_UNDO:  Value := Context.CanUndo;
    ACT_SAVE:  Value := Context.IsModified;
  else
    Result := False;
  end;
end;

procedure ApplyAvailability(Menu: PMenu; const Context: TAvailabilityContext;
  var Changed: Integer);
var
  I: Integer;
  Item: PMenuItem;
  Want: Boolean;
begin
  for I := 0 to High(Menu^.Items) do
  begin
    Item := @Menu^.Items[I];
    if Item^.Separator then
      Continue;                       { роздільник не чіпаємо }
    if not AvailabilityValue(Item^.ActionId, Context, Want) then
      Continue;                       { пункт без правила не чіпаємо }
    if Item^.Enabled <> Want then
    begin
      Item^.Enabled := Want;
      Inc(Changed);
    end;
  end;
  if Menu^.Submenu <> nil then
    ApplyAvailability(Menu^.Submenu, Context, Changed);
end;

function UpdateAvailability(Resource: PMenuResource;
  const Context: TAvailabilityContext): Integer;
var
  I: Integer;
  Changed: Integer;
begin
  if Resource = nil then
    raise Exception.Create('UpdateAvailability: ресурс не створений');
  Changed := 0;
  for I := 0 to High(Resource^.Menus) do
    ApplyAvailability(@Resource^.Menus[I], Context, Changed);
  Result := Changed;
end;

function FindInMenu(Menu: PMenu; ActionId: Integer): PMenuItem;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to High(Menu^.Items) do
  begin
    if Menu^.Items[I].Separator then
      Continue;
    if Menu^.Items[I].ActionId = ActionId then
    begin
      Result := @Menu^.Items[I];
      Exit;
    end;
  end;
  if Menu^.Submenu <> nil then
    Result := FindInMenu(Menu^.Submenu, ActionId);
end;

function FindAction(Resource: PMenuResource; ActionId: Integer): PMenuItem;
var
  I: Integer;
begin
  Result := nil;
  if (Resource = nil) or (ActionId = ACT_NONE) then
    Exit;
  for I := 0 to High(Resource^.Menus) do
  begin
    Result := FindInMenu(@Resource^.Menus[I], ActionId);
    if Result <> nil then
      Exit;
  end;
end;

{ --------------------------------------------------------------------------
  Стан рядка меню
  -------------------------------------------------------------------------- }

function NewMenuBarState: TMenuBarState;
begin
  Result.Current := nil;
  Result.ActiveWindowId := NO_WINDOW;
  Result.NeedsRedraw := False;
end;

function SetFocus(var State: TMenuBarState; WindowId: Integer;
  Resource: PMenuResource): Boolean;
begin
  if Resource = nil then
    raise Exception.Create('SetFocus: ресурс не створений');

  { Вказівник справді змінився? Саме це вирішує, чи треба перемальовувати. }
  Result := Resource <> State.Current;

  State.ActiveWindowId := WindowId;   { вікно оновлюємо завжди }
  State.Current := Resource;          { попередній ресурс НЕ звільняємо }
  if Result then
    State.NeedsRedraw := True;
end;

procedure ClearRedraw(var State: TMenuBarState);
begin
  State.NeedsRedraw := False;
end;

{ --------------------------------------------------------------------------
  Бібліотека ресурсів
  -------------------------------------------------------------------------- }

procedure LibraryInit(var Lib: TResourceLibrary);
var
  I: Integer;
begin
  for I := 0 to MAX_DOC_TYPES - 1 do
  begin
    Lib.DocTypes[I] := '';
    Lib.Resources[I] := nil;
  end;
  Lib.Count := 0;
end;

procedure LibraryRegister(var Lib: TResourceLibrary; const DocType: string;
  Resource: PMenuResource);
var
  I: Integer;
begin
  for I := 0 to Lib.Count - 1 do
    if Lib.DocTypes[I] = DocType then
    begin
      Lib.Resources[I] := Resource;   { замінюємо наявний зв'язок }
      Exit;
    end;
  if Lib.Count >= MAX_DOC_TYPES then
    raise Exception.Create('LibraryRegister: таблиця типів документа заповнена');
  Lib.DocTypes[Lib.Count] := DocType;
  Lib.Resources[Lib.Count] := Resource;
  Inc(Lib.Count);
end;

function LibraryGet(var Lib: TResourceLibrary; const DocType: string): PMenuResource;
var
  I: Integer;
begin
  for I := 0 to Lib.Count - 1 do
    if Lib.DocTypes[I] = DocType then
    begin
      Result := Lib.Resources[I];
      Exit;
    end;
  raise Exception.CreateFmt('LibraryGet: тип документа "%s" не зареєстровано',
    [DocType]);
end;

{ --------------------------------------------------------------------------
  Готові ресурси
  -------------------------------------------------------------------------- }

function BuildStandardResource(ResourceId: Integer): PMenuResource;
var
  Res: PMenuResource;
  SystemMenu, FileMenu, EditMenu, TextMenu, StyleMenu: PMenu;
begin
  { System }
  SystemMenu := NewMenu('System');
  MenuAddItem(SystemMenu, MakeItem('About...', ACT_ABOUT));

  { File }
  FileMenu := NewMenu('File');
  MenuAddItem(FileMenu, MakeItem('New', ACT_NEW));
  MenuAddItem(FileMenu, MakeItem('Open...', ACT_OPEN));
  MenuAddSeparator(FileMenu);
  MenuAddItem(FileMenu, MakeItem('Close', ACT_CLOSE));
  MenuAddItem(FileMenu, MakeItem('Save', ACT_SAVE, False));
  MenuAddItem(FileMenu, MakeItem('Save As...', ACT_SAVE_AS));
  MenuAddSeparator(FileMenu);
  MenuAddItem(FileMenu, MakeItem('Quit', ACT_QUIT));

  { Edit }
  EditMenu := NewMenu('Edit');
  MenuAddItem(EditMenu, MakeItem('Undo', ACT_UNDO, False));
  MenuAddSeparator(EditMenu);
  MenuAddItem(EditMenu, MakeItem('Cut', ACT_CUT, False));
  MenuAddItem(EditMenu, MakeItem('Copy', ACT_COPY, False));
  MenuAddItem(EditMenu, MakeItem('Paste', ACT_PASTE, False));
  MenuAddItem(EditMenu, MakeItem('Clear', ACT_CLEAR, False));
  MenuAddItem(EditMenu, MakeItem('Select All', ACT_SELECT_ALL));

  { Text з каскадним підменю Style }
  StyleMenu := NewMenu('Style');
  MenuAddItem(StyleMenu, MakeItem('Bold', ACT_BOLD));
  MenuAddItem(StyleMenu, MakeItem('Italic', ACT_ITALIC));

  TextMenu := NewMenu('Text');
  { Пункт-ручка, що розкриває підменю (submenu належить меню, не пункту). }
  MenuAddItem(TextMenu, MakeItem('Style', ACT_NONE));
  MenuAttachSubmenu(TextMenu, StyleMenu);

  Res := NewResource(ResourceId);
  ResourceAddMenu(Res, SystemMenu);
  ResourceAddMenu(Res, FileMenu);
  ResourceAddMenu(Res, EditMenu);
  ResourceAddMenu(Res, TextMenu);
  Result := Res;
end;

function BuildReadonlyResource(ResourceId: Integer): PMenuResource;
var
  Res: PMenuResource;
  SystemMenu, FileMenu, ViewMenu: PMenu;
begin
  SystemMenu := NewMenu('System');
  MenuAddItem(SystemMenu, MakeItem('About...', ACT_ABOUT));

  FileMenu := NewMenu('File');
  MenuAddItem(FileMenu, MakeItem('Close', ACT_CLOSE));
  MenuAddSeparator(FileMenu);
  MenuAddItem(FileMenu, MakeItem('Quit', ACT_QUIT));

  ViewMenu := NewMenu('View');
  MenuAddItem(ViewMenu, MakeItem('Zoom In', ACT_NONE));
  MenuAddItem(ViewMenu, MakeItem('Zoom Out', ACT_NONE));

  Res := NewResource(ResourceId);
  ResourceAddMenu(Res, SystemMenu);
  ResourceAddMenu(Res, FileMenu);
  ResourceAddMenu(Res, ViewMenu);
  Result := Res;
end;

function MakeContext(HasSelection, HasClipboard, CanUndo,
  IsModified: Boolean): TAvailabilityContext;
begin
  Result.HasSelection := HasSelection;
  Result.HasClipboard := HasClipboard;
  Result.CanUndo := CanUndo;
  Result.IsModified := IsModified;
end;

{ --------------------------------------------------------------------------
  Підпис ресурсу (для порівняння "до/після" в тестах)
  -------------------------------------------------------------------------- }

procedure AppendMenuSignature(Menu: PMenu; var S: string);
var
  I: Integer;
  Item: PMenuItem;
begin
  S := S + '[' + Menu^.Title + ']';
  for I := 0 to High(Menu^.Items) do
  begin
    Item := @Menu^.Items[I];
    S := S + Item^.Title + ':';
    if Item^.Enabled then S := S + '1' else S := S + '0';
    if Item^.Checked then S := S + '1' else S := S + '0';
    S := S + ':' + IntToStr(Item^.ActionId) + '|';
  end;
  if Menu^.Submenu <> nil then
  begin
    S := S + '<sub>';
    AppendMenuSignature(Menu^.Submenu, S);
    S := S + '</sub>';
  end;
  S := S + ';';
end;

function ResourceSignature(Resource: PMenuResource): string;
var
  I: Integer;
  S: string;
begin
  S := '';
  for I := 0 to High(Resource^.Menus) do
    AppendMenuSignature(@Resource^.Menus[I], S);
  Result := S;
end;

end.
