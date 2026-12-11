#!/usr/bin/env python3
"""Шар вікон із відсіканням перекриттів — еталонна реалізація (Python).

НАВІЩО. У GUI Lisp-машини вікна лежать стосом: більший z_order = вище.
Вікно малює лише те, що реально видно, — тобто власний прямокутник мінус
усі вікна, що лежать вище. Коли вікно рухається, піднімається чи зникає,
постраждалі вікна отримують у «регіон оновлення» саме ту площу, яку треба
перемалювати.

Це не порт чийогось коду. Це реалізація за власним описом структури даних:
жодного рядка з оригінального коду Apple тут немає (він поширюється за
Apple Academic License, яка забороняє розповсюдження).

ЗАЛЕЖНІСТЬ. Області вже реалізовані окремо (docs/reference/region_ref.py,
14 тестів). Цей файл їх НЕ переписує: він імпортує `Region` і `normalize`
з `region_ref`, якщо той лежить поруч. Якщо ні — піднімається вбудована
копія з ТІЄЮ САМОЮ структурою (список горизонтальних смуг), щоб файл
можна було запустити автономно. Структура даних однакова в обох випадках.

Запуск: python3 windows_ref.py
Друкує "PASS <назва>" на кожен тест, у кінці "N tests passed".
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Dict, List, Optional, Sequence, Tuple

Interval = Tuple[int, int]   # [початок, кінець) — піввідкритий
Frame = Tuple[int, int, int, int]   # (x1, y1, x2, y2), x2/y2 — за межею

# ── область (залежність) ──────────────────────────────────────────────────
# Порядок: справжній модуль областей, якщо він є поруч; інакше вбудована
# копія тієї самої логіки. Структура в обох випадках — список смуг
# (y1, y2, [інтервали X]).
try:  # pragma: no cover - залежить від того, що лежить у каталозі
    from region_ref import Region, normalize  # type: ignore  # noqa: F401

    REGION_SOURCE = "region_ref"
except ImportError:  # автономний режим
    REGION_SOURCE = "вбудована копія"

    def normalize(intervals) -> List[Interval]:
        """Сортує, зливає перекриття, викидає порожні інтервали."""
        items = sorted((a, b) for a, b in intervals if a < b)
        merged: List[Interval] = []
        for start, end in items:
            if merged and start <= merged[-1][1]:
                merged[-1] = (merged[-1][0], max(merged[-1][1], end))
            else:
                merged.append((start, end))
        return merged

    @dataclass
    class Region:  # type: ignore[no-redef]
        """Область як список горизонтальних смуг: (y1, y2, інтервали X)."""

        bands: List[Tuple[int, int, List[Interval]]] = field(default_factory=list)

        @classmethod
        def rect(cls, x1: int, y1: int, x2: int, y2: int) -> "Region":
            if x1 >= x2 or y1 >= y2:
                return cls([])
            return cls([(y1, y2, [(x1, x2)])])

        @classmethod
        def from_rows(cls, rows: Sequence) -> "Region":
            region = cls([])
            for y, intervals in rows:
                normalized = normalize(intervals)
                if normalized:
                    region.bands.append((y, y + 1, normalized))
            return region.coalesce()

        def coalesce(self) -> "Region":
            """Склеює сусідні Y з однаковими інтервалами в один діапазон."""
            merged: List[Tuple[int, int, List[Interval]]] = []
            for y1, y2, intervals in sorted(self.bands, key=lambda b: b[0]):
                if merged and merged[-1][2] == intervals and merged[-1][1] == y1:
                    merged[-1] = (merged[-1][0], y2, intervals)
                else:
                    merged.append((y1, y2, list(intervals)))
            return Region(merged)

        def rows(self) -> List[Tuple[int, List[Interval]]]:
            out = []
            for y1, y2, intervals in self.bands:
                for y in range(y1, y2):
                    out.append((y, list(intervals)))
            return out

        def is_empty(self) -> bool:
            return not self.bands

        def area(self) -> int:
            return sum((y2 - y1) * sum(b - a for a, b in iv)
                       for y1, y2, iv in self.bands)

        def bbox(self):
            if self.is_empty():
                return None
            return (min(iv[0][0] for _, _, iv in self.bands),
                    min(b[0] for b in self.bands),
                    max(iv[-1][1] for _, _, iv in self.bands),
                    max(b[1] for b in self.bands))

        def _all_y(self, other: "Region") -> List[int]:
            ys = set()
            for y1, y2, _ in self.bands:
                ys.update(range(y1, y2))
            for y1, y2, _ in other.bands:
                ys.update(range(y1, y2))
            return sorted(ys)

        def _row(self, y: int) -> List[Interval]:
            for y1, y2, intervals in self.bands:
                if y1 <= y < y2:
                    return list(intervals)
            return []

        def union(self, other: "Region") -> "Region":
            return Region.from_rows(
                [(y, self._row(y) + other._row(y)) for y in self._all_y(other)])

        def intersect(self, other: "Region") -> "Region":
            rows = []
            for y in self._all_y(other):
                left, right = self._row(y), other._row(y)
                out: List[Interval] = []
                i = j = 0
                while i < len(left) and j < len(right):
                    start = max(left[i][0], right[j][0])
                    end = min(left[i][1], right[j][1])
                    if start < end:
                        out.append((start, end))
                    if left[i][1] < right[j][1]:
                        i += 1
                    else:
                        j += 1
                rows.append((y, out))
            return Region.from_rows(rows)

        def difference(self, other: "Region") -> "Region":
            rows = []
            for y in self._all_y(other):
                out: List[Interval] = []
                right = other._row(y)
                for start, end in self._row(y):
                    pieces = [(start, end)]
                    for r_start, r_end in right:
                        nxt = []
                        for p_start, p_end in pieces:
                            if r_end <= p_start or r_start >= p_end:
                                nxt.append((p_start, p_end))
                                continue
                            if p_start < r_start:
                                nxt.append((p_start, r_start))
                            if r_end < p_end:
                                nxt.append((r_end, p_end))
                        pieces = nxt
                    out.extend(pieces)
                rows.append((y, out))
            return Region.from_rows(rows)

        def offset(self, dx: int, dy: int) -> "Region":
            return Region([(y1 + dy, y2 + dy, [(a + dx, b + dx) for a, b in iv])
                           for y1, y2, iv in self.bands]).coalesce()

        def equals(self, other: "Region") -> bool:
            return self.coalesce().bands == other.coalesce().bands


# ── вікно ─────────────────────────────────────────────────────────────────

STAN_NORMAL = "normal"
STAN_DRAGGING = "dragging"


@dataclass
class Window:
    """Одне вікно.

    Гарантує: `frame` — прямокутник у пікселях (x2/y2 за межею), `z_order`
    більший за z_order усіх вікон під ним, `dirty` — область, яку треба
    перемалювати (може лежати й ПОЗА поточним frame: там вікно було раніше).
    """

    wid: int
    frame: Frame
    z_order: int = 0
    visible: bool = True
    dirty: "Region" = field(default_factory=lambda: Region([]))
    state: str = STAN_NORMAL
    drag_frame: Optional[Frame] = None   # frame на момент begin_drag


def _rect(frame: Frame) -> "Region":
    """Гарантує: область прямокутника; вироджений прямокутник → порожня."""
    x1, y1, x2, y2 = frame
    return Region.rect(x1, y1, x2, y2)


class WindowManager:
    """Список вікон, відсортований за z_order (індекс 0 — найнижче).

    Гарантує: після будь-якої зміни `z_order` вікон — це 0..n-1 без дір і
    без повторів, а список відсортований за зростанням z_order.
    """

    def __init__(self) -> None:
        self._windows: List[Window] = []

    # ── доступ ────────────────────────────────────────────────────────────
    def window(self, wid: int) -> Optional[Window]:
        """Гарантує: саме вікно або None, якщо такого id немає."""
        for w in self._windows:
            if w.wid == wid:
                return w
        return None

    def has_window(self, wid: int) -> bool:
        """Гарантує: True тоді й тільки тоді, коли вікно з таким id існує."""
        return self.window(wid) is not None

    def order(self) -> List[int]:
        """Гарантує: id вікон від найнижчого до найвищого."""
        return [w.wid for w in self._windows]

    def _index(self, wid: int) -> int:
        """Гарантує: індекс вікна в списку, або -1."""
        for i, w in enumerate(self._windows):
            if w.wid == wid:
                return i
        return -1

    def _renumber(self) -> None:
        """Гарантує: z_order = індекс у списку (0..n-1), без дір і повторів."""
        for i, w in enumerate(self._windows):
            w.z_order = i

    # ── регіон оновлення ──────────────────────────────────────────────────
    def _snapshot(self) -> Dict[int, "Region"]:
        """Гарантує: знімок видимих областей УСІХ вікон до зміни."""
        return {w.wid: self.visible_region_of(w.wid) for w in self._windows}

    def _apply_damage(self, before: Dict[int, "Region"]) -> None:
        """Гарантує: кожне вікно, чия видима область змінилася, отримало в
        dirty СИМЕТРИЧНУ РІЗНИЦЮ старої й нової області.

        Обидві половини потрібні: те, що закрилося (вікно там було — треба
        стерти), і те, що відкрилося (там тепер видно вікно — треба
        намалювати). Але саме різниця, а не об'єднання: площа, яка була й
        лишилася видимою, вже намальована, і перемальовувати її марно.
        Тому вікно, яке повністю закрите і до, і після, не отримує нічого.
        """
        for w in self._windows:
            after = self.visible_region_of(w.wid)
            old = before.get(w.wid, Region([]))
            delta = old.difference(after).union(after.difference(old))
            if delta.is_empty():
                continue
            w.dirty = w.dirty.union(delta)

    # ── операції ──────────────────────────────────────────────────────────
    def add_window(self, wid: int, frame: Frame) -> bool:
        """Гарантує: вікно додано НА ВЕРХ стосу, його dirty = видима область
        (для нового верхнього вікна — весь прямокутник); вікна під ним
        отримали в dirty площу, яку нове вікно закрило. Повторний id —
        нічого не робить, повертає False."""
        if self.has_window(wid):
            return False
        before = self._snapshot()
        self._windows.append(Window(wid=wid, frame=tuple(frame)))
        self._renumber()
        self._apply_damage(before)
        return True

    def remove_window(self, wid: int) -> bool:
        """Гарантує: вікно прибрано; вікна під ним отримали в dirty площу,
        яка відкрилася. Невідомий id — False."""
        i = self._index(wid)
        if i < 0:
            return False
        before = self._snapshot()
        del self._windows[i]
        self._renumber()
        self._apply_damage(before)
        return True

    def move_window(self, wid: int, new_frame: Frame) -> bool:
        """Гарантує: вікно пересунуто; ВСІ постраждалі вікна (і саме вікно,
        і ті, що під ним) отримали в dirty стару й нову позицію.

        z_order не змінюється. Невідомий id — False.
        """
        w = self.window(wid)
        if w is None:
            return False
        new_frame = tuple(new_frame)
        if tuple(w.frame) == new_frame:
            return True          # нічого не зрушило — dirty не чіпаємо
        before = self._snapshot()
        w.frame = new_frame
        self._apply_damage(before)
        # The moved window's content is now at a new local-to-screen mapping.
        # Even pixels visible both before and after must be repainted.
        w.dirty = w.dirty.union(self.visible_region_of(wid))
        return True

    def raise_window(self, wid: int) -> bool:
        """Гарантує: вікно на верху стосу; решта зберігає взаємний порядок;
        постраждалі отримали dirty. Вікно, що вже на верху, — no-op (True)."""
        i = self._index(wid)
        if i < 0:
            return False
        if i == len(self._windows) - 1:
            return True
        before = self._snapshot()
        w = self._windows.pop(i)
        self._windows.append(w)
        self._renumber()
        self._apply_damage(before)
        return True

    def set_visible(self, wid: int, value: bool) -> bool:
        """Гарантує: приховане вікно не закриває інших і саме невидиме;
        постраждалі отримали dirty. Невідомий id — False."""
        w = self.window(wid)
        if w is None:
            return False
        if w.visible == value:
            return True
        before = self._snapshot()
        w.visible = value
        self._apply_damage(before)
        return True

    # ── запити ────────────────────────────────────────────────────────────
    def visible_region_of(self, wid: int) -> "Region":
        """Гарантує: область вікна, яку реально видно, — прямокутник мінус
        усі ВИДИМІ вікна з більшим z_order. Приховане або невідоме вікно —
        порожня область."""
        w = self.window(wid)
        if w is None or not w.visible:
            return Region([])
        region = _rect(w.frame)
        for other in self._windows:
            if region.is_empty():
                break
            if other.z_order > w.z_order and other.visible:
                region = region.difference(_rect(other.frame))
        return region

    def invalidate(self, wid: int, region: "Region") -> bool:
        """Гарантує: region ДОДАНО до dirty (об'єднання, не заміна)."""
        w = self.window(wid)
        if w is None:
            return False
        w.dirty = w.dirty.union(region)
        return True

    def take_dirty(self, wid: int) -> "Region":
        """Гарантує: повертає dirty і лишає вікно з ПОРОЖНІМ dirty."""
        w = self.window(wid)
        if w is None:
            return Region([])
        taken = w.dirty
        w.dirty = Region([])
        return taken

    # ── перетягування ─────────────────────────────────────────────────────
    def begin_drag(self, wid: int) -> bool:
        """Гарантує: стан dragging; frame на цей момент збережено в
        drag_frame. z_order не чіпаємо."""
        w = self.window(wid)
        if w is None:
            return False
        w.state = STAN_DRAGGING
        w.drag_frame = tuple(w.frame)
        return True

    def drag_to(self, wid: int, new_frame: Frame) -> bool:
        """Гарантує: якщо вікно в стані dragging — пересунуто (як
        move_window). У стані normal — нічого не робить і повертає False:
        перетягування без begin_drag вважаємо помилкою виклику."""
        w = self.window(wid)
        if w is None or w.state != STAN_DRAGGING:
            return False
        return self.move_window(wid, new_frame)

    def end_drag(self, wid: int) -> bool:
        """Гарантує: стан normal; frame лишається там, куди дотягнули;
        z_order не змінюється. Не в dragging — False."""
        w = self.window(wid)
        if w is None or w.state != STAN_DRAGGING:
            return False
        w.state = STAN_NORMAL
        w.drag_frame = None
        return True


# ── тести ─────────────────────────────────────────────────────────────────

TESTS: List = []


def test(fn):
    """Гарантує: тест потрапить у список і виконається в порядку оголошення."""
    TESTS.append(fn)
    return fn


@test
def test_01_one_window_visible_equals_frame() -> None:
    """Одне вікно: видимий регіон дорівнює його прямокутнику."""
    m = WindowManager()
    m.add_window(1, (10, 10, 110, 60))
    vis = m.visible_region_of(1)
    assert vis.equals(_rect((10, 10, 110, 60))), vis.bands
    assert vis.area() == 100 * 50, vis.area()
    assert vis.bbox() == (10, 10, 110, 60), vis.bbox()
    # усе видно — отже й усе треба намалювати
    assert m.take_dirty(1).area() == 5000


@test
def test_02_fully_covered_window_is_empty() -> None:
    """Вікно повністю закрите іншим: видимий регіон порожній."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (0, 0, 100, 100))
    assert m.visible_region_of(1).is_empty(), m.visible_region_of(1).bands
    assert m.visible_region_of(1).area() == 0
    assert m.visible_region_of(2).area() == 10000
    # нижнє втратило всю площу — мусить стерти її; верхнє мусить намалювати себе
    assert m.take_dirty(1).area() == 10000
    assert m.take_dirty(2).area() == 10000


@test
def test_03_partial_overlap_area() -> None:
    """Часткове перекриття: видимий регіон = площа мінус перекриття."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))     # 10000
    m.add_window(2, (50, 50, 150, 150))   # перекриває 50x50 = 2500
    vis = m.visible_region_of(1)
    assert vis.area() == 10000 - 2500, vis.area()
    assert vis.bbox() == (0, 0, 100, 100), vis.bbox()
    rows = dict(vis.rows())
    assert rows[49] == [(0, 100)], rows[49]      # рядок вище перекриття
    assert rows[50] == [(0, 50)], rows[50]       # рядок у перекритті


@test
def test_04_three_windows_middle_sees_rest() -> None:
    """Три вікна в стосі: середнє бачить лише те, що не закрито верхнім."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (10, 10, 60, 60))     # 2500
    m.add_window(3, (40, 40, 90, 90))     # 2500, перетин із 2 — 400
    assert m.order() == [1, 2, 3], m.order()
    # середнє: 2500 - 400
    assert m.visible_region_of(2).area() == 2100, m.visible_region_of(2).area()
    # нижнє: 10000 - (2500 + 2500 - 400), перетин рахуємо ОДИН раз
    assert m.visible_region_of(1).area() == 5400, m.visible_region_of(1).area()


@test
def test_05_raise_changes_lower_visible_regions() -> None:
    """raise_window міняє видимі регіони нижніх вікон."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (20, 20, 60, 60))     # 1600
    m.take_dirty(1)                      # первинне малювання вже сталося
    m.take_dirty(2)
    assert m.visible_region_of(1).area() == 10000 - 1600
    assert m.raise_window(1)
    assert m.order() == [2, 1], m.order()
    assert m.visible_region_of(1).area() == 10000
    assert m.visible_region_of(2).area() == 0, m.visible_region_of(2).area()
    # підняте вікно мусило отримати в dirty те, що відкрилося: 1600
    d = m.take_dirty(1)
    assert d.area() == 1600, d.area()
    # а те, що закрилося на нижньому, — теж 1600
    d2 = m.take_dirty(2)
    assert d2.area() == 1600, d2.area()


@test
def test_06_move_invalidates_old_and_new() -> None:
    """move_window інвалідує і стару, і нову позицію."""
    m = WindowManager()
    m.add_window(1, (0, 0, 10, 10))
    m.take_dirty(1)
    assert m.move_window(1, (50, 50, 60, 60))
    d = m.take_dirty(1)
    assert d.area() == 200, d.area()            # 100 (було) + 100 (стало)
    assert d.bbox() == (0, 0, 60, 60), d.bbox()

    # і коли рухається вікно над іншим — постраждале нижнє теж інвалідується
    m2 = WindowManager()
    m2.add_window(10, (0, 0, 100, 100))
    m2.add_window(11, (0, 0, 50, 50))
    m2.take_dirty(10)
    m2.take_dirty(11)
    m2.move_window(11, (50, 0, 100, 50))
    # нижнє: смуга x=0..50 відкрилась, смуга x=50..100 закрилась —
    # разом 50*50 + 50*50 = 5000 (рядки нижче y=50 не змінилися)
    d = m2.take_dirty(10)
    assert d.area() == 5000, d.area()

    # Критичний випадок: нова й стара рамки перекриваються.
    # Спільна площа лишається visible, але її піксельне джерело змінилося,
    # тому новий повністю видимий кадр рухомого вікна треба перемалювати.
    m3 = WindowManager()
    m3.add_window(20, (0, 0, 10, 10))
    m3.take_dirty(20)
    assert m3.move_window(20, (5, 0, 15, 10))
    d = m3.take_dirty(20)
    assert d.area() == 150, d.area()  # union: 100 + 100 - 50 overlap
    assert d.bbox() == (0, 0, 15, 10), d.bbox()


@test
def test_07_invalidate_unions_not_replaces() -> None:
    """invalidate двічі — регіон оновлення об'єднується, не замінюється."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.take_dirty(1)
    m.invalidate(1, _rect((0, 0, 10, 10)))
    d = m.take_dirty(1)
    assert d.area() == 100, d.area()
    m.invalidate(1, _rect((0, 0, 10, 10)))
    m.invalidate(1, _rect((10, 0, 20, 10)))     # сусідня, без перекриття
    d = m.take_dirty(1)
    assert d.area() == 200, d.area()
    # те саме з перекриттям: площа не меншає і не подвоюється
    m.invalidate(1, _rect((0, 0, 10, 10)))
    m.invalidate(1, _rect((5, 5, 15, 15)))
    d = m.take_dirty(1)
    assert d.area() == 100 + 100 - 25, d.area()


@test
def test_08_take_dirty_clears() -> None:
    """take_dirty очищає регіон: другий виклик порожній."""
    m = WindowManager()
    m.add_window(1, (0, 0, 10, 10))
    m.invalidate(1, _rect((0, 0, 5, 5)))
    assert m.take_dirty(1).area() > 0
    assert m.take_dirty(1).is_empty()
    assert m.window(1).dirty.is_empty()


@test
def test_09_drag_keeps_z_order() -> None:
    """Перетягування: begin_drag → drag_to → end_drag не ламає z-order."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (0, 0, 50, 50))
    before = m.order()
    assert m.begin_drag(1)
    assert m.window(1).state == STAN_DRAGGING
    assert m.drag_to(1, (200, 200, 300, 300))
    assert m.drag_to(1, (10, 10, 60, 60))
    assert m.end_drag(1)
    assert m.window(1).state == STAN_NORMAL
    assert m.order() == before, m.order()
    assert m.window(1).frame == (10, 10, 60, 60), m.window(1).frame
    # верхнє вікно й далі вище: воно повністю видиме, нижнє — ні
    assert m.visible_region_of(2).area() == 2500
    assert m.visible_region_of(1).area() == 2500 - 1600
    # drag_to без begin_drag — не помилка стану, а відмова
    assert not m.drag_to(1, (0, 0, 5, 5))
    assert not m.end_drag(1)


@test
def test_10_offscreen_move_is_safe() -> None:
    """Пересування вікна за межі екрана не ламає обчислення регіонів."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (-50, -50, 50, 50))     # частково за лівим верхом
    assert m.visible_region_of(1).area() == 10000 - 2500
    # зовсім за екран — нижнє знову видно повністю
    assert m.move_window(2, (-1000, -1000, -900, -900))
    assert m.visible_region_of(1).area() == 10000
    assert m.visible_region_of(2).area() == 10000
    # і саме вікно за екраном: регіони лишаються скінченними
    assert m.move_window(1, (-500, -500, -400, -400))
    vis = m.visible_region_of(1)
    assert vis.area() == 10000, vis.area()
    assert vis.bbox() == (-500, -500, -400, -400), vis.bbox()
    assert m.take_dirty(1).area() > 0


@test
def test_11_raised_window_sees_whole_frame() -> None:
    """Вікно, підняте на верх, має видимий регіон = власний прямокутник."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (0, 0, 50, 50))
    assert m.raise_window(1)
    assert m.visible_region_of(1).equals(_rect((0, 0, 100, 100)))
    assert m.window(1).z_order == 1 and m.window(2).z_order == 0


@test
def test_12_hidden_window_does_not_occlude() -> None:
    """Приховане вікно не закриває нижніх і саме невидиме."""
    m = WindowManager()
    m.add_window(1, (0, 0, 100, 100))
    m.add_window(2, (0, 0, 50, 50))
    m.take_dirty(1)                             # первинне малювання
    assert m.set_visible(2, False)
    assert m.visible_region_of(2).is_empty()
    assert m.visible_region_of(1).area() == 10000
    d = m.take_dirty(1)
    assert d.area() == 2500, d.area()           # площа під ним відкрилась
    assert m.set_visible(2, True)
    assert m.visible_region_of(1).area() == 10000 - 2500
    d = m.take_dirty(1)
    assert d.area() == 2500, d.area()           # і цю саму площу закрили


@test
def test_13_unknown_id_is_safe() -> None:
    """Невідомий id: жодна операція не падає, регіон порожній."""
    m = WindowManager()
    m.add_window(1, (0, 0, 10, 10))
    assert not m.has_window(99)
    assert m.visible_region_of(99).is_empty()
    assert m.take_dirty(99).is_empty()
    assert not m.move_window(99, (0, 0, 5, 5))
    assert not m.raise_window(99)
    assert not m.invalidate(99, _rect((0, 0, 5, 5)))
    assert not m.begin_drag(99)
    assert not m.remove_window(99)
    assert not m.add_window(1, (0, 0, 1, 1))     # повторний id
    assert m.order() == [1]


def main() -> int:
    for fn in TESTS:
        fn()
        print(f"PASS {fn.__name__}")
    print(f"\n{len(TESTS)} tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
