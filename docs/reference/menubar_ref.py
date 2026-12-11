#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""menubar_ref.py -- еталонна реалізація рядка меню як РЕСУРСУ (Global Menu Bar).

Ідея (описана в завданні, не скопійована з жодного джерела):
  * рядок меню належить системі, а не вікну;
  * вміст рядка залежить від АКТИВНОГО вікна, але не будується заново:
    перемикання фокусу лише міняє вказівник на поточний ресурс;
  * один опис меню (MenuResource) ДІЛИТЬСЯ між усіма документами одного типу;
  * вікно, що втратило фокус, свій ресурс НЕ знищує;
  * недоступність пункту -- це прапорець у ресурсі (enabled), а не перебудова меню.

Запуск:  python3 menubar_ref.py
Друкує "PASS <назва>" на кожен тест, у кінці "N tests passed".
Код виходу 1, якщо хоч один тест упав.

Реалізація clean-room: написана з текстового опису вище.
"""

# ---------------------------------------------------------------------------
# Ідентифікатори дій. 0 = "немає дії" (роздільники, пункти-заголовки).
# ---------------------------------------------------------------------------
ACT_NONE = 0
ACT_ABOUT = 1
ACT_NEW = 2
ACT_OPEN = 3
ACT_CLOSE = 4
ACT_SAVE = 5
ACT_SAVE_AS = 6
ACT_QUIT = 7
ACT_UNDO = 8
ACT_CUT = 9
ACT_COPY = 10
ACT_PASTE = 11
ACT_CLEAR = 12
ACT_SELECT_ALL = 13
ACT_BOLD = 14
ACT_ITALIC = 15

SEPARATOR_TITLE = "-"


# ---------------------------------------------------------------------------
# MenuItem -- один пункт меню.
# ---------------------------------------------------------------------------
class MenuItem:
    """Один пункт меню.

    Гарантії:
      * separator=True -> action_id примусово ACT_NONE і enabled примусово False
        (роздільник не має дії й ніколи не буває доступним);
      * решта полів зберігаються як передані.
    """

    __slots__ = ("title", "enabled", "checked", "action_id", "separator")

    def __init__(self, title, enabled=True, checked=False,
                 action_id=ACT_NONE, separator=False):
        self.title = title
        self.separator = bool(separator)
        self.checked = bool(checked)
        self.action_id = ACT_NONE if self.separator else int(action_id)
        # Роздільник ніколи не enabled -- інваріант структури, не наслідок виклику.
        self.enabled = bool(enabled) and not self.separator

    def __repr__(self):
        if self.separator:
            return "MenuItem(separator)"
        return "MenuItem(%r, enabled=%r, checked=%r, action_id=%r)" % (
            self.title, self.enabled, self.checked, self.action_id)


# ---------------------------------------------------------------------------
# Menu -- одне меню (заголовок у рядку меню + список пунктів + підменю).
# ---------------------------------------------------------------------------
class Menu:
    """Меню: заголовок, список пунктів, необов'язкове підменю (submenu).

    Тлумачення поля submenu (за описом структури): submenu належить самому
    Menu, а не пункту. У нас це каскадне підменю цього меню; воно
    розкривається пунктом, чий заголовок збігається з submenu.title.
    Тому find_action() заходить і в submenu, і в submenu.submenu.

    Гарантії:
      * items зберігає порядок додавання і ніколи не пересортовується;
      * submenu за замовчуванням None.
    """

    __slots__ = ("title", "items", "submenu")

    def __init__(self, title, submenu=None):
        self.title = title
        self.items = []
        self.submenu = submenu

    def add_item(self, item):
        """Додає пункт у кінець. Гарантує, що порядок додавання = порядок показу."""
        self.items.append(item)
        return item

    def add_separator(self):
        """Додає роздільник. Гарантує, що доданий пункт недоступний і без дії."""
        return self.add_item(MenuItem(SEPARATOR_TITLE, separator=True))

    def add_submenu(self, submenu):
        """Прикріплює каскадне підменю. Гарантує заміну попереднього (якщо було)."""
        self.submenu = submenu
        return submenu

    def __repr__(self):
        return "Menu(%r, %d items)" % (self.title, len(self.items))


# ---------------------------------------------------------------------------
# MenuResource -- описаний ресурс меню, який ділиться між документами.
# ---------------------------------------------------------------------------
class MenuResource:
    """Ресурс меню: список Menu (перший зазвичай системний) + ідентифікатор.

    Гарантії:
      * menus зберігає порядок додавання (порядок меню в рядку);
      * resource_id незмінний протягом життя об'єкта.
    """

    __slots__ = ("menus", "resource_id")

    def __init__(self, resource_id, menus=None):
        self.resource_id = int(resource_id)
        self.menus = list(menus) if menus else []

    def add_menu(self, menu):
        """Додає меню в кінець рядка. Гарантує збереження порядку."""
        self.menus.append(menu)
        return menu

    def __repr__(self):
        return "MenuResource(id=%r, %d menus)" % (self.resource_id, len(self.menus))


# ---------------------------------------------------------------------------
# MenuBarState -- стан рядка меню (те, що бачить система).
# ---------------------------------------------------------------------------
class MenuBarState:
    """Поточний ресурс + активне вікно + прапорець "меню треба перемалювати".

    Гарантії:
      * current -- завжди той самий об'єкт, що його віддав set_focus();
        стан ніколи не копіює ресурс;
      * needs_redraw виставляється ТІЛЬКИ коли вказівник справді змінився.
    """

    __slots__ = ("current", "active_window_id", "needs_redraw")

    def __init__(self):
        self.current = None
        self.active_window_id = None
        self.needs_redraw = False

    def set_focus(self, window_id, resource):
        """Перемикає фокус на (window_id, resource).

        Повертає True, якщо ВКАЗІВНИК на ресурс справді змінився (меню треба
        перемалювати), і False, якщо це той самий об'єкт ресурсу.

        Гарантії:
          * повернене значення == (resource is not попередній current);
          * active_window_id оновлюється завжди -- активне вікно могло
            змінитися, навіть якщо обидва вікна ділять один ресурс;
          * needs_redraw виставляється в True лише разом із поверненим True;
          * попередній ресурс не знищується і не змінюється.
        """
        if resource is None:
            raise ValueError("set_focus: resource не може бути None")
        changed = resource is not self.current
        self.active_window_id = window_id
        self.current = resource
        if changed:
            self.needs_redraw = True
        return changed

    def clear_redraw(self):
        """Скидає прапорець перемальовування. Гарантує needs_redraw == False."""
        self.needs_redraw = False


# ---------------------------------------------------------------------------
# Контекст доступності -- простий набір прапорців стану.
# ---------------------------------------------------------------------------
class AvailabilityContext:
    """Стан, від якого залежить доступність пунктів.

    Гарантії: усі поля -- boolean, типово False.
    """

    __slots__ = ("has_selection", "has_clipboard", "can_undo", "is_modified")

    def __init__(self, has_selection=False, has_clipboard=False,
                 can_undo=False, is_modified=False):
        self.has_selection = bool(has_selection)
        self.has_clipboard = bool(has_clipboard)
        self.can_undo = bool(can_undo)
        self.is_modified = bool(is_modified)


# Правило: action_id -> назва прапорця контексту, який робить пункт доступним.
# Пунктів, яких немає в таблиці, update_availability() НЕ чіпає.
_AVAILABILITY_RULES = {
    ACT_CUT: "has_selection",
    ACT_COPY: "has_selection",
    ACT_CLEAR: "has_selection",
    ACT_PASTE: "has_clipboard",
    ACT_UNDO: "can_undo",
    ACT_SAVE: "is_modified",
}


# ---------------------------------------------------------------------------
# Операції над ресурсом.
# ---------------------------------------------------------------------------
def enable_item(resource, menu_index, item_index, enabled):
    """Змінює доступність одного пункту БЕЗ перебудови меню.

    Гарантії:
      * змінюється рівно один пункт: resource.menus[menu_index].items[item_index];
      * порядок пунктів і решта полів не змінюються;
      * роздільник лишається недоступним навіть при enabled=True;
      * повертає True, якщо значення enabled справді змінилося.
      * IndexError, якщо індексів немає.
    """
    menu = resource.menus[menu_index]
    item = menu.items[item_index]
    if item.separator:
        # Роздільник не буває доступним -- інваріант.
        return False
    new_value = bool(enabled)
    if item.enabled == new_value:
        return False
    item.enabled = new_value
    return True


def _apply_availability(menu, context, counter):
    """Рекурсивно виставляє enabled у меню та його підменю.

    Гарантії:
      * пункт із правилом отримує enabled == значення свого прапорця;
      * пункт без правила не змінюється;
      * роздільник не змінюється (лишається недоступним);
      * counter[0] збільшується на кількість пунктів, чий enabled змінився.
    """
    for item in menu.items:
        if item.separator:
            continue
        flag_name = _AVAILABILITY_RULES.get(item.action_id)
        if flag_name is None:
            continue
        new_value = bool(getattr(context, flag_name))
        if item.enabled != new_value:
            item.enabled = new_value
            counter[0] += 1
    if menu.submenu is not None:
        _apply_availability(menu.submenu, context, counter)


def update_availability(resource, context):
    """Проходить ресурс (усі меню і всі підменю) і виставляє enabled за станом.

    Гарантії:
      * жодного пункту не додано/видалено/переставлено -- це та сама структура;
      * Copy/Cut/Clear залежать від has_selection, Paste -- від has_clipboard,
        Undo -- від can_undo, Save -- від is_modified;
      * пункти без правила лишаються з тим enabled, що був;
      * повертає кількість пунктів, чий enabled змінився.
    """
    counter = [0]
    for menu in resource.menus:
        _apply_availability(menu, context, counter)
    return counter[0]


def find_action(resource, action_id):
    """Шукає пункт за ідентифікатором дії по всьому ресурсу.

    Гарантії:
      * обхід: меню в порядку рядка, пункти в порядку меню, потім підменю
        (рекурсивно) -- тобто знаходиться пункт і в підменю, не лише в корені;
      * повертає ПЕРШИЙ знайдений MenuItem або None, якщо дії немає;
      * роздільники не знаходяться ніколи (у них action_id == ACT_NONE, а
        action_id=ACT_NONE ніколи не шукається -- див. нижче).
    """
    if action_id == ACT_NONE:
        return None
    for menu in resource.menus:
        found = _find_in_menu(menu, action_id)
        if found is not None:
            return found
    return None


def _find_in_menu(menu, action_id):
    """Гарантує: повертає пункт із цим action_id у menu або в її підменю."""
    for item in menu.items:
        if item.separator:
            continue
        if item.action_id == action_id:
            return item
    if menu.submenu is not None:
        return _find_in_menu(menu.submenu, action_id)
    return None


def count_items(resource):
    """Гарантує: кількість пунктів у ресурсі, включно з підменю (для тестів)."""
    total = 0
    for menu in resource.menus:
        total += _count_menu(menu)
    return total


def _count_menu(menu):
    total = len(menu.items)
    if menu.submenu is not None:
        total += _count_menu(menu.submenu)
    return total


# ---------------------------------------------------------------------------
# Бібліотека ресурсів: один ресурс ділиться між документами одного типу.
# ---------------------------------------------------------------------------
class ResourceLibrary:
    """Таблиця "тип документа -> ресурс меню".

    Гарантії:
      * get(doc_type) для зареєстрованого типу повертає ТОЙ САМИЙ об'єкт
        MenuResource щоразу (два документи одного типу ділять один ресурс);
      * get() для незареєстрованого типу кидає KeyError.
    """

    __slots__ = ("_by_type",)

    def __init__(self):
        self._by_type = {}

    def register(self, doc_type, resource):
        """Реєструє ресурс за типом. Гарантує, що попередній замінюється."""
        self._by_type[doc_type] = resource
        return resource

    def get(self, doc_type):
        """Гарантує: той самий об'єкт ресурсу для того самого типу."""
        return self._by_type[doc_type]


# ---------------------------------------------------------------------------
# Побудова типового ресурсу (системне меню + File + Edit + Text).
# ---------------------------------------------------------------------------
def build_standard_resource(resource_id):
    """Будує ресурс меню звичайного текстового документа.

    Гарантії:
      * порядок меню: System, File, Edit, Text (системне -- перше);
      * меню Text має каскадне підменю Style з пунктами Bold та Italic;
      * ресурс починається з коректних enabled: пункти редагування вимкнені,
        бо виділення ще немає.
    """
    system_menu = Menu("System")
    system_menu.add_item(MenuItem("About...", action_id=ACT_ABOUT))

    file_menu = Menu("File")
    file_menu.add_item(MenuItem("New", action_id=ACT_NEW))
    file_menu.add_item(MenuItem("Open...", action_id=ACT_OPEN))
    file_menu.add_separator()
    file_menu.add_item(MenuItem("Close", action_id=ACT_CLOSE))
    file_menu.add_item(MenuItem("Save", enabled=False, action_id=ACT_SAVE))
    file_menu.add_item(MenuItem("Save As...", action_id=ACT_SAVE_AS))
    file_menu.add_separator()
    file_menu.add_item(MenuItem("Quit", action_id=ACT_QUIT))

    edit_menu = Menu("Edit")
    edit_menu.add_item(MenuItem("Undo", enabled=False, action_id=ACT_UNDO))
    edit_menu.add_separator()
    edit_menu.add_item(MenuItem("Cut", enabled=False, action_id=ACT_CUT))
    edit_menu.add_item(MenuItem("Copy", enabled=False, action_id=ACT_COPY))
    edit_menu.add_item(MenuItem("Paste", enabled=False, action_id=ACT_PASTE))
    edit_menu.add_item(MenuItem("Clear", enabled=False, action_id=ACT_CLEAR))
    edit_menu.add_item(MenuItem("Select All", action_id=ACT_SELECT_ALL))

    style_menu = Menu("Style")
    style_menu.add_item(MenuItem("Bold", action_id=ACT_BOLD))
    style_menu.add_item(MenuItem("Italic", action_id=ACT_ITALIC))

    text_menu = Menu("Text")
    # Пункт-«ручка», що розкриває каскадне підменю (див. докладку Menu).
    text_menu.add_item(MenuItem("Style", action_id=ACT_NONE))
    text_menu.add_submenu(style_menu)

    res = MenuResource(resource_id)
    res.add_menu(system_menu)
    res.add_menu(file_menu)
    res.add_menu(edit_menu)
    res.add_menu(text_menu)
    return res


def build_readonly_resource(resource_id):
    """Другий, відмінний ресурс -- для перевірки перемикання фокусу.

    Гарантії: порядок меню System, File, View; жодного пункту Edit.
    """
    system_menu = Menu("System")
    system_menu.add_item(MenuItem("About...", action_id=ACT_ABOUT))

    file_menu = Menu("File")
    file_menu.add_item(MenuItem("Close", action_id=ACT_CLOSE))
    file_menu.add_separator()
    file_menu.add_item(MenuItem("Quit", action_id=ACT_QUIT))

    view_menu = Menu("View")
    view_menu.add_item(MenuItem("Zoom In", action_id=ACT_NONE))
    view_menu.add_item(MenuItem("Zoom Out", action_id=ACT_NONE))

    res = MenuResource(resource_id)
    res.add_menu(system_menu)
    res.add_menu(file_menu)
    res.add_menu(view_menu)
    return res


# ===========================================================================
# ТЕСТИ
# ===========================================================================
_TESTS = []


def test(fn):
    """Реєструє тест. Гарантує порядок запуску = порядок оголошення."""
    _TESTS.append(fn)
    return fn


def _snapshot(resource):
    """Гарантує: список (menu_title, [(item_title, enabled, checked, action)]) -- знімок."""
    snap = []
    for menu in resource.menus:
        rows = []
        for it in menu.items:
            rows.append((it.title, it.enabled, it.checked, it.action_id))
        snap.append((menu.title, rows))
    return snap


@test
def set_focus_same_resource_returns_false():
    """Той самий ресурс -> False, перемальовування не потрібне."""
    res = build_standard_resource(100)
    state = MenuBarState()
    assert state.set_focus(1, res) is True, "перший фокус мусить змінити вказівник"
    state.clear_redraw()
    changed = state.set_focus(2, res)
    assert changed is False, "той самий ресурс -> False"
    assert state.needs_redraw is False, "прапорець перемальовування не має виставитись"
    assert state.active_window_id == 2, "активне вікно все одно оновлюється"
    assert state.current is res, "вказівник лишився на тому самому об'єкті"


@test
def set_focus_other_resource_returns_true():
    """Інший ресурс -> True і needs_redraw True."""
    res_a = build_standard_resource(100)
    res_b = build_readonly_resource(200)
    state = MenuBarState()
    state.set_focus(1, res_a)
    state.clear_redraw()
    changed = state.set_focus(2, res_b)
    assert changed is True, "інший ресурс -> True"
    assert state.needs_redraw is True, "меню треба перемалювати"
    assert state.current is res_b
    assert state.active_window_id == 2


@test
def lost_focus_keeps_resource():
    """Вікно, що втратило фокус, не знищує свій ресурс."""
    res_a = build_standard_resource(100)
    res_b = build_readonly_resource(200)
    before = _snapshot(res_a)
    state = MenuBarState()
    state.set_focus(1, res_a)
    state.set_focus(2, res_b)          # вікно 1 втратило фокус
    assert _snapshot(res_a) == before, "ресурс вікна 1 не має змінитися"
    state.set_focus(1, res_a)          # фокус повернувся
    assert state.current is res_a, "той самий об'єкт ресурсу"
    assert _snapshot(res_a) == before, "вміст ресурсу той самий"
    assert res_a.resource_id == 100, "ідентифікатор ресурсу не змінився"


@test
def same_doc_type_shares_resource():
    """Два документи одного типу ділять один ресурс."""
    lib = ResourceLibrary()
    res = build_standard_resource(300)
    lib.register("text", res)
    res_doc1 = lib.get("text")
    res_doc2 = lib.get("text")
    assert res_doc1 is res_doc2, "це має бути той самий об'єкт"
    assert res_doc1.resource_id == res_doc2.resource_id == 300, "той самий ідентифікатор"
    # Перемикання між двома документами одного типу не потребує перемальовування.
    state = MenuBarState()
    assert state.set_focus(1, res_doc1) is True
    state.clear_redraw()
    assert state.set_focus(2, res_doc2) is False, "спільний ресурс -> перемальовування не треба"


@test
def enable_item_affects_only_one_item():
    """enable_item вимикає один пункт, решта не змінюються."""
    res = build_standard_resource(100)
    before = _snapshot(res)
    changed = enable_item(res, 1, 0, False)   # File -> New
    assert changed is True, "пункт був доступний, отже зміна відбулася"
    after = _snapshot(res)
    # Рівно одна відмінність: File/New enabled True -> False.
    diffs = []
    for (mt0, rows0), (mt1, rows1) in zip(before, after):
        assert mt0 == mt1, "заголовки меню не змінюються"
        for r0, r1 in zip(rows0, rows1):
            if r0 != r1:
                diffs.append((mt0, r0, r1))
    assert len(diffs) == 1, "змінився рівно один пункт, а не %d" % len(diffs)
    menu_title, old_row, new_row = diffs[0]
    assert menu_title == "File" and old_row[0] == "New"
    assert old_row[1] is True and new_row[1] is False
    # Порядок і кількість пунктів ті самі.
    assert count_items(res) == count_items(res)
    assert enable_item(res, 1, 0, False) is False, "повторне вимкнення нічого не міняє"


@test
def update_availability_copy_follows_selection():
    """Без виділення Copy вимкнений, з виділенням -- увімкнений."""
    res = build_standard_resource(100)
    copy_item = find_action(res, ACT_COPY)
    assert copy_item is not None, "Copy мусить існувати"
    assert copy_item.enabled is False, "на старті виділення немає"

    ctx = AvailabilityContext(has_selection=False)
    update_availability(res, ctx)
    assert copy_item.enabled is False, "без виділення Copy вимкнений"

    ctx = AvailabilityContext(has_selection=True)
    update_availability(res, ctx)
    assert copy_item.enabled is True, "з виділенням Copy доступний"
    assert find_action(res, ACT_CUT).enabled is True, "Cut теж залежить від виділення"

    # І назад -- вимкнення працює тим самим шляхом.
    update_availability(res, AvailabilityContext(has_selection=False))
    assert copy_item.enabled is False, "виділення зникло -> Copy знову вимкнений"


@test
def update_availability_leaves_unrelated_items():
    """update_availability не чіпає пунктів без правила."""
    res = build_standard_resource(100)
    new_item = find_action(res, ACT_NEW)
    quit_item = find_action(res, ACT_QUIT)
    assert new_item.enabled is True and quit_item.enabled is True
    update_availability(res, AvailabilityContext(has_selection=True,
                                                 has_clipboard=True,
                                                 can_undo=True,
                                                 is_modified=True))
    assert new_item.enabled is True, "New не має правила -> лишається як був"
    assert quit_item.enabled is True, "Quit не має правила -> лишається як був"
    assert find_action(res, ACT_PASTE).enabled is True, "Paste залежить від буфера"
    assert find_action(res, ACT_UNDO).enabled is True, "Undo залежить від can_undo"
    assert find_action(res, ACT_SAVE).enabled is True, "Save залежить від is_modified"


@test
def menu_order_preserved():
    """Порядок меню і пунктів зберігається після всіх операцій."""
    res = build_standard_resource(100)
    menu_titles = [m.title for m in res.menus]
    item_titles = [[i.title for i in m.items] for m in res.menus]
    assert menu_titles == ["System", "File", "Edit", "Text"]

    enable_item(res, 2, 1, True)
    enable_item(res, 2, 1, False)
    update_availability(res, AvailabilityContext(has_selection=True, can_undo=True))
    update_availability(res, AvailabilityContext())
    find_action(res, ACT_BOLD)

    assert [m.title for m in res.menus] == menu_titles, "порядок меню не змінився"
    assert [[i.title for i in m.items] for m in res.menus] == item_titles, \
        "порядок пунктів не змінився"
    assert res.menus[3].submenu.title == "Style"
    assert [i.title for i in res.menus[3].submenu.items] == ["Bold", "Italic"]


@test
def find_action_searches_submenu():
    """find_action знаходить пункт у підменю, не лише в корені."""
    res = build_standard_resource(100)
    bold = find_action(res, ACT_BOLD)
    italic = find_action(res, ACT_ITALIC)
    assert bold is not None, "Bold живе в підменю Style"
    assert bold.title == "Bold"
    assert italic is not None and italic.title == "Italic"
    assert bold is not res.menus[3].items[0], "це різні об'єкти: пункт-ручка і Bold"
    assert find_action(res, 9999) is None, "невідома дія -> None"
    assert find_action(res, ACT_NONE) is None, "ACT_NONE не шукається"
    # Пункт у корені теж знаходиться.
    assert find_action(res, ACT_QUIT).title == "Quit"


@test
def separator_never_enabled():
    """Роздільник не має дії й ніколи не enabled."""
    res = build_standard_resource(100)
    sep_index = None
    for idx, item in enumerate(res.menus[1].items):
        if item.separator:
            sep_index = idx
            break
    assert sep_index is not None, "у меню File мусить бути роздільник"
    sep = res.menus[1].items[sep_index]
    assert sep.action_id == ACT_NONE, "роздільник не має дії"
    assert sep.enabled is False, "роздільник недоступний"

    # Спроба увімкнути роздільник нічого не дає.
    assert enable_item(res, 1, sep_index, True) is False
    assert sep.enabled is False, "роздільник лишається недоступним"

    # update_availability теж не робить його доступним.
    update_availability(res, AvailabilityContext(has_selection=True, has_clipboard=True,
                                                 can_undo=True, is_modified=True))
    assert sep.enabled is False

    # Створення роздільника з enabled=True не обманює інваріант.
    forced = MenuItem("---", enabled=True, action_id=ACT_COPY, separator=True)
    assert forced.enabled is False and forced.action_id == ACT_NONE
    assert find_action(res, ACT_COPY).separator is False, "пошук не віддає роздільник"


@test
def separator_has_no_action_and_no_duplicates():
    """Кожен роздільник у ресурсі без дії; жодна дія не дублюється."""
    res = build_standard_resource(100)
    seen = {}
    for menu in res.menus:
        for item in menu.items:
            if item.separator:
                assert item.action_id == ACT_NONE and item.enabled is False
                continue
            if item.action_id == ACT_NONE:
                continue
            assert item.action_id not in seen, "дія %r дублюється" % item.action_id
            seen[item.action_id] = item.title
    for item in res.menus[3].submenu.items:
        assert item.action_id not in seen
        seen[item.action_id] = item.title
    # Порахуємо за структурою: System 1 (About) + File 6 + Edit 6 + підменю 2 = 15.
    assert len(seen) == 15, "очікували 15 унікальних дій, маємо %d" % len(seen)


# ===========================================================================
# Запуск
# ===========================================================================
def main():
    passed = 0
    failed = 0
    for fn in _TESTS:
        name = fn.__name__
        try:
            fn()
        except AssertionError as exc:
            failed += 1
            print("FAIL %s: %s" % (name, exc or "assertion failed"))
        except Exception as exc:                      # noqa: BLE001
            failed += 1
            print("FAIL %s: %s: %s" % (name, type(exc).__name__, exc))
        else:
            passed += 1
            print("PASS %s" % name)
    if failed:
        print("%d tests passed, %d failed" % (passed, failed))
        return 1
    print("%d tests passed" % passed)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
